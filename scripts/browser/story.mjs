import assert from 'node:assert/strict';
import { mkdir, mkdtemp, readFile, rm, writeFile } from 'node:fs/promises';
import { chromium } from 'playwright';
import { PNG } from 'pngjs';
import { isBattle } from './battle.mjs';
import { capture, matchingPixels, waitForFrame } from './rendered.mjs';

const url = new URL(process.env.PROTO_WEB_URL ?? 'http://127.0.0.1:8765/');
url.searchParams.set('prototype', '006');
const battleFx = process.argv.includes('--battle-fx');
const output = new URL(`../../build/browser-smoke/${battleFx ? 'proto-007b' : 'proto-006'}/`, import.meta.url);
await mkdir(output, { recursive: true });
const profile = await mkdtemp(new URL('profile-', output).pathname);
const context = await chromium.launchPersistentContext(profile, {
  executablePath: process.env.BROWSER_EXECUTABLE || undefined,
  headless: true,
  viewport: { width: 1120, height: 704 },
  deviceScaleFactor: 1,
  args: ['--use-gl=angle', '--use-angle=swiftshader', '--enable-unsafe-swiftshader'],
});
console.log(`Chromium ${context.browser()?.version() ?? 'persistent context'} · ${url}`);
let page = context.pages()[0];
const errors = [];
const box = (left, top, right, bottom) => ({ left, top, right, bottom });
const center = box(340, 130, 780, 570);
const world = box(24, 88, 856, 664);
const colors = {
  player: [255, 241, 172], mara: [229, 156, 230], waystone: [97, 225, 190],
  entrance: [137, 200, 255], seal: [255, 105, 87], chest: [242, 165, 66],
  card: [20, 31, 39], town: [126, 196, 157], field: [186, 188, 116],
  mine: [165, 164, 210], mint: [167, 226, 206], red: [255, 166, 142],
  amber: [240, 196, 138],
};

function watch(tab) {
  tab.on('pageerror', (error) => errors.push(error.message));
  tab.on('console', (message) => {
    if (message.type() === 'error') errors.push(message.text());
  });
}

const near = (pixels, index, rgb, tolerance = 4) =>
  rgb.every((color, channel) => Math.abs(pixels[index + channel] - color) <= tolerance);
const at = (frame, x, y, color) => near(frame.data, (y * frame.width + x) * 4, color);
const spot = (frame, name, area = world, tolerance = 0) => matchingPixels(
  frame, area, (pixels, index) => near(pixels, index, colors[name], tolerance),
);
const player = (frame) => spot(frame, 'player');
const modal = (frame) => spot(frame, 'card', center, 1).count > 4500;
const region = (frame, name) => player(frame).count > 25
  && spot(frame, name, box(886, 105, 1080, 124), 10).count > 8 && !modal(frame);
const wait = (predicate, description, timeout = 10_000) => waitForFrame(page, predicate, timeout, description);
const click = (x, y) => page.mouse.click(x, y);
const saved = (frame) => near(frame.data, 0, [10, 16, 21], 6)
  && matchingPixels(frame, box(24, 670, 540, 700), (pixels, index) =>
    pixels[index] > 100 && pixels[index + 1] > pixels[index] + 35).count > 65;

function outcome(frame) {
  if (!at(frame, 247, 178, [17, 31, 40])) return undefined;
  return Object.entries({ victory: 'mint', escaped: 'amber', defeat: 'red' }).find(([, color]) =>
    spot(frame, color, box(267, 108, 488, 173), 4).count > 190)?.[0];
}
const battle = (frame) => Boolean(outcome(frame)) || isBattle(frame);
const ready = (frame) => battle(frame) && !outcome(frame)
  && [[24, 43, 53], [38, 66, 76]].some((color) => at(frame, 45, 526, color));
const saveShot = (name, shot) => writeFile(new URL(`${name}.png`, output), shot.bytes);

async function settle() {
  await page.waitForTimeout(55);
  return capture(page);
}

