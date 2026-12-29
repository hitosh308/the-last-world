import assert from 'node:assert/strict';
import { mkdir, writeFile } from 'node:fs/promises';
import { isBattle } from './battle.mjs';
import { capture, launch, matchingPixels, waitForFrame } from './rendered.mjs';

const url = new URL(process.env.PROTO_WEB_URL ?? 'http://127.0.0.1:8765/');
const equipment = process.argv.includes('--equipment');
const profile = equipment ? '005' : '004';
url.searchParams.set('prototype', profile);
if (equipment) url.searchParams.set('demo', '1');
const output = process.env.PROTO_BROWSER_OUTPUT
  ? new URL(process.env.PROTO_BROWSER_OUTPUT.replace(/\/?$/, '/'), 'file:///')
  : new URL(`../../build/browser-smoke/proto-${profile}/`, import.meta.url);

const box = (left, top, right, bottom) => ({ left, top, right, bottom });
const board = box(24, 88, 856, 664);
const colors = {
  player: [255, 241, 172], waystone: [97, 225, 190], seal: [255, 105, 87],
  chest: [242, 165, 66], prompt: [250, 212, 145], modal: [20, 31, 39],
  town: [126, 196, 157], field: [186, 188, 116], dungeon: [165, 164, 210],
  panel: [17, 31, 40], light: [233, 238, 231], mint: [167, 226, 206],
  amber: [240, 196, 138], coral: [255, 166, 142], loot: [145, 219, 186],
};

const near = (data, index, rgb, tolerance = 4) =>
  rgb.every((value, channel) => Math.abs(value - data[index + channel]) <= tolerance);
const spot = (frame, name, area = board, tolerance = 0) => matchingPixels(
  frame, area, (data, index) => near(data, index, colors[name], tolerance),
);
const pixel = (frame, x, y, rgb) => near(frame.data, (frame.width * y + x) * 4, rgb);
const player = (frame) => spot(frame, 'player');
const inRegion = (frame, region) =>
  player(frame).count > 25 && spot(frame, region, box(886, 105, 1080, 124), 10).count > 8;
const hasPrompt = (frame) => spot(frame, 'prompt', box(886, 460, 1080, 515), 8).count > 20;
const growthOpen = (frame) =>
  spot(frame, 'light', box(22, 31, 362, 66), 4).count > 380
  && spot(frame, 'mint', box(23, 74, 246, 100), 4).count > 80;
const resultColors = { victory: 'mint', escaped: 'amber', defeat: 'coral' };
const outcome = (frame) => pixel(frame, 247, 178, colors.panel)
  ? Object.keys(resultColors).find((key) => spot(frame, resultColors[key], box(267, 108, 488, 173), 4).count > 190)
  : undefined;
const ready = (frame) => isBattle(frame) && !outcome(frame)
  && [[24, 43, 53], [38, 66, 76]].some((color) => pixel(frame, 45, 526, color));
const linkGauge = (frame, result = false) => {
  const tint = result ? colors.amber.map((value, i) => Math.round((value * 70 + [7, 16, 24][i] * 185) / 255)) : colors.amber;
  return matchingPixels(frame, box(40, 455, 140, 456), (data, index) => near(data, index, tint)).count;
};
const fieldGauge = (frame) => spot(frame, 'mint', box(844, 453, 944, 454), 4).count;

function changed(before, after, area) {
  return matchingPixels(after, area, (data, i) =>
    Math.abs(data[i] - before.data[i]) + Math.abs(data[i + 1] - before.data[i + 1])
      + Math.abs(data[i + 2] - before.data[i + 2]) > 35).count;
}

await mkdir(output, { recursive: true });
const browser = await launch();
const page = await browser.newPage({ viewport: { width: 1120, height: 704 }, deviceScaleFactor: 1 });
const errors = [];
let packLoaded = false;
page.on('response', (response) => {
  if (new URL(response.url()).pathname.endsWith('/index.pck')) packLoaded = response.ok();
});
page.on('pageerror', (error) => errors.push(error.message));
page.on('console', (message) => {
  if (message.type() === 'error') errors.push(message.text());
});
const wait = (predicate, label, timeout = 9000) => waitForFrame(page, predicate, timeout, label);
const save = (name, shot) => writeFile(new URL(`${name}.png`, output), shot.bytes);
const click = (x, y) => page.mouse.click(x, y);

async function releaseAfter(key, action) {
  await page.keyboard.down(key);
  try {
    return await action();
  } finally {
    await page.keyboard.up(key);
  }
}

async function settledFrame() {
  await page.evaluate(() => new Promise((resolve) => requestAnimationFrame(() => requestAnimationFrame(resolve))));
  return capture(page);
}

