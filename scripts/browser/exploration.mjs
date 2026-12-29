import assert from 'node:assert/strict';
import { mkdir, writeFile } from 'node:fs/promises';
import { capture, launch, matchingPixels, waitForFrame } from './rendered.mjs';
import { battleControls, isBattle, outcome } from './battle.mjs';

const roadOnly = process.argv.includes('--road');
const seeded = process.argv.includes('--seeded');
const release = process.argv.includes('--release');
const url = new URL(process.env.PROTO_WEB_URL ?? 'http://127.0.0.1:8765/');
const output = process.env.PROTO_BROWSER_OUTPUT
  ? new URL(process.env.PROTO_BROWSER_OUTPUT.replace(/\/?$/, '/'), 'file:///')
  : new URL(roadOnly ? '../../build/browser-smoke/reedmarch/' : '../../build/browser-smoke/proto-002/', import.meta.url);
const board = { left: 24, top: 88, right: 856, bottom: 664 };
const center = { left: 349, top: 170, right: 771, bottom: 526 };
const regionType = { left: 886, top: 105, right: 1080, bottom: 124 };
const interaction = { left: 886, top: 460, right: 1080, bottom: 515 };
const notice = { left: 886, top: 527, right: 1080, bottom: 592 };
const colors = {
  player: [255, 241, 172],
  npc: [229, 156, 230],
  chest: [242, 165, 66],
  world: [97, 225, 190],
  exit: [137, 200, 255],
  fixed: [255, 105, 87],
  card: [20, 31, 39],
  prompt: [250, 212, 145],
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

const battles = battleControls(page, wait, save);
let nextRandom = 'escape';
let nextVitals;
let escapedInField = false;

async function prepareEncounter(roll = -1, seed = 17) {
  if (!seeded) return;
  assert.equal(await page.evaluate(({ roll, seed }) => {
    window.protoVerificationRoute(roll, seed);
    return window.protoVerificationReady;
  }, { roll, seed }), true, 'The verification build accepts a fixture before movement or battle');
}

async function battleEvidence(label, formation, seed = 657052957, attempt = 1) {
  if (!seeded) return;
  const info = await page.evaluate(() => {
    window.vslContractObserve();
    return JSON.parse(window.vslContractFrame).proto_battle;
  });
  console.log(`D04 ${label} ${JSON.stringify(info)}`);
  assert(info, `${label} starts a real battle`);
  assert.deepEqual([info.formation, info.seed, info.attempt], [formation, seed, attempt],
    `${label} uses the expected formation, seed and attempt`);
}

async function returnFromRandom(shot, region) {
  if (!randomScreens.has(region)) await save(`random-${region}`, shot);
  randomScreens.add(region);
  const strategy = nextRandom;
  await battleEvidence(`${strategy}-${region}`, region === 'dungeon' ? 'mine_wisp' : 'reedmarch_fox');
  if (nextVitals) battles.assertVitals(shot, nextVitals);
  const remaining = await battles.fight(strategy, `${strategy}-${region}`);
  if (strategy === 'victory') nextVitals = remaining;
  if (strategy === 'escape' && region === 'field' && nextVitals) {
    escapedInField = true;
    nextVitals = undefined;
  }
  nextRandom = 'escape';
  await battles.return();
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
    const distance = Math.hypot(target.x - from.x, target.y - from.y);
    // Standing on a landmark can hide most of its sprite behind the player.
    // Require visible pixels of that landmark and a live interaction prompt.
    const reachable = distance < 39 && spot(shot.frame, 'prompt', interaction, 8).count > 20;
    if (reachable) return shot;
    assert(target.count > 14, `${name} landmark is visible`);
    const horizontal = Math.abs(target.x - from.x) >= Math.abs(target.y - from.y);
    const axis = horizontal ? 'x' : 'y';
    const sign = Math.sign(target[axis] - from[axis]);
    const key = horizontal ? (sign > 0 ? right : left) : (sign > 0 ? down : up);
    const milliseconds = Math.min(950, Math.max(65, (Math.abs(target[axis] - from[axis]) - 25) * 5));
    const next = await moveFor(key, milliseconds);
    if (isBattle(next.frame)) await returnFromRandom(next, region);
  }
  throw new Error(`Could not reach the ${name} landmark.`);
}