async function pulse(key, ms) {
  await page.keyboard.down(key);
  try {
    await page.waitForTimeout(ms);
  } finally {
    await page.keyboard.up(key);
  }
}

async function fight(strategy, expected) {
  let shot = await wait((frame) => ready(frame) || outcome(frame), 'a battle command or result');
  for (let turn = 0; turn < 30 && !outcome(shot.frame); turn++) {
    if (strategy === 'guard') {
      await click(95, 566);
    } else {
      await click(95, 535);
      await wait((frame) => spot(frame, 'mint', box(436, 518, 751, 614), 4).count > 45, 'attack target');
      await click(486, 535);
    }
    await page.mouse.move(1108, 692);
    await wait((frame) => !ready(frame) || outcome(frame), 'submitted battle command');
    shot = await wait((frame) => ready(frame) || outcome(frame), 'next battle command or result', 45_000);
  }
  assert.equal(outcome(shot.frame), expected, `${strategy} → ${expected}`);
  return shot;
}

async function winRandom(name) {
  const won = await fight('attack', 'victory');
  if (name) await saveShot(name, won);
  await click(408, 566);
  await wait((frame) => region(frame, 'field') || region(frame, 'mine'), 'return from a random encounter');
}

async function approach(name) {
  const offsets = [];
  for (let step = 0; step < 30; step++) {
    const { frame } = await settle();
    if (battle(frame)) {
      await winRandom();
      continue;
    }
    const target = spot(frame, name);
    const position = player(frame);
    assert(target.count > 14, `${name} landmark is visible`);
    const dx = target.x - position.x;
    const dy = target.y - position.y;
    offsets.push([Math.round(dx), Math.round(dy)]);
    if (Math.hypot(dx, dy) < 44) return;
    const horizontal = Math.abs(dx) >= Math.abs(dy);
    const value = horizontal ? dx : dy;
    const key = horizontal ? (value > 0 ? 'd' : 'a') : (value > 0 ? 's' : 'w');
    const limit = Math.abs(value) < 110 ? 110 : 370;
    await pulse(key, Math.max(60, Math.min(limit, (Math.abs(value) - 25) * 3)));
  }
  assert.fail(`Could not approach ${name} (dx, dy): ${JSON.stringify(offsets)}`);
}

async function lowerRoad() {
  const offsets = [];
  for (let step = 0; step < 22; step++) {
    const { frame } = await settle();
    if (battle(frame)) {
      await winRandom();
      continue;
    }
    const position = player(frame);
    const target = spot(frame, 'entrance');
    assert(target.count > 14, 'mine entrance is visible');
    const dx = target.x - position.x;
    const dy = position.y - target.y;
    offsets.push([Math.round(dx), Math.round(dy)]);
    if (Math.hypot(dx, dy) < 42) return;
    // Pass south of the rocks until the entrance is within interaction range.
    const align = dy < 31 || dy > 42;
    const key = align ? (dy < 31 ? 's' : 'w') : (dx > 0 ? 'd' : 'a');
    const remaining = align ? Math.abs(dy - 36) : Math.abs(dx) - 12;
    await pulse(key, Math.max(42, Math.min(500, remaining * 5)));
  }
  assert.fail(`Could not traverse the lower Reedmarch road (dx, dy): ${JSON.stringify(offsets)}`);
}

async function reedmarch() {
  await approach('waystone');
  await page.keyboard.press('e');
  await wait(modal, 'region chart');
  await page.keyboard.press('Enter');
  await wait((frame) => region(frame, 'field'), 'Reedmarch road');
}

async function seekReedmarchBattle() {
  for (let pass = 0; pass < 16; pass++) {
    await pulse(pass % 2 ? 'a' : 'd', 980);
    if (battle((await settle()).frame)) return;
  }
  assert.fail('No Reedmarch encounter appeared on the lower road');
}

async function openMenu() {
  await click(647, 28);
  return wait(modal, 'Save and resume menu');
}