async function approach(name) {
  let seen = false;
  for (let step = 0; step < 12; step++) {
    const { frame } = await settledFrame();
    const target = spot(frame, name);
    const from = player(frame);
    const visible = target.count > 14;
    const dx = target.x - from.x;
    const dy = target.y - from.y;
    // A character standing on a landmark can cover its colored marker. The
    // live interaction prompt and the subsequent panel still verify arrival.
    if (hasPrompt(frame) && from.count > 25 && (visible ? Math.hypot(dx, dy) < 39 : seen)) return;
    assert(visible, `The ${name} is visible`);
    seen = true;
    const horizontal = Math.abs(dx) >= Math.abs(dy);
    const distance = horizontal ? dx : dy;
    const key = horizontal ? (distance > 0 ? 'd' : 'a') : (distance > 0 ? 's' : 'w');
    const duration = Math.max(55, Math.min(800, (Math.abs(distance) - 24) * 5));
    await releaseAfter(key, () => page.waitForTimeout(duration));
  }
  assert.fail(`Could not approach the ${name}`);
}

async function openWorldMap() {
  await page.keyboard.press('e');
  await wait((frame) => spot(frame, 'modal', box(349, 170, 771, 526), 1).count > 4500
    && spot(frame, 'waystone', box(349, 170, 771, 526), 18).count > 12, 'the world map');
}

async function startReedmarch() {
  packLoaded = false;
  const response = await page.goto(url.href);
  assert(response?.ok(), `The ${profile} Web entry is served`);
  await page.locator('canvas').waitFor({ state: 'visible' });
  const ashford = await wait((frame) => inRegion(frame, 'town'), 'the Ashford spawn', 25_000);
  assert(packLoaded, 'Godot loads the trial data pack');
  await click(360, 376);
  await approach('waystone');
  await openWorldMap();
  await page.keyboard.press('Enter');
  const field = await wait((frame) => inRegion(frame, 'field'), 'the Reedmarch road spawn');
  return { ashford, field };
}

async function seekRandom() {
  // Use the parallel east/west lane south of the road's obstacles.
  const initial = await capture(page);
  const chest = spot(initial.frame, 'chest');
  if (chest.count > 14 && player(initial.frame).y - chest.y < 22) {
    // Let go before taking a screenshot so a slow frame cannot keep walking south.
    await releaseAfter('s', () => page.waitForTimeout(180));
  }
  for (let pass = 0; pass < 12; pass++) {
    const current = await capture(page);
    if (isBattle(current.frame)) return current;
    const key = pass % 2 === 0 ? 'd' : 'a';
    const found = await releaseAfter(key, async () => {
      const end = Date.now() + 3550;
      do {
        const shot = await capture(page);
        if (isBattle(shot.frame)) return shot;
      } while (Date.now() < end);
      return null;
    });
    if (found) return found;
  }
  assert.fail('No Reedmarch encounter after twelve passes');
}

async function fight(action, result) {
  let shot = await wait((frame) => ready(frame) || outcome(frame), 'the live command menu');
  for (let turn = 0; turn < 30 && !outcome(shot.frame); turn++) {
    if (action === 'attack') {
      await click(95, 535);
      await wait((frame) => spot(frame, 'mint', box(436, 518, 751, 613), 4).count > 45, 'the attack target');
      await click(486, 535);
    } else {
      await click(action === 'guard' ? 95 : 285, action === 'guard' ? 566 : 598);
    }
    await page.mouse.move(1108, 692);
    await wait((frame) => !ready(frame), `the ${action} command to resolve`);
    shot = await wait((frame) => ready(frame) || outcome(frame), 'the next command or result', 14_000);
  }
  assert.equal(outcome(shot.frame), result, `The ${action} route reaches ${result}`);
  return shot;
}

