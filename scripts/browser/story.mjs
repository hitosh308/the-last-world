import assert from 'node:assert/strict';
import { mkdir, mkdtemp, rm, writeFile } from 'node:fs/promises';
import { chromium } from 'playwright';
import { isBattle } from './battle.mjs';
import { capture, matchingPixels, waitForFrame } from './rendered.mjs';

const url = new URL(process.env.PROTO_WEB_URL ?? 'http://127.0.0.1:8765/');
url.searchParams.set('prototype', '006');
const output = new URL('../../build/browser-smoke/proto-006/', import.meta.url);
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
  light: [233, 238, 231], blue: [144, 198, 237], amber: [240, 196, 138],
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
const growth = (frame) => spot(frame, 'light', box(22, 31, 362, 66), 4).count > 380
  && spot(frame, 'mint', box(23, 74, 246, 100), 4).count > 80;

function outcome(frame) {
  if (!at(frame, 247, 178, [17, 31, 40])) return undefined;
  return Object.entries({ victory: 'mint', escaped: 'amber', defeat: 'red' }).find(([, color]) =>
    spot(frame, color, box(267, 108, 488, 173), 4).count > 190)?.[0];
}
const battle = (frame) => Boolean(outcome(frame)) || isBattle(frame);
const ready = (frame) => battle(frame) && !outcome(frame)
  && [[24, 43, 53], [38, 66, 76]].some((color) => at(frame, 45, 526, color));
const gauge = (frame, x, color, y = 420) => spot(frame, color, box(x, y, x + 100, y + 1), 4).count;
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
  let tonics = 0;
  let revived = false;
  for (let turn = 0; turn < 30 && !outcome(shot.frame); turn++) {
    const frame = shot.frame;
    if (strategy === 'guard') {
      await click(95, 566);
    } else {
      const fox = strategy === 'warden' && gauge(frame, 970, 'red') > 0;
      const rowan = spot(frame, 'mint', box(54, 361, 123, 362), 4).count > 20;
      const rowanHp = gauge(frame, 40, 'mint');
      const miraHp = gauge(frame, 166, 'mint');
      const mend = strategy === 'warden' && !rowan && rowanHp > 0 && rowanHp < 55
        && gauge(frame, 166, 'blue', 436) > 21;
      const heal = strategy === 'warden' && !fox && Math.min(rowanHp || 100, miraHp || 100) < 36;
      if (mend) {
        await chooseBattle(285, 535, [0, 0]);
      } else if (strategy === 'warden' && !revived && (!rowanHp || !miraHp)) {
        await chooseBattle(285, 566, [0, 0]);
        revived = true;
      } else if (heal && tonics < 3) {
        await chooseBattle(285, 566, [1, rowanHp > 0 && rowanHp >= 36 && miraHp > 0 ? 1 : 0]);
        tonics++;
      } else {
        await chooseBattle(95, 535, [fox ? 1 : 0]);
      }
    }
    await page.mouse.move(1108, 692);
    await wait((frame) => !ready(frame) || outcome(frame), 'submitted battle command');
    shot = await wait((frame) => ready(frame) || outcome(frame), 'next battle command or result', 45_000);
  }
  assert.equal(outcome(shot.frame), expected, `${strategy} → ${expected}`);
  return shot;
}

async function chooseBattle(x, y, rows) {
  await click(x, y);
  let previous;
  for (const row of rows) {
    const options = await wait((frame) => {
      if (spot(frame, 'mint', box(436, 518, 751, 614), 4).count <= 45) return false;
      return !previous || matchingPixels(frame, box(437, 492, 730, 516),
        (pixels, index) => Math.abs(pixels[index] - previous.frame.data[index]) > 30).count > 35;
    }, 'battle options');
    await click(486, 535 + 32 * row);
    previous = options;
  }
}

async function winRandom(name) {
  const won = await fight('attack', 'victory');
  if (name) await saveShot(name, won);
  await click(408, 566);
  await wait((frame) => region(frame, 'field') || region(frame, 'mine'), 'return from a random encounter');
}