function buttonRows(frame) {
  const bands = [];
  for (let y = 124; y < 607; y++) {
    if (at(frame, 727, y, [29, 46, 56]) || at(frame, 727, y, [41, 66, 74])) {
      if (!bands.length || y > bands.at(-1).end + 1) bands.push({ start: y, end: y });
      else bands.at(-1).end = y;
    }
  }
  return bands.filter(({ start, end }) => end - start > 24).map(({ start, end }) => (start + end) / 2);
}

async function menuButton(index) {
  const shot = await wait((frame) => modal(frame) && buttonRows(frame).length >= 6, 'enabled save choices', 20_000);
  const rows = buttonRows(shot.frame);
  assert(index < rows.length, 'requested save choice is visible');
  await click(545, rows[index]);
}

async function slotPair(slot) {
  return page.evaluate((key) => new Promise((resolve, reject) => {
    window.theLastWorldSave.request('read', key, '{}', '{}', (json) => {
      const response = JSON.parse(json);
      if (response.status === 'ok') resolve(response.pair);
      else reject(new Error(json));
    });
  }), slot);
}

async function slots() {
  return { manual: await slotPair('manual'), auto: await slotPair('auto') };
}

async function generation(slot, number) {
  for (let attempt = 0; attempt < 40; attempt++) {
    const entry = JSON.parse((await slotPair(slot)).primary);
    if (entry?.generation === number) {
      await wait(saved, `${slot} save success`);
      return entry;
    }
    await page.waitForTimeout(80);
  }
  assert.fail(`${slot} did not persist generation ${number}`);
}

async function boot(reload = false) {
  const response = await (reload ? page.reload() : page.goto(url.href));
  assert(response?.ok(), 'exported HTML is served');
  await page.locator('canvas').waitFor({ state: 'visible' });
  await wait((frame) => region(frame, 'town'), '006 Ashford startup', 30_000);
  assert.equal(await page.evaluate(() => window.theLastWorldSave?.version), 1, 'real export loads the save bridge');
  await click(360, 376);
}

function withoutVitals(growth) {
  const copy = structuredClone(growth);
  for (const member of Object.values(copy.members)) {
    delete member.hp;
    delete member.ap;
  }
  return copy;
}

async function failNextCommit() {
  await page.evaluate(() => {
    const put = IDBObjectStore.prototype.put;
    IDBObjectStore.prototype.put = function (value, key) {
      if (this.name !== 'slots') return put.call(this, value, key);
      IDBObjectStore.prototype.put = put;
      const request = put.call(this, value, key);
      this.transaction.abort();
      return request;
    };
  });
}

