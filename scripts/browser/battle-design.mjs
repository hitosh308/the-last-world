import assert from 'node:assert/strict';
import { mkdir, readFile, writeFile } from 'node:fs/promises';
import { PNG } from 'pngjs';
import { capture, launch, matchingPixels, waitForFrame } from './rendered.mjs';
import { observeProtoBattle, prepareProtoEncounter } from './proto-verification.mjs';

const root = new URL('../../build/', import.meta.url);
const output = new URL('browser-smoke/proto-007d/', root);
const url = new URL(process.env.PROTO_WEB_URL ?? 'http://127.0.0.1:8765/');
url.search = '?prototype=006&design=1&battle_fx=1';
const verificationUrl = process.env.PROTO_VERIFICATION_URL ? new URL(url.search, process.env.PROTO_VERIFICATION_URL) : null;
await mkdir(output, { recursive: true });
const browser = await launch();
const page = await browser.newPage({ viewport: { width: 1120, height: 704 }, deviceScaleFactor: 1 });
const errors = [];
page.on('pageerror', error => errors.push(error.message));
page.on('console', message => {
  if (message.type() === 'error') errors.push(message.text());
});

const exact = (rgb, tolerance = 2) => (bytes, i) =>
  rgb.every((value, channel) => Math.abs(bytes[i + channel] - value) <= tolerance);
const ink = (bytes, i) => bytes[i] > 105 && bytes[i + 1] > 105 && bytes[i + 2] > 85;
const scale = frame => Math.min(frame.width / 1120, frame.height / 704);
function project(frame, x, y) {
  const k = scale(frame);
  return [
    Math.round((frame.width - 1120 * k) / 2 + x * k),
    Math.round((frame.height - 704 * k) / 2 + y * k),
  ];
}
function count(frame, [x1, y1, x2, y2], match) {
  const [left, top] = project(frame, x1, y1);
  const [right, bottom] = project(frame, x2, y2);
  return matchingPixels(frame, { left, top, right, bottom }, match).count;
}
function at(frame, x, y, rgb) {
  const [px, py] = project(frame, x, y);
  return exact(rgb)(frame.data, (py * frame.width + px) * 4);
}

const shot = (name, sample) => writeFile(new URL(name + '.png', output), sample.bytes);
const wait = (predicate, description, timeout = 20_000) => waitForFrame(page, predicate, timeout, description);
const active = frame => at(frame, 404, 490, [16, 29, 40]);
const ready = frame => active(frame) && [[24, 43, 53], [38, 66, 76]].some(rgb => at(frame, 416, 523, rgb));
const menu = frame => count(frame, [340, 130, 780, 570], exact([20, 31, 39])) > 4000;
const exploration = frame => !active(frame) && !menu(frame)
  && count(frame, [24, 88, 856, 664], exact([255, 241, 172])) > 20;
const town = frame => at(frame, 130, 100, [70, 84, 55]) && !menu(frame);
const result = (frame, rgb) => at(frame, 247, 178, [17, 31, 40])
  && count(frame, [268, 114, 415, 166], exact(rgb, 5)) > 120;
const victory = frame => result(frame, [167, 226, 206]);
const defeat = frame => result(frame, [255, 166, 142]);
const option = frame => count(frame, [584, 522, 803, 553], exact([167, 226, 206], 22)) > 35;

async function click(x, y) {
  const [px, py] = project(page.viewportSize(), x, y);
  await page.mouse.click(px, py);
}

async function load(name, entry = url) {
  await page.setViewportSize({ width: 1120, height: 704 });
  const response = await page.goto(entry.href);
  assert(response?.ok(), 'the Web export is served');
  await wait(town, 'Japanese Ashford');
  const save = await readFile(new URL(name + '.json', root), 'utf8');
  const status = await page.evaluate(primary => new Promise(resolve => {
    const bridge = window.theLastWorldSave;
    bridge.request('read', 'manual', '{}', '{}', json => {
      const { pair } = JSON.parse(json);
      bridge.request('commit', 'manual', JSON.stringify(pair),
        JSON.stringify({ ...pair, primary }), reply => resolve(JSON.parse(reply).status));
    });
  }), save);
  assert.equal(status, 'ok', 'loaded a fixture into the isolated browser context');
  await click(652, 27);
  await wait(menu, 'save menu');
  await page.keyboard.press('ArrowDown');
  await page.keyboard.press('Enter');
  await wait(exploration, 'loaded exploration');
  assert(!town((await capture(page)).frame), 'the save loaded outside Ashford');
}

async function walk(key, duration = 800) {
  await page.keyboard.down(key);
  await page.waitForTimeout(duration);
  await page.keyboard.up(key);
}

async function checkLayout(name) {
  for (const [width, height] of [[1120, 704], [1024, 768]]) {
    await page.setViewportSize({ width, height });
    const sample = await wait(ready, 'available commands at ' + width);
    for (const area of [[31, 49, 270, 88], [32, 94, 280, 124], [729, 45, 885, 101],
      [44, 526, 251, 644], [411, 514, 560, 669], [832, 488, 988, 526]]) {
      assert(count(sample.frame, area, ink) > 38, 'text is visible in the HUD at ' + width + ' ' + area);
    }
    await shot(name + '-' + width, sample);
    await click(472, 523);
    const selected = await wait(option, 'visible target selector at ' + width);
    assert(count(selected.frame, [590, 527, 797, 549], ink) > 60, 'target text is visible');
    await shot(name + '-targets-' + width, selected);
    await page.keyboard.press('Escape');
    await wait(frame => ready(frame) && !option(frame), 'Esc returns focus to commands');
  }
  await page.setViewportSize({ width: 1120, height: 704 });
  await wait(ready, 'commands after resizing back');
}