async function takeLowerRoad() {
  const offsets = [];
  let previousOffset;
  let minimumPulse = 0;
  let shot = await settledFrame();
  for (let step = 0; step < 10; step++) {
    if (isBattle(shot.frame)) {
      await returnFromRandom(shot, 'field');
      shot = await settledFrame();
    }
    assert(inRegion(shot.frame, 'field') && !isModal(shot.frame), 'Reedmarch accepts movement');
    const entrance = spot(shot.frame, 'exit');
    assert(entrance.count > 14, 'The mine entrance is visible when aligning with the road');
    const offset = 34 - (player(shot.frame).y - entrance.y);
    offsets.push(Math.round(offset * 10) / 10);
    // Rows south of the rocks also have room to pass. Accept that space so
    // movement can settle even when a browser frame overshoots the target.
    if (offset < 5 && offset >= -15) {
      console.log(`PASS: lower road offset ${offsets.join(' → ')} px`);
      return;
    }
    // Key dispatch continues while a Chromium frame is rendering. Keep pulses
    // short near the lane and verify the actual displacement after key release.
    minimumPulse = Math.abs(offset - previousOffset) < 0.5 ? minimumPulse + 8 : 0;
    previousOffset = offset;
    const pulse = Math.max(minimumPulse, Math.min(95, (Math.abs(offset) - 4) * 3));
    shot = await moveFor(offset > 0 ? 's' : 'w', pulse);
  }
  assert.fail(`Could not align with the lower Reedmarch road. Offsets in px: ${offsets.join(', ')}`);
}

async function enterModal(tag, description) {
  await page.keyboard.press('e');
  return wait((frame) => modal(frame, tag), description);
}

async function seekFieldEncounter() {
  // Cross the walkable east-west road repeatedly. Headless Godot tests
  // cover exact probability boundaries with an injected roll source.
  for (let pass = 0; pass < 12; pass++) {
    const key = pass % 2 === 0 ? 'd' : 'a';
    await page.keyboard.down(key);
    const until = Date.now() + 3500;
    let shot;
    try {
      do {
        shot = await capture(page);
      } while (!isBattle(shot.frame) && Date.now() < until);
    } finally {
      await page.keyboard.up(key);
    }
    if (isBattle(shot.frame)) {
      await returnFromRandom(shot, 'field');
      return;
    }
  }
  assert.fail('No random encounter appeared in Reedmarch.');
}

async function escapeNearMineWaystone() {
  // Alternate along the gallery by the waystone. Keeping it in range of the
  // post-battle grace distance makes the chest revisit independent of another fight.
  const offsetFromWaystone = (frame) => player(frame).x - spot(frame, 'world').x;
  for (let leg = 0; leg < 36; leg++) {
    const east = leg % 2 === 0;
    const shot = await hold(east ? 'd' : 'a', (frame) => {
      if (isBattle(frame)) return true;
      const offset = offsetFromWaystone(frame);
      return east ? offset >= 130 : offset <= 55;
    }, 'a random encounter or the next point by the mine waystone');
    if (isBattle(shot.frame)) {
      await returnFromRandom(shot, 'dungeon');
      return;
    }
    await settledFrame();
  }
  assert.fail('No dungeon encounter appeared near the mine waystone.');
}

try {
  const response = await page.goto(url.href);
  assert(response?.ok(), 'Web entry point is served');
  const canvas = page.locator('canvas');
  await canvas.waitFor({ state: 'visible' });
  const town = await wait((frame) => inRegion(frame, 'town'), 'the Ashford spawn', 25_000);
  assert(packLoaded, 'Godot loads the exported data pack');
  if (release) {
    assert.equal(await page.evaluate(() => typeof window.protoVerificationRoute), 'undefined',
      'The release has no access to the verification seed or encounter fixtures');
  }
  await prepareEncounter();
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

  if (!roadOnly) await checkBattleRoutes(town, empty, canvas);
  assert.deepEqual(errors, [], 'Chromium reports no JavaScript or console errors');
  console.log(roadOnly
    ? 'PASS: Reedmarch chest and lower road to Hollow Mine'
    : 'PASS D04: fixed battle, victory and EXP, escape, defeat, retry, checkpoint and exploration state');
} catch (error) {
  await page.screenshot({ path: new URL('failure.png', output).pathname, timeout: 10_000 }).catch(() => {});
  if (errors.length) console.error(errors);
  throw error;
} finally {
  await browser.close();
}