async function verifyBattleFx() {
  // Import the real game save produced by the isolated Godot integration test.
  const expected = await slotPair('manual');
  const primary = await readFile(new URL('../../build/proto-007b-preboss.json', import.meta.url), 'utf8');
  const replacement = { ...expected, primary };
  const fixture = await page.evaluate(({ expected, replacement }) => new Promise((resolve) => {
    window.theLastWorldSave.request('commit', 'manual', JSON.stringify(expected),
      JSON.stringify(replacement), (json) => resolve(JSON.parse(json)));
  }), { expected, replacement });
  assert.equal(fixture.status, 'ok', 'seeded the same trained pairing for both runs');

  const artBand = box(35, 232, 1065, 350);
  const warm = (frame, area = artBand) => matchingPixels(frame, area,
    (pixels, index) => near(pixels, index, [255, 189, 76], 9)).count;
  const cool = (frame) => matchingPixels(frame, box(825, 247, 965, 359),
    (pixels, index) => pixels[index + 2] > 130 && pixels[index + 1] > pixels[index] + 33
      && pixels[index + 2] > pixels[index] + 39).count;
  const ember = (frame) => matchingPixels(frame, box(840, 252, 948, 350),
    (pixels, index) => pixels[index] > 160 && pixels[index] > pixels[index + 1] + 44
      && pixels[index + 1] > pixels[index + 2] + 28 && pixels[index + 2] < 110).count;
  const linkGauge = (frame) => spot(frame, 'amber', box(40, 455, 140, 456), 4).count;
  const feedback = box(837, 190, 950, 226);
  const rowan = (frame) => ready(frame)
    && spot(frame, 'mint', box(54, 350, 123, 356), 4).count > 20;
  let openingFrame;
  const stages = {
    charge: (frame) => warm(frame, box(99, 267, 135, 320)) > 18,
    arc: (frame) => warm(frame, box(345, 232, 780, 305)) > 60,
    damage: (frame) => spot(frame, 'red', feedback, 4).count > 37,
    break: (frame) => spot(frame, 'mint', feedback, 4).count > 80
      && matchingPixels(frame, box(841, 455, 947, 466), (pixels, index) =>
        Math.abs(pixels[index] - openingFrame.data[index]) > 55).count > 50,
  };
  const metrics = {};
  for (const enabled of [false, true]) {
    const mode = enabled ? 'on' : 'off';
    if (enabled) url.searchParams.set('battle_fx', '1');
    else url.searchParams.delete('battle_fx');
    if (enabled) await boot();
    await openMenu();
    await menuButton(1);
    await wait((frame) => region(frame, 'mine'), 'the same pre-boss save');
    await approach('seal');
    await page.keyboard.press('e');
    let command = await wait(ready, 'the Gate Warden command menu', 30_000);
    for (let turn = 0; !rowan(command.frame) && turn < 2; turn++) {
      await click(95, 566);
      await wait((frame) => !ready(frame), 'Guard submitted');
      command = await wait(ready, 'Rowan’s command menu', 20_000);
    }
    assert(rowan(command.frame), 'Rowan can cast the Link Art');
    openingFrame = command.frame;
    await click(95, 628);
    await wait((frame) => spot(frame, 'mint', box(436, 518, 751, 553), 4).count > 45, 'the Link Art option');
    await click(486, 535);
    await wait((frame) => at(frame, 730, 565, [24, 43, 53]), 'Gate Warden and fox targets');
    await page.evaluate(() => {
      window.fxFrameTimes = [];
      const record = (time) => {
        window.fxFrameTimes.push(time);
        window.fxFrameRequest = requestAnimationFrame(record);
      };
      window.fxFrameRequest = requestAnimationFrame(record);
    });
    const found = new Map();
    const frames = await context.newCDPSession(page);
    let warmImpact = 0;
    let coolBreak = 0;
    let resumed = false;
    let gaugeAfter;
    let started;
    frames.on('Page.screencastFrame', ({ data, sessionId }) => {
      void frames.send('Page.screencastFrameAck', { sessionId }).catch(() => {});
      if (started === undefined || resumed) return;
      const bytes = Buffer.from(data, 'base64');
      const frame = PNG.sync.read(bytes);
      if (frame.width !== 1120 || frame.height !== 704) return;
      for (const [stage, match] of Object.entries(stages)) {
        if (found.has(stage) || !match(frame)) continue;
        found.set(stage, { elapsed: performance.now() - started, bytes });
      }
      if (stages.damage(frame)) warmImpact = Math.max(warmImpact, ember(frame));
      if (stages.break(frame)) coolBreak = Math.max(coolBreak, cool(frame));
      resumed = found.has('break') && ready(frame);
      if (resumed) gaugeAfter = linkGauge(frame);
    });
    await frames.send('Page.startScreencast', { format: 'png', everyNthFrame: 1 });
    started = performance.now();
    await click(486, 535);
    await page.mouse.move(1108, 692);
    // Repeat the same confirmation and send Enter while the playback lock is held.
    await click(486, 535);
    await page.keyboard.press('Enter');
    while (!resumed && performance.now() - started < 45_000) {
      await page.waitForTimeout(75);
    }
    await frames.send('Page.stopScreencast');
    await frames.detach();
    for (const [stage, shot] of found) await saveShot(`${mode}-${stage}`, shot);
    const stamps = await page.evaluate(() => {
      cancelAnimationFrame(window.fxFrameRequest);
      return window.fxFrameTimes;
    });
    assert(resumed, `input resumes after the break (${mode}; saw ${[...found.keys()]})`);
    console.log(`Captured ${mode} playback: ${[...found.keys()].join(', ')}; impact pixels=${warmImpact}; break pixels=${coolBreak}`);
    assert(Math.abs(linkGauge(openingFrame) - gaugeAfter - 45) <= 1, 'one Link Art gauge payment');
    assert.equal(found.has('charge'), enabled);
    assert(found.has('damage'), 'damage feedback remains visible');
    assert.equal(found.has('arc'), enabled);
    assert.equal(warmImpact > 12, enabled, 'orange impact in the damage frame');
    assert.equal(coolBreak > 35, enabled, 'cyan shards in the break frame');
    const intervals = stamps.slice(1).map((stamp, index) => stamp - stamps[index]).sort((a, b) => a - b);
    metrics[mode] = { observedStagesMs: Object.fromEntries([...found].map(([stage, shot]) => [stage, shot.elapsed])), warmImpact, coolBreak,
      frameIntervals: intervals.length, medianMs: intervals[Math.floor(intervals.length / 2)],
      p95Ms: intervals[Math.floor(intervals.length * 0.95)] };
    if (!enabled) continue;
    await fight('guard', 'defeat');
    await click(370, 566);
    const retry = await wait(ready, 'fresh commands after Retry battle', 30_000);
    assert.equal(warm(retry.frame), 0);
    assert.equal(cool(retry.frame), 0);
    await saveShot('on-retry', retry);
    await fight('guard', 'defeat');
    await click(742, 566);
    await saveShot('on-return', await wait((frame) => region(frame, 'town'), 'exploration after safe return'));
  }
  await writeFile(new URL('measurements.json', output), JSON.stringify(metrics, null, 2) + '\n');
  console.log('PASS: both Web entry points, real Cinder Arc, separate Law Break, input recovery, retry and exploration');
  console.log(JSON.stringify(metrics));
}

