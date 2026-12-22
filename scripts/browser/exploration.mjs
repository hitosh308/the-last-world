import assert from 'node:assert/strict';
import { mkdir, writeFile } from 'node:fs/promises';
import { capture, launch, matchingPixels, waitForFrame } from './rendered.mjs';

const url = new URL(process.env.PROTO_WEB_URL ?? 'http://127.0.0.1:8765/');
const output = new URL('../../build/browser-smoke/proto-002/', import.meta.url);
const board = { left: 24, top: 88, right: 856, bottom: 664 };
const center = { left: 349, top: 170, right: 771, bottom: 526 };
const regionType = { left: 886, top: 105, right: 1080, bottom: 124 };
const notice = { left: 886, top: 527, right: 1080, bottom: 592 };
const colors = {
  player: [255, 241, 172],
  npc: [229, 156, 230],
  chest: [242, 165, 66],
  world: [97, 225, 190],
  exit: [137, 200, 255],
  fixed: [255, 105, 87],
  card: [20, 31, 39],
  town: [126, 196, 157],
  field: [186, 188, 116],
  dungeon: [165, 164, 210],
};

function spot(frame, name, area = board, tolerance = 0) {
  const target = colors[name];
  return matchingPixels(frame, area, (rgba, index) =>
    target.every((channel, component) => Math.abs(rgba[index + component] - channel) <= tolerance));
}

const player = (frame) => spot(frame, 'player');
const inRegion = (frame, region) => player(frame).count > 25 && spot(frame, region, regionType, 10).count > 8;
const isModal = (frame) => spot(frame, 'card', center, 1).count > 4500;
const modal = (frame, tag) => isModal(frame) && spot(frame, tag, center, 18).count > 12;
const isRandom = (frame) => modal(frame, 'chest');

function difference(before, after, area) {
  return matchingPixels(after, area, (rgba, i) =>
    Math.abs(rgba[i] - before.data[i]) + Math.abs(rgba[i + 1] - before.data[i + 1])
    + Math.abs(rgba[i + 2] - before.data[i + 2]) > 35).count;
}

await mkdir(output, { recursive: true });
const browser = await launch();
const page = await browser.newPage({ viewport: { width: 1120, height: 704 }, deviceScaleFactor: 1 });
const errors = [];
const randomScreens = new Set();
let packLoaded = false;
page.on('response', (response) => {
  if (new URL(response.url()).pathname.endsWith('/index.pck')) packLoaded = response.ok();
});
page.on('pageerror', (error) => errors.push(error.message));
page.on('console', (message) => {
  if (message.type() === 'error') errors.push(message.text());
});

const wait = (predicate, description, timeout = 6000) => waitForFrame(page, predicate, timeout, description);

async function settledFrame() {
  await page.evaluate(() => new Promise((resolve) => requestAnimationFrame(() => requestAnimationFrame(resolve))));
  return capture(page);
}

async function hold(key, predicate, description, timeout) {
  await page.keyboard.down(key);
  try {
    return await wait(predicate, description, timeout);
  } finally {
    await page.keyboard.up(key);
  }
}

async function moveFor(key, milliseconds) {
  await page.keyboard.down(key);
  try {
    await page.waitForTimeout(milliseconds);
  } finally {
    await page.keyboard.up(key);
  }
  return settledFrame();
}

async function save(name, shot) {
  await writeFile(new URL(`${name}.png`, output), shot.bytes);
}

async function returnFromRandom(shot, region) {
  if (!randomScreens.has(region)) await save(`random-${region}`, shot);
  randomScreens.add(region);
  await page.keyboard.press('e');
  await wait((frame) => inRegion(frame, region) && !isModal(frame), `return to the ${region}`);
  await settledFrame();
}

// Each approach measures the moving character against the landmark in the rendered canvas.
// The difference remains usable when Camera2D scrolls both world and character.
async function approach(name, region, keys = ['d', 'a', 's', 'w']) {
  const [right, left, down, up] = keys;
  for (let attempt = 0; attempt < 12; attempt++) {
    const shot = await settledFrame();
    const from = player(shot.frame);
    const target = spot(shot.frame, name);
    assert(target.count > 14, `${name} landmark is visible`);
    if (Math.hypot(target.x - from.x, target.y - from.y) < 39) return shot;
    const horizontal = Math.abs(target.x - from.x) >= Math.abs(target.y - from.y);
    const axis = horizontal ? 'x' : 'y';
    const sign = Math.sign(target[axis] - from[axis]);
    const key = horizontal ? (sign > 0 ? right : left) : (sign > 0 ? down : up);
    const milliseconds = Math.min(950, Math.max(65, (Math.abs(target[axis] - from[axis]) - 25) * 5));
    const next = await moveFor(key, milliseconds);
    if (isRandom(next.frame)) await returnFromRandom(next, region);
  }
  throw new Error(`Could not reach the ${name} landmark.`);
}

async function takeLowerRoad() {
  let shot = await settledFrame();
  for (let attempt = 0; attempt < 10; attempt++) {
    if (isRandom(shot.frame)) {
      await returnFromRandom(shot, 'field');
      shot = await settledFrame();
    }
    const offset = 34 - (player(shot.frame).y - spot(shot.frame, 'exit').y);
    if (Math.abs(offset) < 5) return;
    shot = await moveFor(offset > 0 ? 's' : 'w', Math.max(25, Math.abs(offset) * 5));
  }
  assert.fail('Could not align with the lower Reedmarch road.');
}

async function enterModal(tag, description) {
  await page.keyboard.press('e');
  return wait((frame) => modal(frame, tag), description);
}