async function approach(name) {
  for (let step = 0; step < 25; step++) {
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
    if (Math.hypot(dx, dy) < 39) return;
    const horizontal = Math.abs(dx) >= Math.abs(dy);
    const value = horizontal ? dx : dy;
    const key = horizontal ? (value > 0 ? 'd' : 'a') : (value > 0 ? 's' : 'w');
    await pulse(key, Math.max(45, Math.min(765, (Math.abs(value) - 25) * 5)));
  }
  assert.fail(`Could not approach ${name}`);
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

try {
  watch(page);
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

  await boot(true);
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

  await reedmarch();
  assert.equal(spot((await capture(page)).frame, 'chest').count, 0, 'the chest is still open');
  await pulse('s', 180);
  await seekReedmarchBattle();
  await winRandom('09-training');
  await page.keyboard.press('g');
  const overview = await wait(growth, 'growth screen after training');
  await click(1004, 147);
  await wait((frame) => growth(frame) && matchingPixels(frame, box(290, 184, 1080, 304),
    (pixels, index) => Math.abs(pixels[index] - overview.frame.data[index]) > 30).count > 4500,
  'equipment screen');
  await click(475, 230);
  await click(418, 355);
  await wait((frame) => spot(frame, 'mint', box(541, 321, 872, 360), 4).count > 60,
    'blade comparison');
  await click(778, 603);
  await page.mouse.move(1108, 692);
  await saveShot('10-equipped-blade', await wait((frame) => growth(frame)
    && spot(frame, 'amber', box(23, 642, 280, 672), 4).count > 50, 'equipment applied'));
  await click(1020, 51);
  await wait((frame) => region(frame, 'field'), 'Reedmarch after equipment change');
  await lowerRoad();
  await page.keyboard.press('e');
  await wait((frame) => region(frame, 'mine'), 'return to Hollow Mine');
  await approach('seal');
  await page.keyboard.press('e');
  await saveShot('11-warden-victory', await fight('warden', 'victory'));
  await click(408, 566);
  const defeated = await generation('auto', 3);
  assert.equal(defeated.quest_stage, 'defeated');
  assert(defeated.growth.members.p_rowan.exp > safe.growth.members.p_rowan.exp);
  const blade = defeated.growth.members.p_rowan.equipment_slots.weapon;
  assert.equal(defeated.growth.equipment_instances[blade]?.definition_id, 'reed_blade');
  assert.equal(Object.values(defeated.growth.equipment_instances).filter(({ definition_id }) => definition_id === 'warden_maul').length, 1);
  assert.equal(spot((await capture(page)).frame, 'seal').count, 0, 'boss trigger disappears on victory return');

  await click(790, 28);
  await wait((frame) => region(frame, 'town'), 'exploration safe return for report');
  await approach('mara');
  await page.keyboard.press('e');
  await wait(modal, 'report dialogue');
  await page.keyboard.press('e');
  const complete = await generation('auto', 4);
  assert.equal(complete.quest_stage, 'complete');
  assert.deepEqual(complete.growth, defeated.growth);
  await saveShot('12-complete', await capture(page));
  const final = await slots();
  await boot(true);
  await openMenu();
  await menuButton(3);
  await wait((frame) => region(frame, 'town') && saved(frame), 'completed autosave reload');
  await approach('mara');
  await page.keyboard.press('e');
  await wait(modal, 'completed Mara dialogue');
  await page.keyboard.press('e');
  await wait((frame) => region(frame, 'town'), 'completed dialogue closed');
  assert.deepEqual(await slots(), final, 'reload and repeated dialogue do not apply another reward or save');
  console.log('PASS: Reedmarch training and loadout change → Gate Warden win → Mara report → completed reload');

  assert.deepEqual(errors, [], 'no browser runtime or console errors');
} catch (error) {
  await page.screenshot({ path: new URL('failure.png', output).pathname, timeout: 10_000 }).catch(() => {});
  if (errors.length) console.error(errors);
  throw error;
} finally {
  await context.close();
  await rm(profile, { recursive: true, force: true });
}