async function checkBattleRoutes(town, empty, canvas) {
  await prepareEncounter(0.75);
  await escapeNearMineWaystone();
  const escaped = await settledFrame();
  assert(spot(escaped.frame, 'world').count > 14, 'The waystone is visible after escaping the mine encounter');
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
  // Test victory from a fresh party so the earlier dungeon encounters cannot
  // leave the victory scenario with a single combatant at critically low HP.
  await startInReedmarch(canvas);
  await takeLowerRoad();
  nextRandom = 'victory';
  await prepareEncounter(0.0);
  await seekFieldEncounter();
  await prepareEncounter(0.0);
  await seekFieldEncounter();
  assert(escapedInField, 'A later battle retains HP and AP from the victory before escaping');

  // Use the waystones on a fresh start to reach the Lantern seal within entry grace.
  // This gives the fixed battle the initial two-person party regardless of the earlier route.
  await startInReedmarch(canvas);
  await approach('chest', 'field');
  await page.keyboard.press('e');
  await wait((frame) => inRegion(frame, 'field') && spot(frame, 'chest').count === 0,
    'the opened Reedmarch chest before checkpoint restore');
  await approach('world', 'field');
  await enterModal('world', 'unlocked Hollow Mine destination');
  await page.mouse.click(558, 427);
  await wait((frame) => inRegion(frame, 'dungeon'), 'Hollow Mine from the Reedmarch waystone');
  const beforeFixed = await approach('fixed', 'dungeon');
  await page.keyboard.press('e');
  await wait(isBattle, 'the real fixed encounter');
  await battleEvidence('fixed-victory', 'mine_warden');
  await page.keyboard.press('e');
  await save('fixed', await battles.fixedCommand());
  const fixedVitals = await battles.fight('fixed', 'fixed-victory');
  await page.keyboard.down('d');
  await battles.return();
  const returned = await wait((frame) => inRegion(frame, 'dungeon'), 'return from the fixed encounter');
  await page.waitForTimeout(260);
  const held = await settledFrame();
  await page.keyboard.up('d');
  assert(Math.hypot(player(beforeFixed.frame).x - player(returned.frame).x,
    player(beforeFixed.frame).y - player(returned.frame).y) < 2, 'Battle returns to the same position');
  assert(Math.hypot(player(held.frame).x - player(returned.frame).x,
    player(held.frame).y - player(returned.frame).y) < 1, 'Held movement is suppressed after battle return');
  await save('fixed-return', returned);

  await page.keyboard.press('e');
  const repeat = await wait(isBattle, 'the repeatable Lantern seal encounter');
  await battleEvidence('defeat', 'mine_warden', 4014854217);
  battles.assertVitals(repeat, fixedVitals);
  await battles.fight('guard', 'defeat');
  await battles.retry();
  const restarted = await wait((frame) => isBattle(frame) && !outcome(frame), 'the new attempt');
  await battleEvidence('retry-defeat', 'mine_warden', 4014854217, 2);
  battles.assertVitals(restarted, fixedVitals);
  await save('retry', restarted);
  await battles.fight('guard', 'retry-defeat');
  await battles.checkpoint();
  const restored = await wait((frame) => inRegion(frame, 'town'), 'the Ashford checkpoint');
  assert(Math.hypot(player(town.frame).x - player(restored.frame).x,
    player(town.frame).y - player(restored.frame).y) < 1, 'Checkpoint restores the initial spawn');
  await save('checkpoint', restored);
  await approach('world', 'town');
  await enterModal('world', 'the waystone after restoring the checkpoint');
  await page.keyboard.press('Enter');
  await wait((frame) => inRegion(frame, 'field') && spot(frame, 'chest').count > 14,
    'the restored, unopened Reedmarch chest');
}

async function startInReedmarch(canvas) {
  await page.reload();
  await wait((frame) => inRegion(frame, 'town'), 'the new Ashford spawn', 25_000);
  await prepareEncounter();
  await canvas.click({ position: { x: 360, y: 376 } });
  await approach('world', 'town');
  await enterModal('world', 'the town waystone');
  await page.keyboard.press('Enter');
  await wait((frame) => inRegion(frame, 'field'), 'Reedmarch');
}