async function verifyPersistence(preBoss, original) {  await boot(true);
  assert.deepEqual(await slots(), original, 'page reload sees both persisted slots');
  await openMenu();
  await menuButton(1);
  await wait((frame) => region(frame, 'mine'), 'manual load after reload');
  console.log('PASS: restored the pre-boss manual save after reloading the page');
  await approach('seal');
  await page.keyboard.press('e');
  const beforeBoss = await wait(ready, 'Gate Warden after manual load');
  await saveShot('04-boss-loaded', beforeBoss);
  await saveShot('05-defeat', await fight('guard', 'defeat'));
  await click(742, 566);
  const town = await wait((frame) => region(frame, 'town'), 'defeat safe return to Ashford');
  assert.deepEqual(await slots(), original, 'safe return does not touch either slot');
  await saveShot('06-safe-return', town);
  console.log('PASS: page reload → manual load → boss defeat → safe return leaves both slots identical');

  // Verify rollback against the real write transaction while the previous save is present.
  await openMenu();
  await failNextCommit();
  await menuButton(0);
  await wait((frame) => buttonRows(frame).length === 7, 'retry after IndexedDB commit abort');
  assert.deepEqual(await slots(), original, 'an aborted commit retains both previous slots');
  await saveShot('07-write-failure', await capture(page));
  await menuButton(1);
  const safe = await generation('manual', 2);
  assert.equal(safe.progress.map_id, 'ashford');
  assert.equal(safe.quest_stage, preBoss.quest_stage);
  assert.deepEqual(withoutVitals(safe.growth), withoutVitals(preBoss.growth));
  for (const id of Object.keys(safe.growth.members)) {
    for (const vitals of ['hp', 'ap']) {
      assert.equal(safe.growth.members[id][vitals], preBoss.growth.members[id][vitals]);
    }
  }
  assert.equal((await slotPair('manual')).backup, original.manual.primary);
  console.log('PASS: failed persistence keeps previous data, retry preserves EXP, loadout and full vitals');

  const persisted = await slots();
  await page.close();
  page = await context.newPage();
  watch(page);
  await boot();
  assert.deepEqual(await slots(), persisted, 'a new tab sees the same durable data');
  await openMenu();
  await menuButton(4);
  await saveShot('08-town-load-new-tab', await wait((frame) => region(frame, 'town') && saved(frame), 'town load from autosave'));
  assert.deepEqual(await slots(), persisted, 'town load does not write to either slot');
  console.log('PASS: same persistent Chromium profile and origin restore from a recreated tab');

  // Simulate a damaged primary through a test fixture in the isolated browser profile.
  const damaged = { ...persisted.manual, primary: '{broken' };
  const fixture = await page.evaluate(({ expected, replacement }) => new Promise((resolve) => {
    window.theLastWorldSave.request('commit', 'manual', JSON.stringify(expected),
      JSON.stringify(replacement), (json) => resolve(JSON.parse(json)));
  }), { expected: persisted.manual, replacement: damaged });
  assert.equal(fixture.status, 'ok', 'seeded a corrupt primary without changing the backup');
  await openMenu();
  await menuButton(1);
  const recovered = await wait((frame) => region(frame, 'mine')
    && matchingPixels(frame, box(24, 670, 680, 700), (pixels, index) =>
      pixels[index] > 160 && pixels[index + 2] < pixels[index] - 40).count > 80,
  'read-only backup recovery in Hollow Mine');
  assert.deepEqual(await slots(), { manual: damaged, auto: persisted.auto });
  await saveShot('09-backup-recovered', recovered);
  console.log('PASS: the damaged manual primary restores from its own backup without changing either slot');

}

