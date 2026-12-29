import assert from 'node:assert/strict';
import { mkdir, writeFile } from 'node:fs/promises';
import { PNG } from 'pngjs';
import { launch, matchingPixels } from './rendered.mjs';

const output = new URL('../../build/browser-smoke/proto-007e/', import.meta.url);
const url = new URL(process.env.PROTO_WEB_URL ?? 'http://127.0.0.1:8765/');
const args = process.argv.slice(2);
const dialogueOnly = args.includes('--dialogue-only');
const requestedWidth = args.find(arg => !arg.startsWith('--'));
url.search = '?prototype=006';
await mkdir(output, { recursive: true });
const browser = await launch();

function project({ width, height }, x, y) {
  const scale = Math.min(width / 1120, height / 704);
  return [Math.round((width - 1120 * scale) / 2 + x * scale),
    Math.round((height - 704 * scale) / 2 + y * scale)];
}

const exact = (rgb, tolerance = 3) => (bytes, i) =>
  rgb.every((value, channel) => Math.abs(bytes[i + channel] - value) <= tolerance);
function spot(frame, [x1, y1, x2, y2], match) {
  const [left, top] = project(frame, x1, y1);
  const [right, bottom] = project(frame, x2, y2);
  return matchingPixels(frame, { left, top, right, bottom }, match);
}

function at(frame, x, y, rgb) {
  const [px, py] = project(frame, x, y);
  return exact(rgb)(frame.data, (py * frame.width + px) * 4);
}

const world = [25, 89, 855, 663];
const marker = (frame, color) => spot(frame, world, exact(color, 0));
const hero = frame => marker(frame, [255, 229, 161]);
const waystone = frame => marker(frame, [127, 224, 186]);
const entrance = frame => marker(frame, [137, 200, 255]);
const seal = frame => marker(frame, [255, 105, 87]);
const ink = (bytes, i) => bytes[i] > 125 && bytes[i + 1] > 125 && bytes[i + 2] > 105;
const modal = frame => spot(frame, [340, 130, 780, 570], exact([20, 31, 39])).count > 4000;
const dialogue = frame => spot(frame, [52, 516, 818, 644], exact([23, 29, 35], 6)).count > 8000
  && spot(frame, [60, 524, 400, 591], ink).count > 100;
const typeLabel = [886, 105, 1080, 124];
const green = (bytes, i) => bytes[i + 1] > 125 && bytes[i + 1] - bytes[i] > 27
  && bytes[i + 1] - bytes[i + 2] > 15;
const ochre = (bytes, i) => bytes[i] > 105 && bytes[i + 1] > 100
  && bytes[i] - bytes[i + 2] > 30 && Math.abs(bytes[i] - bytes[i + 1]) < 25;
const violet = (bytes, i) => bytes[i] > 105 && bytes[i + 2] - bytes[i] > 16
  && bytes[i + 2] - bytes[i + 1] > 16;
const region = (frame, match) => hero(frame).count > 2 && !modal(frame)
  && spot(frame, typeLabel, match).count > 8;
const town = frame => region(frame, green);
const road = frame => region(frame, ochre);
const mine = frame => region(frame, violet);
const interactionPrompt = frame => spot(frame, [886, 462, 985, 486], exact([250, 212, 145], 35)).count > 20;
const obscuredLandmark = inRegion => (frame, target) => target.count <= 5 && inRegion(frame) && interactionPrompt(frame);
const active = frame => at(frame, 404, 490, [16, 29, 40]);
const defeat = frame => at(frame, 247, 178, [17, 31, 40])
  && spot(frame, [268, 114, 415, 166], exact([255, 166, 142], 5)).count > 100;
const victory = frame => at(frame, 247, 178, [17, 31, 40])
  && spot(frame, [268, 114, 415, 166], exact([167, 226, 206], 5)).count > 100;
const ready = frame => active(frame) && !victory(frame) && !defeat(frame)
  && [[24, 43, 53], [38, 66, 76]].some(rgb => at(frame, 416, 523, rgb));

function sameMap(a, b, y = world[3]) {
  const [left, top] = project(a, world[0], world[1]);
  const [right, bottom] = project(a, world[2], y);
  for (let row = top; row < bottom; row++) {
    const start = (row * a.width + left) * 4;
    const end = (row * a.width + right) * 4;
    assert(a.data.subarray(start, end).equals(b.data.subarray(start, end)), 'exploration pixels stay fixed');
  }
}

