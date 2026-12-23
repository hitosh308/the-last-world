import assert from 'node:assert/strict';
import { mkdir, writeFile } from 'node:fs/promises';
import { capture, launch, matchingPixels, waitForFrame } from './rendered.mjs';

const output = new URL('../../build/browser-smoke/proto-007c/', import.meta.url);
await mkdir(output, { recursive: true });
const url = new URL(process.env.PROTO_WEB_URL ?? 'http://127.0.0.1:8765/');
url.searchParams.set('prototype', '006');
const browser = await launch();
const page = await browser.newPage({ viewport: { width: 1120, height: 704 }, deviceScaleFactor: 1 });
const errors = [];
page.on('pageerror', error => errors.push(error.message));
page.on('console', message => {
  if (message.type() === 'error') errors.push(message.text());
});

const box = (left, top, right, bottom) => ({ left, top, right, bottom });
const exposedMap = box(24, 88, 856, 480);
const pixel = (frame, x, y) => [...frame.data.subarray((y * frame.width + x) * 4, (y * frame.width + x) * 4 + 3)];
const at = (frame, x, y, rgb) => pixel(frame, x, y).every((value, channel) => Math.abs(value - rgb[channel]) <= 2);
const hasInk = (frame, area) => matchingPixels(frame, area, (bytes, offset) =>
  bytes[offset] > 135 && bytes[offset + 1] > 135 && bytes[offset + 2] > 135).count > 55;
const town = frame => at(frame, 130, 100, [70, 84, 55]);
const dialogue = frame => at(frame, 47, 500, [17, 26, 32]);
const menu = frame => matchingPixels(frame, box(340, 130, 780, 570), (bytes, offset) =>
  bytes[offset] === 20 && bytes[offset + 1] === 31 && bytes[offset + 2] === 39).count > 4500;
const wait = (predicate, description) => waitForFrame(page, predicate, 15_000, description);
const saveShot = (name, shot) => writeFile(new URL(name + '.png', output), shot.bytes);

async function pulse(key, interval) {
  await page.keyboard.down(key);
  await page.waitForTimeout(interval);
  await page.keyboard.up(key);
}

async function slot(name) {
  return page.evaluate(slotName => new Promise(resolve => {
    window.theLastWorldSave.request('read', slotName, 'null', 'null', response => {
      const result = JSON.parse(response);
      resolve(result.pair?.primary ? JSON.parse(result.pair.primary) : null);
    });
  }), name);
}

async function generation(name, expected) {
  for (let attempt = 0; attempt < 80; attempt++) {
    const data = await slot(name);
    if (data?.generation === expected) return data;
    await page.waitForTimeout(50);
  }
  assert.fail(`${name} did not save generation ${expected}`);
}

function sameMap(before, after, description) {
  for (let y = exposedMap.top; y < exposedMap.bottom; y++) {
    const first = (y * before.width + exposedMap.left) * 4;
    const last = (y * before.width + exposedMap.right) * 4;
    assert(before.data.subarray(first, last).equals(after.data.subarray(first, last)), description);
  }
}

try {
  // Save through the original entry and reload in the same browser context.
  await page.goto(url.href);
  await wait(frame => at(frame, 889, 89, [19, 28, 35]), 'legacy exploration HUD');
  await page.mouse.click(648, 27);
  await wait(menu, 'legacy save menu');
  await page.keyboard.press('Enter');
  const legacy = await generation('manual', 1);
  assert.equal(legacy.quest_stage, 'not_started');

  url.searchParams.set('design', '1');
  url.searchParams.set('battle_fx', '1');
  await page.goto(url.href);
  await wait(frame => town(frame) && hasInk(frame, box(885, 125, 1083, 160)), 'Japanese Ashford HUD');
  await page.mouse.click(652, 27);
  const japaneseSave = await wait(menu, 'Japanese save menu');
  await saveShot('save-menu', japaneseSave);
  await page.keyboard.press('ArrowDown');
  await page.keyboard.press('Enter');
  await wait(frame => !menu(frame) && matchingPixels(frame, box(24, 668, 500, 697), (bytes, offset) =>
    bytes[offset + 1] > 145 && bytes[offset + 1] > bytes[offset] + 35).count > 55, 'Japanese load status');
  assert.deepEqual(await slot('manual'), legacy);

  await pulse('d', 310);
  const exploration = await wait(frame => hasInk(frame, box(884, 450, 970, 491)), 'Mara interaction prompt');
  await saveShot('exploration', exploration);
  await page.keyboard.press('e');
  const conversation = await wait(frame => dialogue(frame) &&
    hasInk(frame, box(60, 559, 460, 584)), 'dialogue with the second Japanese line');
  await saveShot('dialogue', conversation);
  sameMap(exploration.frame, conversation.frame, 'The open card preserves the visible map and actors');
  await page.keyboard.down('d');
  await page.waitForTimeout(170);
  sameMap(exploration.frame, (await capture(page)).frame, 'Movement stays paused during dialogue');
  await page.keyboard.press('Escape');
  await wait(frame => !dialogue(frame), 'dialogue closed with Esc');
  await page.waitForTimeout(150);
  sameMap(exploration.frame, (await capture(page)).frame, 'Held movement stays blocked after Esc');
  await page.keyboard.up('d');
  assert.equal(await slot('auto'), null, 'Esc does not autosave');

  await page.setViewportSize({ width: 1024, height: 768 });
  await page.keyboard.press('e');
  const narrow = await wait(frame =>
    hasInk(frame, box(55, 543, 390, 603)) && hasInk(frame, box(500, 601, 742, 652)),
  'dialogue text and buttons at 1024 × 768');
  await saveShot('dialogue-1024x768', narrow);
  await page.setViewportSize({ width: 1120, height: 704 });
  await wait(dialogue, 'dialogue after resizing the canvas');
  for (let i = 0; i < 5; i++) await page.keyboard.press('e');
  assert.equal((await generation('auto', 1)).quest_stage, 'investigating');

  // Follow the same road east to the waystone.
  const road = box(80, 358, 790, 394);
  const find = (frame, rgb) => matchingPixels(frame, road, (bytes, offset) =>
    rgb.every((value, channel) => value === bytes[offset + channel]));
  for (let attempt = 0; attempt < 8; attempt++) {
    const { frame } = await capture(page);
    const player = find(frame, [103, 151, 179]);
    const waystone = find(frame, [127, 224, 186]);
    assert(player.count > 4 && waystone.count > 4, 'both the player and waystone are visible');
    const dx = waystone.x - player.x;
    if (Math.abs(dx) < 40) break;
    await pulse(dx > 0 ? 'd' : 'a', Math.min(420, Math.max(80, (Math.abs(dx) - 26) / 0.184)));
  }
  await page.keyboard.press('e');
  const destinations = await wait(menu, 'Japanese region selection');
  await saveShot('regions', destinations);
  await page.keyboard.press('Enter');
  await wait(frame => !menu(frame) && hasInk(frame, box(886, 129, 1068, 160)), 'return to exploration');
  // Manual save exposes the traveled map without changing the autosave.
  await page.mouse.click(652, 27);
  await wait(menu, 'Reedmarch save menu');
  await page.keyboard.press('Enter');
  assert.equal((await generation('manual', 2)).progress.map_id, 'reedmarch');
  assert.equal((await slot('auto')).generation, 1);
  assert.deepEqual(errors, []);
  console.log('PROTO-007C Chromium: legacy load, dialogue, Esc, held movement, autosave and travel passed.');
} catch (error) {
  await saveShot("failure", await capture(page));
  throw error;
} finally {
  await browser.close();
}