async function storyRoute() {
  await boot();
  await approach('mara');
  await page.keyboard.press('e');
  await saveShot('01-mara-request', await wait(modal, 'Mara request text'));
  await page.keyboard.press('e');
  assert.equal((await generation('auto', 1)).quest_stage, 'investigating');
  console.log('PASS: exported story text and Mara acceptance autosave');

  await reedmarch();
  await approach('chest');
  await page.keyboard.press('e');
  await wait((frame) => spot(frame, 'chest').count === 0, 'opened chest');
  await pulse('s', 180);
  await seekReedmarchBattle();
  await winRandom('02-reedmarch-victory');
  console.log('PASS: opened chest and earned Reedmarch EXP');
  await lowerRoad();
  await page.keyboard.press('e');
  await wait((frame) => region(frame, 'mine'), 'first mine arrival');
  const firstMine = await generation('auto', 2);
  assert.equal(firstMine.progress.map_id, 'hollow_mine');
  assert.equal(firstMine.progress.unlocked.hollow_mine, true);
  assert.equal(firstMine.progress.opened.roadside_chest, true);
  assert(firstMine.growth.members.p_rowan.exp > 0);
  await approach('seal');
  await openMenu();
  await menuButton(0);
  const preBoss = await generation('manual', 1);
  assert.deepEqual(preBoss.growth, firstMine.growth);
  await menuButton(5);
  const original = await slots();
  await saveShot('03-boss-ready-saved', await wait((frame) => region(frame, 'mine'), 'saved mine exploration'));

  await verifyPersistence(preBoss, original);
}

try {
  watch(page);
  if (battleFx) {
    await boot();
    await verifyBattleFx();
  } else {
    await storyRoute();
  }
  assert.deepEqual(errors, [], 'no browser runtime or console errors');
} catch (error) {
  await page.screenshot({ path: new URL('failure.png', output).pathname, timeout: 10_000 }).catch(() => {});
  if (errors.length) console.error(errors);
  throw error;
} finally {
  await context.close();
  await rm(profile, { recursive: true, force: true });
}
