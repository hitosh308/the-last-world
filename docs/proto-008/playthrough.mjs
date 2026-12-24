import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
import { mkdir, mkdtemp, rm, writeFile } from 'node:fs/promises';
import { performance } from 'node:perf_hooks';
import { capture, matchingPixels, waitForFrame } from '../../scripts/browser/rendered.mjs';

const require = createRequire(new URL('../../scripts/browser/package.json', import.meta.url));
const { chromium } = require('playwright');
const catalog = require('../../data/equipment/catalog.json');
const output = new URL('../../build/proto-008/playthrough/', import.meta.url);
await mkdir(output, { recursive: true });
const profile = await mkdtemp(new URL('profile-', output).pathname);
const url = new URL(process.env.PROTO_WEB_URL ?? 'http://127.0.0.1:8765/');
url.search = '?prototype=006&exploration_art=1&battle_fx=1';
const context = await chromium.launchPersistentContext(profile, {
  executablePath: process.env.BROWSER_EXECUTABLE || undefined,
  headless: true,
  viewport: { width: 1120, height: 704 },
  deviceScaleFactor: 1,
  args: ['--use-gl=angle', '--use-angle=swiftshader', '--enable-unsafe-swiftshader'],
});
const page = context.pages()[0];
const errors = [];
page.on('pageerror', error => errors.push(error.message));
page.on('console', message => {
  if (message.type() === 'error') errors.push(message.text());
});

const box = (left, top, right, bottom) => ({ left, top, right, bottom });
const world = box(25, 89, 855, 663);
const exact = (rgb, tolerance = 3) => (pixels, i) =>
  rgb.every((v, c) => Math.abs(pixels[i + c] - v) <= tolerance);
const at = (frame, x, y, rgb) => exact(rgb)(frame.data, (y * frame.width + x) * 4);
const marker = (frame, rgb) => matchingPixels(frame, world, exact(rgb, 0));
const count = (frame, area, rgb, tolerance) => matchingPixels(frame, area, exact(rgb, tolerance)).count;
const mint = [167, 226, 206];
const hero = frame => marker(frame, [255, 229, 161]);
const modal = frame => count(frame, box(340, 130, 780, 570), [20, 31, 39]) > 4000;
const dialogue = frame => count(frame, box(52, 516, 818, 644), [23, 29, 35], 6) > 8000;
const region = (frame, matches) => hero(frame).count > 2 && !modal(frame)
  && matchingPixels(frame, box(886, 105, 1080, 124), matches).count > 8;
const town = frame => region(frame, (p, i) => p[i + 1] > 125 && p[i + 1] - p[i] > 27
  && p[i + 1] - p[i + 2] > 15);
const road = frame => region(frame, (p, i) => p[i] > 105 && p[i + 1] > 100
  && p[i] - p[i + 2] > 30 && Math.abs(p[i] - p[i + 1]) < 25);
const mine = frame => region(frame, (p, i) => p[i] > 105 && p[i + 2] - p[i] > 16
  && p[i + 2] - p[i + 1] > 16);
const battle = frame => at(frame, 404, 490, [16, 29, 40]);
const result = (frame, rgb) => at(frame, 247, 178, [17, 31, 40])
  && count(frame, box(268, 114, 415, 166), rgb, 5) > 100;
const victory = frame => result(frame, mint);
const defeat = frame => result(frame, [255, 166, 142]);
const ready = frame => battle(frame) && !victory(frame) && !defeat(frame)
  && [[24, 43, 53], [38, 66, 76]].some(rgb => at(frame, 416, 523, rgb));
const option = frame => count(frame, box(584, 522, 803, 553), mint, 22) > 35;
const growthView = frame => at(frame, 10, 100, [11, 23, 29])
  && matchingPixels(frame, box(22, 22, 230, 71),
    (p, i) => p[i] > 130 && p[i + 1] > 130 && p[i + 2] > 110).count > 100;
const saveStatus = frame => matchingPixels(frame, box(24, 670, 540, 699),
  (pixels, i) => pixels[i + 1] > 145 && pixels[i + 1] > pixels[i] + 35).count > 55;
const wait = (predicate, label, timeout = 45_000) => waitForFrame(page, predicate, timeout, label);
const click = (x, y) => page.mouse.click(x, y);
const press = key => page.keyboard.press(key);
const shot = (name, { bytes }) => writeFile(new URL(name + '.png', output), bytes);

const start = performance.now();
const timings = [];
function mark(event, detail = {}) {
  const entry = { elapsed_s: Number(((performance.now() - start) / 1000).toFixed(3)), event, ...detail };
  timings.push(entry);
  console.log(JSON.stringify(entry));
}