async function fight(command, expected) {
  for (let turn = 0; turn < 36; turn++) {
    const sample = await wait(frame => ready(frame) || expected(frame), 'command or result', 30_000);
    if (expected(sample.frame)) return sample;
    await click(472, command === 'guard' ? 568 : 523);
    if (command === 'attack') {
      await wait(option, 'valid attack target');
      if (turn === 0) await click(832, 384);
      else await click(653, 534);
    }
    await page.mouse.move(1108, 693);
    await wait(frame => !ready(frame), 'playback locked its commands');
  }
  assert.fail('battle exceeded the turn budget');
}

async function castArc() {
  const orange = frame => count(frame, [350, 272, 721, 355], exact([255, 189, 76], 7)) > 45;
  const cyan = frame => count(frame, [663, 293, 790, 400], (p, i) =>
    p[i] > 130 && p[i + 1] > 195 && p[i + 2] > 225 && p[i + 2] - p[i] > 40) > 100;
  await click(472, 659);
  await wait(option, 'selectable 炎の弧');
  await click(653, 534);
  await wait(frame => option(frame) && at(frame, 789, 568, [24, 43, 53]), 'both real Warden targets');
  const cdp = await page.context().newCDPSession(page);
  const frames = new Map();
  let locked = false;
  cdp.on('Page.screencastFrame', ({ data, sessionId }) => {
    void cdp.send('Page.screencastFrameAck', { sessionId }).catch(() => {});
    const bytes = Buffer.from(data, 'base64');
    const frame = PNG.sync.read(bytes);
    if (frame.width !== 1120 || frame.height !== 704 || !active(frame) || ready(frame)) return;
    locked = true;
    if (orange(frame) && !frames.has('cinder-arc')) frames.set('cinder-arc', bytes);
    if (cyan(frame) && !frames.has('law-break')) frames.set('law-break', bytes);
  });
  await cdp.send('Page.startScreencast', { format: 'png', everyNthFrame: 1 });
  try {
    await click(653, 534);
    await click(653, 534);
    await page.keyboard.press('Enter');
    await wait(frame => frames.size === 2 && ready(frame), 'both FX colors and restored command input', 30_000);
  } finally {
    await cdp.send('Page.stopScreencast');
    await cdp.detach();
    for (const [name, bytes] of frames) await shot(name, { bytes });
  }
  assert(locked, 'initial confirmation locked the commands during FX');
}

async function waitForArcActor() {
  for (let turn = 0; turn < 4; turn++) {
    const battle = await observeProtoBattle(page);
    assert.equal(battle.formation, 'mine_warden');
    console.log(`007D Warden seed ${battle.seed}, actor ${battle.actor}, attempt ${battle.attempt}`);
    if (battle.actor === 'p_rowan') return;
    await click(472, 568);
    await page.mouse.move(1108, 693);
    await wait(frame => !ready(frame), 'guard starts playback before the arc');
    await wait(ready, 'next allied command before the arc');
  }
  assert.fail('Rowan never receives a command for the Cinder Arc');
}

try {
  await load('proto-007d-road');
  for (let step = 0; step < 20 && !active((await capture(page)).frame); step++) {
    await walk(step % 6 < 3 ? 'd' : 'a');
  }
  await checkLayout('normal');
  await shot('victory', await fight('attack', victory));
  await click(544, 566);
  await wait(exploration, 'victory returns to exploration');
  console.log('PASS: normal battle and targets at both sizes, victory and exploration return');

  await load('proto-007b-preboss', verificationUrl ?? url);
  if (verificationUrl) await prepareProtoEncounter(page, -1, 64);
  // The 006 save resumes at the landing. Walk east on the mine's straight main gallery.
  const gallery = { left: 24, top: 88, right: 856, bottom: 664 };
  for (let step = 0; step < 7; step++) {
    const { frame } = await capture(page);
    const hero = matchingPixels(frame, gallery, exact([255, 241, 172], 0));
    const seal = matchingPixels(frame, gallery, exact([255, 105, 87], 0));
    assert(hero.count > 15 && seal.count > 10, 'mine landing shows the player and seal');
    const dx = seal.x - hero.x;
    if (Math.abs(dx) < 32) break;
    await walk(dx > 0 ? 'd' : 'a', Math.min(400, Math.max(65, (Math.abs(dx) - 23) * 4)));
  }
  await page.keyboard.press('e');
  await checkLayout('warden');
  if (verificationUrl) await waitForArcActor();
  await castArc();
  await shot('defeat', await fight('guard', defeat));
  await click(343, 568);
  await shot('retry', await wait(ready, 'commands after retry'));
  await fight('guard', defeat);
  await click(760, 568);
  await wait(town, 'safe return to Japanese Ashford');
  assert.deepEqual(errors, []);
  console.log('PASS: Warden and targets at both sizes, orange arc, cyan break, input recovery, defeat, retry and town return');
} catch (error) {
  await shot('failure', await capture(page));
  throw error;
} finally {
  await browser.close();
}