async function run(width, height) {
  const page = await browser.newPage({ viewport: { width, height }, deviceScaleFactor: 1 });
  const errors = [];
  page.on('pageerror', error => errors.push(error.message));
  page.on('console', message => {
    if (message.type() === 'error') errors.push(message.text());
  });
  const shot = (name, { bytes }) => writeFile(new URL(`${name}-${width}.png`, output), bytes);
  async function capture() {
    // Read the actual WebGL canvas in the same frame as Godot's draw.
    const data = await page.evaluate(() => new Promise(resolve => {
      requestAnimationFrame(() => resolve(document.querySelector('canvas').toDataURL()));
    }));
    const bytes = Buffer.from(data.split(',')[1], 'base64');
    return { bytes, frame: PNG.sync.read(bytes) };
  }

  async function wait(predicate, description, timeout = 20_000) {
    const deadline = Date.now() + timeout;
    do {
      const sample = await capture();
      if (predicate(sample.frame)) return sample;
    } while (Date.now() < deadline);
    assert.fail(`the rendered canvas did not show ${description}`);
  }
  const click = (x, y) => page.mouse.click(...project(page.viewportSize(), x, y));
  const press = key => page.keyboard.press(key);

  async function open(search, predicate) {
    console.log(`${width}×${height} ${search}`);
    url.search = search;
    assert((await page.goto(url.href))?.ok(), 'the exported game is served');
    await page.locator('#status').waitFor({ state: 'hidden', timeout: 40_000 });
    return wait(predicate, search, 30_000);
  }

  async function framesFor(ms = 0) {
    await page.evaluate(ms => new Promise(resolve => {
      const start = performance.now();
      function frame() {
        if (performance.now() - start >= ms) resolve();
        else requestAnimationFrame(frame);
      }
      requestAnimationFrame(frame);
    }), ms);
  }

  async function pulse(key, ms) {
    await page.keyboard.down(key);
    try {
      await framesFor(ms);
    } finally {
      await page.keyboard.up(key);
    }
    await framesFor();
  }

  const slot = name => page.evaluate(name => new Promise(resolve => {
    window.theLastWorldSave.request('read', name, '{}', '{}', json => {
      const result = JSON.parse(json);
      resolve(result.pair?.primary ? JSON.parse(result.pair.primary) : null);
    });
  }), name);

  async function generation(name, expected) {
    for (let i = 0; i < 55; i++) {
      const record = await slot(name);
      if (record?.generation === expected) return record;
      await page.waitForTimeout(65);
    }
    assert.fail(`missing ${name} generation ${expected}`);
  }

  async function saveMenu() {
    await click(652, 27);
    await wait(modal, 'save menu');
  }

  async function fight(result, guard) {
    for (let turn = 0; turn < 35; turn++) {
      // The software renderer may need several real frames for enemy playback.
      const sample = await wait(frame => ready(frame) || result(frame), 'battle command or result', 120_000);
      if (result(sample.frame)) return sample;
      await click(472, guard ? 568 : 523);
      if (!guard) {
        await wait(frame => spot(frame, [584, 522, 803, 553], exact([167, 226, 206])).count > 40,
          'attack target');
        await click(653, 534);
      }
      await page.mouse.move(...project(page.viewportSize(), 1110, 697));
      await wait(frame => !ready(frame), 'command submitted', 45_000);
      await page.waitForTimeout(800);
    }
    assert.fail('battle exceeded the turn budget');
  }

  async function approach(find, label, southOffset = 0, reachable = () => false) {
    const scale = Math.min(width / 1120, height / 704);
    for (let step = 0; step < 25; step++) {
      const { frame } = await capture();
      if (active(frame)) {
        await fight(victory, false);
        await click(544, 566);
        await wait(f => road(f) || mine(f), 'return from random encounter');
        continue;
      }
      const player = hero(frame);
      const target = find(frame);
      if (reachable(frame, target)) return;
      assert(player.count > 2 && target.count > 5,
        `player and ${label} are visible (player ${player.count}, landmark ${target.count})`);
      const dx = (target.x - player.x) / scale;
      const dy = (target.y - player.y) / scale - 11;
      if (Math.hypot(dx, dy) < (southOffset ? 42 : 35)) return;
      const needsBypass = southOffset > 0 && Math.abs(dx) > 24;
      if (needsBypass && (dy > -27 || dy < -54)) {
        // Follow the lower road even when one Web frame moved farther south than intended.
        const correction = dy + southOffset;
        await pulse(correction > 0 ? 's' : 'w', Math.max(65, Math.min(180, Math.abs(correction) / 0.184)));
        continue;
      }
      const vertical = !needsBypass && Math.abs(dy) > Math.abs(dx);
      const distance = vertical ? dy : dx;
      const key = vertical ? (distance > 0 ? 's' : 'w') : (distance > 0 ? 'd' : 'a');
      await pulse(key, Math.max(33, Math.min(390, (Math.abs(distance) - 16) / 0.184)));
    }
    assert.fail(`could not approach ${label}`);
  }

  try {
    const legacyTown = frame => marker(frame, [255, 241, 172]).count > 15 && !modal(frame);
    let legacy;
    if (width === 1120) {
      await open('?prototype=006', legacyTown);
      await saveMenu();
      await press('Enter');
      legacy = await generation('manual', 1);
      assert.equal(legacy.quest_stage, 'not_started');
    }
    await shot('ashford', await open('?prototype=006&exploration_art=1', town));
    if (legacy) {
      await saveMenu();
      await press('ArrowDown');
      await press('Enter');
      await wait(frame => town(frame)
        && spot(frame, [25, 672, 540, 696], (bytes, i) => bytes[i + 1] > bytes[i] + 32).count > 55,
      'original 006 save loaded');
      assert.deepEqual(await slot('manual'), legacy);
    }

    // The south fence sits directly in front of the initial spawn.
    await page.keyboard.down('s');
    await framesFor(300);
    const blocked = await capture();
    await framesFor(260);
    sameMap(blocked.frame, (await capture()).frame);
    await page.keyboard.up('s');

    for (const [key, axis, sign, distance] of [
      ['d', 'x', 1, 90], ['s', 'y', 1, 12], ['a', 'x', -1, 12], ['w', 'y', -1, 12],
    ]) {
      const relative = frame => hero(frame)[axis] - waystone(frame)[axis];
      const before = relative((await capture()).frame);
      await page.keyboard.down(key);
      try {
        await wait(frame => (relative(frame) - before) * sign > distance, `${key} movement`);
      } finally {
        await page.keyboard.up(key);
      }
      await framesFor();
      const stopped = await capture();
      await framesFor(130);
      sameMap(stopped.frame, (await capture()).frame);
    }
    console.log(`${width}: four directions, stop and held input against a fence`);

    await approach(frame => marker(frame, [96, 61, 91]), 'Mara', 0, frame => town(frame) && interactionPrompt(frame));
    const nearMara = await capture();
    await press('e');
    const talking = await wait(dialogue, 'visible lower dialogue card and Japanese lines');
    await shot('mara', talking);
    sameMap(nearMara.frame, talking.frame, 480);
    await page.keyboard.down('d');
    await framesFor(135);
    sameMap(talking.frame, (await capture()).frame, 480);
    await press('Escape');
    await wait(frame => town(frame) && !dialogue(frame), 'dialogue closes');
    await framesFor(120);
    sameMap(nearMara.frame, (await capture()).frame);
    await page.keyboard.up('d');
    assert.equal(await slot('auto'), null, 'cancel leaves the autosave empty');
    await press('e');
    await wait(dialogue, 'second Mara conversation');
    await press('e');
    assert.equal((await generation('auto', 1)).quest_stage, 'investigating');
    await wait(frame => town(frame) && !dialogue(frame), 'acceptance closes the dialogue');

    console.log(`${width}: Mara dialogue, held-key recovery and quest autosave`);
    if (dialogueOnly) {
      assert.deepEqual(errors, []);
      console.log(`PASS ${width}×${height}: Mara dialogue, held-key recovery and quest autosave`);
      return;
    }
    await approach(waystone, 'town waystone', 0, obscuredLandmark(town));
    await press('e');
    await wait(modal, 'region selector');
    await press('Enter');
    await shot('reedmarch', await wait(road, 'Reedmarch road'));
    await approach(entrance, 'mine entrance', 35, obscuredLandmark(road));
    await press('e');
    await shot('hollow-mine', await wait(mine, 'the mine landing'));
    console.log(`${width}: traversed Reedmarch and entered Hollow Mine`);
    const arrived = await generation('auto', 2);
    assert.equal(arrived.progress.map_id, 'hollow_mine');

    await approach(seal, 'warden seal', 0, obscuredLandmark(mine));
    await press('e');
    await shot('warden', await wait(ready, 'Gate Warden command menu'));
    await fight(defeat, true);
    await click(760, 568);
    await shot('returned', await wait(town, 'exploration after a safe return'));
    assert.deepEqual(await slot('auto'), arrived, 'safe return preserves the mine save');

    if (legacy) {
      await open('?prototype=006', legacyTown);
      await saveMenu();
      // Manual load, manual town start, then autosave load.
      for (let i = 0; i < 3; i++) await press('ArrowDown');
      await press('Enter');
      await wait(frame => legacyTown(frame) && spot(frame, typeLabel, violet).count > 8,
        '006 restores the autosave made with 007E');
      assert.deepEqual(await slot('auto'), arrived);
      console.log('PASS: original 006 saves load in 007E and vice versa');
    }
    assert.deepEqual(errors, []);
    console.log(`PASS ${width}×${height}: four directions and idle, Mara, road, mine, Warden and town return`);
  } catch (error) {
    await shot('failure', await capture());
    throw error;
  } finally {
    await page.close();
  }
}

try {
  for (const [width, height] of [[1120, 704], [1024, 768]]) {
    if (!requestedWidth || Number(requestedWidth) === width) await run(width, height);
  }
} finally {
  await browser.close();
}