async function pulse(key, ms) {
  await page.keyboard.down(key);
  try {
    await page.waitForTimeout(ms);
  } finally {
    await page.keyboard.up(key);
  }
  await page.waitForTimeout(35);
}

// Save slot inspection is read-only. All writes in this run come from the game UI.
const readSlot = name => page.evaluate(name => new Promise((resolve, reject) => {
  window.theLastWorldSave.request('read', name, '{}', '{}', json => {
    const response = JSON.parse(json);
    if (response.status !== 'ok') reject(new Error(json));
    else resolve(response.pair?.primary ? JSON.parse(response.pair.primary) : null);
  });
}), name);

async function saved(name, predicate) {
  for (let i = 0; i < 80; i++) {
    const record = await readSlot(name);
    if (record && predicate(record)) return record;
    await page.waitForTimeout(75);
  }
  assert.fail('Save did not appear in ' + name);
}

async function saveMenu() {
  await click(652, 27);
  await wait(modal, 'save menu');
}

let generation = 0;
async function manualSave() {
  await saveMenu();
  await press('Enter');
  const record = await saved('manual', value => value.generation === generation + 1);
  generation = record.generation;
  await press('Escape');
  return record;
}

async function fight(kind) {
  for (let turn = 1; turn <= 50; turn++) {
    const current = await wait(frame => ready(frame) || victory(frame) || defeat(frame), 'battle input or result', 90_000);
    if (!ready(current.frame)) {
      mark(victory(current.frame) ? 'victory' : 'defeat', { kind, commands: turn - 1 });
      return current;
    }
    const { frame } = current;
    const rowan = count(frame, box(32, 528, 105, 549), mint, 10) > 20;
    const hp = count(frame, box(39, 592, 193, 594), mint, 3);
    const ap = count(frame, box(213, 617, 367, 619), [144, 198, 237], 5);
    const heal = kind === 'warden' && !rowan && hp < 131 && hp > 0 && ap > 33;
    const fox = kind === 'warden' && count(frame, box(916, 75, 1078, 79), [255, 166, 142]) > 10;
    await click(472, heal ? 548 : 523);
    const first = await wait(option, heal ? 'arts' : 'attack targets');
    if (heal) {
      await click(653, 534);
      await wait(candidate => option(candidate) && matchingPixels(candidate, box(586, 522, 794, 552),
        (pixels, i) => Math.abs(pixels[i] - first.frame.data[i]) > 50).count > 40, 'Mend target');
    }
    await click(653, fox && !heal ? 566 : 534);
    await page.mouse.move(1108, 692);
    await wait(candidate => !ready(candidate), 'submitted battle command');
  }
  assert.fail('Exceeded battle command budget for ' + kind);
}

let randomWins = 0;
async function winRandom() {
  const result = await fight('normal-battle');
  assert(victory(result.frame), 'won the normal encounter');
  randomWins++;
  if (randomWins === 1) await shot('04-normal-victory', result);
  await click(544, 566);
  await wait(frame => road(frame) || mine(frame), 'exploration after normal victory');
}

async function approach(rgb, label, southOffset = 0) {
  const offsets = [];
  for (let i = 0; i < 35; i++) {
    const { frame } = await capture(page);
    if (battle(frame)) {
      await winRandom();
      continue;
    }
    const player = hero(frame);
    const target = marker(frame, rgb);
    assert(player.count > 2 && target.count > 5, 'visible player and ' + label);
    const dx = target.x - player.x;
    const dy = target.y - player.y - 11;
    offsets.push([Math.round(dx), Math.round(dy)]);
    if (Math.hypot(dx, dy) < (southOffset ? 41 : 32)) return;
    const alignRoad = southOffset && Math.abs(dx) > 24;
    if (alignRoad && (dy > -27 || dy < -53)) {
      const correction = dy + southOffset;
      await pulse(correction > 0 ? 's' : 'w', Math.max(60, Math.min(155, Math.abs(correction) / 0.184)));
      continue;
    }
    const vertical = !alignRoad && Math.abs(dy) > Math.abs(dx);
    const distance = vertical ? dy : dx;
    const key = vertical ? (distance > 0 ? 's' : 'w') : (distance > 0 ? 'd' : 'a');
    await pulse(key, Math.max(50, Math.min(330, (Math.abs(distance) - 15) / 0.184)));
  }
  assert.fail('Could not approach ' + label + ': ' + JSON.stringify(offsets));
}