async function seekRandom(region) {
  if (randomScreens.has(region)) return;
  // Cross the walkable east-west road/gallery repeatedly. Headless Godot tests
  // cover exact probability boundaries with an injected roll source.
  for (let pass = 0; pass < 12; pass++) {
    const key = pass % 2 === 0 ? 'd' : 'a';
    const shot = await moveFor(key, 4300);
    if (isRandom(shot.frame)) {
      await returnFromRandom(shot, region);
      return;
    }
  }
  assert.fail(`No random encounter appeared in the ${region}.`);
}

try {
  const response = await page.goto(url.href);
  assert(response?.ok(), 'Web entry point is served');
  const canvas = page.locator('canvas');
  await canvas.waitFor({ state: 'visible' });
  const town = await wait((frame) => inRegion(frame, 'town'), 'the Ashford spawn', 25_000);
  assert(packLoaded, 'Godot loads the exported data pack');
  assert(Math.abs(player(town.frame).x - 360) < 3, 'Town uses the recorded spawn');
  await save('town', town);
  await canvas.click({ position: { x: 360, y: 376 } });

  const blocked = await moveFor('ArrowDown', 420);
  const south = (player(blocked.frame).y - spot(blocked.frame, 'world').y)
    - (player(town.frame).y - spot(town.frame, 'world').y);
  assert(south > 3 && south < 10, 'The player stops at the town fence');
  await approach('npc', 'town');
  const first = await enterModal('npc', 'Mara’s dialogue');
  await page.keyboard.down('d');
  await page.keyboard.press('e');
  await wait((frame) => modal(frame, 'npc') && difference(first.frame, frame, center) > 100,
    'the second line of Mara’s dialogue');
  await page.keyboard.press('Escape');
  const closed = await wait((frame) => inRegion(frame, 'town') && !isModal(frame), 'closed dialogue');
  await page.waitForTimeout(260);
  await page.keyboard.up('d');
  const still = await settledFrame();
  assert(Math.abs(player(still.frame).x - player(closed.frame).x) < 1, 'Holding movement through dialogue close leaves the player still');
  console.log('PASS: town, arrow/WASD movement, fence collision and modal input');

  const gate = await approach('world', 'town', ['ArrowRight', 'ArrowLeft', 's', 'w']);
  assert(player(gate.frame).x < 450 && spot(gate.frame, 'world').x < spot(town.frame, 'world').x - 60,
    'Camera scrolls as the player approaches the town waystone');
  await save('world', await enterModal('world', 'world destination selection'));
  await page.keyboard.press('Enter');
  const field = await wait((frame) => inRegion(frame, 'field'), 'the Reedmarch road spawn');
  assert(Math.abs(player(field.frame).x - 232) < 3, 'Reedmarch uses its road spawn');
  await save('field', field);

  await approach('chest', 'field');
  await page.keyboard.press('e');
  const found = await wait((frame) => player(frame).count > 25 && spot(frame, 'chest').count === 0,
    'the opened chest');
  await page.keyboard.press('e');
  const empty = await wait((frame) => difference(found.frame, frame, notice) > 40,
    'the empty chest message');
  await save('chest', found);

  // Move to the parallel strip of road to pass the rocks south of the mine entrance.
  await takeLowerRoad();
  await approach('exit', 'field');
  await page.keyboard.press('e');
  const dungeon = await wait((frame) => inRegion(frame, 'dungeon'), 'the Hollow Mine landing');
  assert(Math.abs(player(dungeon.frame).x - 232) < 3, 'Hollow Mine uses its landing spawn');
  await save('dungeon', dungeon);
  console.log('PASS: world chart to Reedmarch, chest acquired once and direct entry to Hollow Mine');

  const beforeFixed = await approach('fixed', 'dungeon');
  const battle = await enterModal('fixed', 'the fixed encounter');
  await save('fixed', battle);
  await page.keyboard.press('Enter');
  const returned = await wait((frame) => inRegion(frame, 'dungeon'), 'return from the fixed encounter');
  assert(Math.hypot(player(beforeFixed.frame).x - player(returned.frame).x,
    player(beforeFixed.frame).y - player(returned.frame).y) < 5, 'Battle returns to the same position');
  await seekRandom('dungeon');

  // The other end of the gallery can be beyond the camera after the encounter.
  for (let attempt = 0; attempt < 8; attempt++) {
    const shot = await settledFrame();
    if (spot(shot.frame, 'world').count > 14) break;
    const next = await hold('a', (frame) => isRandom(frame) || spot(frame, 'world').count > 14,
      'the waystone back from the gallery');
    if (isRandom(next.frame)) await returnFromRandom(next, 'dungeon');
  }
  await approach('world', 'dungeon');
  await enterModal('world', 'the mine waystone');
  await page.keyboard.press('ArrowDown');
  await page.keyboard.press('Enter');
  const revisit = await wait((frame) => inRegion(frame, 'field'), 'a revisit to Reedmarch from the mine');
  assert(spot(revisit.frame, 'chest').count === 0, 'Revisited chest is still open');
  await moveFor('d', 230);
  await page.keyboard.press('e');
  await wait((frame) => difference(empty.frame, frame, notice) < 10, 'the same empty chest message');
  await takeLowerRoad();
  await seekRandom('field');
  assert.deepEqual(errors, [], 'Chromium reports no JavaScript or console errors');
  console.log('PASS: fixed encounter, random encounters in both regions, battle return and chest state on revisit');
} catch (error) {
  await page.screenshot({ path: new URL('failure.png', output).pathname, timeout: 10_000 }).catch(() => {});
  if (errors.length) console.error(errors);
  throw error;
} finally {
  await browser.close();
}