async function lynxRoute() {
  await startReedmarch();
  await page.keyboard.press('g');
  const overview = await wait(growthOpen, 'the real growth screen');
  await save('01-growth-overview', overview);
  await click(989, 146);
  const formation = await wait((frame) => growthOpen(frame)
    && changed(overview.frame, frame, box(290, 183, 604, 420)) > 4500, 'the formation tab');
  await click(418, 564);
  const edited = await wait((frame) => growthOpen(frame)
    && changed(formation.frame, frame, box(40, 199, 194, 225)) > 80
    && spot(frame, 'amber', box(23, 642, 227, 672), 4).count > 50, 'Mira to move to reserve');
  await save('02-mira-reserve', edited);
  await click(1020, 51);
  await wait((frame) => inRegion(frame, 'field'), 'exploration after closing growth');

  await seekRandom();
  const normal = await wait(ready, 'the first random battle');
  assert.equal(spot(normal.frame, 'mint', box(836, 450, 1070, 460), 4).count, 0, 'The normal enemy has no field gauge');
  assert(spot(normal.frame, 'light', box(161, 361, 276, 391), 4).count < 25, 'Mira is off the active field');
  assert.equal(linkGauge(normal.frame), 0, 'Rowan begins with an empty link gauge');
  await save('03-random-encounter', normal);

  const won = await fight('attack', 'victory');
  const gauge = linkGauge(won.frame, true);
  assert(gauge >= 8, 'Winning actively accrues link gauge');
  assert(spot(won.frame, 'light', box(270, 226, 560, 277), 4).count > 200, 'Victory displays learning and sync rewards');
  await save('04-victory-rewards', won);
  await click(408, 566);
  await wait((frame) => inRegion(frame, 'field'), 'return to Reedmarch');
  await page.keyboard.press('g');
  const grown = await wait(growthOpen, 'growth after victory');
  for (const [label, area] of [
    ['EXP', box(365, 218, 446, 241)],
    ['Link gauge', box(290, 302, 412, 325)],
    ['Unlinked learning', box(286, 488, 449, 512)],
  ]) {
    assert(changed(overview.frame, grown.frame, area) > 18, `${label} changes in the real growth view`);
  }
  await save('05-growth-after-victory', grown);
  await click(1020, 51);
  await wait((frame) => inRegion(frame, 'field'), 'return from the growth view');
  await seekRandom();
  const next = await wait(ready, 'the next random battle');
  assert.equal(linkGauge(next.frame), gauge, 'The next battle starts with the gauge earned at victory');
  await save('06-gauge-carries-to-next-battle', next);
  await save('07-escape', await fight('escape', 'escaped'));
  await click(408, 566);
  await wait((frame) => inRegion(frame, 'field'), 'return after escape');
  console.log('PASS: 004 growth, formation, normal victory, rewards, gauge carry and escape');

  const { ashford } = await startReedmarch();
  await approach('waystone');
  await openWorldMap();
  await click(558, 427);
  await wait((frame) => inRegion(frame, 'dungeon'), 'Hollow Mine via the unlocked waystone');
  await approach('seal');
  await page.keyboard.press('e');
  const boss = await wait(ready, 'Gate Warden from the Lantern seal');
  assert(fieldGauge(boss.frame) >= 95, 'Gate Warden has a full field separate from HP and AP');
  assert(pixel(boss.frame, 366, 599, [20, 35, 43]), 'The fixed encounter disables Escape');
  await save('08-gate-warden', boss);
  await save('09-defeat', await fight('guard', 'defeat'));
  await click(370, 566);
  const retried = await wait(ready, 'a fresh attempt after Retry battle');
  assert.equal(fieldGauge(retried.frame), fieldGauge(boss.frame), 'Retry restores the field');
  assert.equal(linkGauge(retried.frame), linkGauge(boss.frame), 'Retry restores the starting link gauge');
  await save('10-retry', retried);
  await fight('guard', 'defeat');
  await click(690, 566);
  const restored = await wait((frame) => inRegion(frame, 'town'), 'the Ashford checkpoint');
  assert(Math.hypot(player(ashford.frame).x - player(restored.frame).x,
    player(ashford.frame).y - player(restored.frame).y) < 2, 'Restore returns to the original spawn');
  await save('11-checkpoint', restored);
  console.log('PASS: 004 fixed encounter, boss field, defeat, retry and checkpoint');
}

async function equipmentRoute() {
  await startReedmarch();
  await seekRandom();
  await save('01-first-fox', await wait(ready, 'the demo fox encounter'));
  await save('02-victory', await fight('attack', 'victory'));
  await click(408, 566);
  const lootNotice = box(886, 527, 1080, 610);
  const returned = await wait((frame) => inRegion(frame, 'field')
    && spot(frame, 'loot', lootNotice, 5).count > 115, 'the equipment reward in the exploration HUD');
  await save('03-loot-notice', returned);

  await page.keyboard.press('g');
  const growth = await wait(growthOpen, 'growth after the fox victory');
  await click(1004, 147);
  const equipmentPanel = box(290, 184, 1080, 304);
  await wait((frame) => growthOpen(frame) && changed(growth.frame, frame, equipmentPanel) > 4500, 'the Equipment tab');
  await click(865, 230);
  const coatCandidate = box(290, 368, 527, 414);
  const armor = await wait((frame) => spot(frame, 'light', coatCandidate, 4).count > 65,
    'owned armor candidates including the new coat');
  await save('04-armor-candidates', armor);

  // The v2 view lists Unequip first, then the newly acquired coat.
  await click(418, 390);
  const statChanges = box(541, 321, 872, 360);
  const comparison = await wait((frame) => spot(frame, 'mint', statChanges, 4).count > 60,
    'the positive stat change for the new coat');
  await save('05-coat-comparison', comparison);

  await click(778, 603);
  await page.mouse.move(1108, 692);
  const current = box(541, 325, 825, 421);
  const equipped = await wait((frame) => growthOpen(frame)
    && changed(comparison.frame, frame, current) > 250
    && spot(frame, 'amber', box(23, 642, 280, 672), 4).count > 50, 'the applied equipment change');
  await save('06-equipped-coat', equipped);

  await click(1020, 51);
  await wait((frame) => inRegion(frame, 'field'), 'exploration after equipping');
  await seekRandom();
  await save('07-next-battle', await wait(ready, 'the next battle with the changed loadout'));
  console.log('PASS: 005 demo fox victory, returned loot, armor comparison, equip, and next encounter');
}

try {
  if (equipment) await equipmentRoute();
  else await lynxRoute();
  assert.deepEqual(errors, [], 'Chromium reports no JavaScript or console errors');
} catch (error) {
  await page.screenshot({ path: new URL('failure.png', output).pathname, timeout: 10_000 }).catch(() => {});
  if (errors.length) console.error(errors);
  throw error;
} finally {
  await browser.close();
}