const mara = [96, 61, 91];
const waystone = [127, 224, 186];
const entrance = [137, 200, 255];
const seal = [255, 105, 87];

async function talk(name) {
  await approach(mara, 'Mara');
  await press('e');
  await shot(name, await wait(dialogue, 'Mara dialogue'));
  await press('e');
  await wait(frame => town(frame) && !dialogue(frame), 'Mara dialogue closes');
}

async function enterRoad() {
  await approach(waystone, 'town waystone');
  await press('e');
  await wait(modal, 'region selector');
  await press('Enter');
  await wait(road, 'Reedmarch');
}

async function train() {
  const before = randomWins;
  for (let step = 0; step < 20 && randomWins === before; step++) {
    await pulse(step % 6 < 3 ? 'd' : 'a', 520);
    if (battle((await capture(page)).frame)) await winRandom();
  }
  assert(randomWins > before, 'a normal encounter was reached by walking');
}

async function enterMine() {
  await approach(entrance, 'entrance', 36);
  await press('e');
  await shot('08-hollow-mine', await wait(mine, 'Hollow Mine'));
}

async function equip(record, itemId, name) {
  const { equipment_instances: inventory, members } = record.growth;
  const typeOf = id => catalog.definitions[inventory[id].definition_id].type;
  const type = typeOf(itemId);
  const slot = type === 'accessory' ? 'accessory_1' : type;
  const previous = members.p_rowan.equipment_slots[slot];
  if (previous === itemId) return record;
  const candidates = Object.keys(inventory)
    .filter(id => id !== previous && typeOf(id) === type)
    .sort((a, b) => {
      const first = inventory[a].definition_id;
      const second = inventory[b].definition_id;
      return first === second ? (a < b ? -1 : 1) : (first < second ? -1 : 1);
    });
  const index = candidates.indexOf(itemId) + (previous ? 1 : 0);
  assert(index >= 0 && index < 6, 'candidate is on the visible list');
  await press('g');
  await wait(growthView, 'growth screen');
  await click(1005, 144);
  await wait(frame => at(frame, 1020, 135, [48, 85, 79]), 'equipment tab');
  await click(...{ weapon: [480, 228], armor: [730, 229], accessory: [470, 270] }[type]);
  await click(390, 347 + index * 38);
  await page.mouse.move(1108, 692);
  await shot(name, await wait(frame => at(frame, 950, 608, [24, 43, 53]), 'equipment comparison with enabled apply button'));
  await click(830, 604);
  await wait(frame => !at(frame, 950, 608, [24, 43, 53]), 'equipment applied');
  await click(1030, 50);
  await wait(frame => road(frame) || mine(frame) || town(frame), 'exploration after changing equipment');
  const updated = await manualSave();
  assert.equal(updated.growth.members.p_rowan.equipment_slots[slot], itemId);
  mark('equipment applied', { slot, previous, itemId, definition: inventory[itemId].definition_id });
  return updated;
}

async function boot(reload = false) {
  const before = performance.now();
  const response = await (reload ? page.reload() : page.goto(url.href));
  assert(response?.ok(), 'exported HTML is served');
  await page.locator('#status').waitFor({ state: 'hidden', timeout: 50_000 });
  const readyMs = performance.now() - before;
  const initial = await wait(town, 'Ashford startup');
  const resources = await page.evaluate(() => ({
    navigation: performance.getEntriesByType('navigation').map(({ responseEnd, loadEventEnd, transferSize }) =>
      ({ responseEnd, loadEventEnd, transferSize })),
    game: performance.getEntriesByType('resource').filter(entry => /index\.(wasm|pck|js)$/.test(entry.name))
      .map(({ name, responseEnd, transferSize, encodedBodySize }) =>
        ({ name: new URL(name).pathname, responseEnd, transferSize, encodedBodySize })),
  }));
  mark(reload ? 'page reloaded' : 'initial Ashford rendered', {
    status_hidden_ms: Math.round(readyMs), visible_confirmed_ms: Math.round(performance.now() - before), resources,
  });
  return initial;
}

try {
  console.log('Persistent fresh Chromium profile · ' + url.search + ' · 1120×704 DPR 1');
  await shot('01-ashford', await boot());
  assert.equal(await readSlot('manual'), null);
  assert.equal(await readSlot('auto'), null);
  await talk('02-mara-request');
  const accepted = await saved('auto', value => value.quest_stage === 'investigating');
  mark('quest accepted', { generation: accepted.generation });

  await enterRoad();
  await shot('03-reedmarch', await wait(road, 'Reedmarch before training'));
  mark('Reedmarch reached');
  await train();
  let grown = await manualSave();
  const initialGrowth = accepted.growth;
  assert(grown.growth.members.p_rowan.exp > initialGrowth.members.p_rowan.exp);
  await press('g');
  await shot('05-growth', await wait(growthView, 'growth after the first normal victory'));
  await click(1030, 50);
  await wait(road, 'return from growth');
  mark('training confirmed', { wins: randomWins, rowanExp: grown.growth.members.p_rowan.exp,
    miraExp: grown.growth.members.p_mira.exp });

  const acquired = () => Object.keys(grown.growth.equipment_instances)
    .filter(id => !Object.hasOwn(initialGrowth.equipment_instances, id));
  const usableDrop = () => acquired().find(id => grown.growth.equipment_instances[id].definition_id !== 'wisp_staff');
  for (let round = 0; !usableDrop() && round < 4; round++) {
    await train();
    grown = await manualSave();
  }
  mark('normal drop inspection', { items: acquired().map(id => [id, grown.growth.equipment_instances[id].definition_id]) });
  if (usableDrop()) grown = await equip(grown, usableDrop(), '06-drop-comparison');
  grown = await equip(grown, 'starter_reed_blade', '07-weapon-comparison');

  await enterMine();
  await saved('auto', value => value.progress.map_id === 'hollow_mine');
  mark('Hollow Mine reached');
  await approach(seal, 'warden seal');
  await press('e');
  await shot('09-warden', await wait(ready, 'Warden commands'));
  mark('Warden encounter started');
  let won = await fight('warden');
  if (defeat(won.frame)) {
    await shot('10-defeat', won);
    await click(760, 568);
    await shot('10-safe-return', await wait(town, 'safe return'));
    const safe = await manualSave();
    assert(safe.growth.members.p_rowan.hp > 0 && safe.growth.members.p_mira.hp > 0);
    assert(safe.growth.members.p_rowan.exp >= grown.growth.members.p_rowan.exp);
    mark('safe return and recovery', { rowanHp: safe.growth.members.p_rowan.hp, miraHp: safe.growth.members.p_mira.hp });
    await enterRoad();
    await train();
    const trained = await manualSave();
    assert(trained.growth.members.p_rowan.exp > safe.growth.members.p_rowan.exp);
    await enterMine();
    await approach(seal, 'warden seal');
    await press('e');
    mark('Warden re-challenge after training', { rowanExp: trained.growth.members.p_rowan.exp });
    won = await fight('warden');
  }
  assert(victory(won.frame), 'Warden defeated');
  await shot('11-warden-victory', won);
  await click(544, 566);
  await shot('12-exploration-return', await wait(mine, 'exploration after Warden victory'));
  const defeated = await saved('auto', value => value.quest_stage === 'defeated');
  const bossDrop = Object.keys(defeated.growth.equipment_instances).find(id =>
    defeated.growth.equipment_instances[id].definition_id === 'warden_maul');
  assert(bossDrop, 'Warden reward earned');
  mark('Warden victory committed', { bossDrop, generation: defeated.generation });

  await click(800, 27);
  await wait(town, 'return to Ashford');
  await talk('13-mara-report');
  const complete = await saved('auto', value => value.quest_stage === 'complete');
  await shot('14-quest-complete', await wait(frame => town(frame) && saveStatus(frame), 'completion autosave'));
  mark('quest completed', { generation: complete.generation });
  const manual = await manualSave();
  assert.equal(manual.quest_stage, 'complete');
  mark('manual slot saved', { generation: manual.generation });

  await boot(true);
  for (const [slot, record, down] of [['manual', manual, 1], ['auto', complete, 3]]) {
    assert.deepEqual(await readSlot(slot), record, slot + ' survived page reload');
    await saveMenu();
    for (let i = 0; i < down; i++) await press('ArrowDown');
    await press('Enter');
    await shot('15-load-' + slot, await wait(frame => town(frame) && saveStatus(frame), slot + ' loaded'));
    await press('Escape');
    assert.deepEqual(await readSlot(slot), record, slot + ' remained unchanged after load');
    mark('loaded ' + slot, { generation: record.generation, quest: record.quest_stage });
  }
  assert.deepEqual(errors, []);
} catch (error) {
  await shot('failure', await capture(page)).catch(() => {});
  mark('failure', { message: error.message, browserErrors: errors });
  throw error;
} finally {
  await writeFile(new URL('timeline.json', output), JSON.stringify({ timings, errors }, null, 2) + '\n');
  await context.close();
  await rm(profile, { recursive: true, force: true });
}
