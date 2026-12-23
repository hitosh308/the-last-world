import assert from 'node:assert/strict';
import { mkdir, readFile, writeFile } from 'node:fs/promises';
import { capture, launch, matchingPixels, waitForFrame } from './rendered.mjs';

const build = new URL('../../build/', import.meta.url);
const output = new URL('browser-smoke/proto-007f/', build);
const url = new URL(process.env.PROTO_WEB_URL ?? 'http://127.0.0.1:8765/');
url.search = '?prototype=006&design=1';
const fixture = await readFile(new URL('proto-007f-growth.json', build), 'utf8');
await mkdir(output, { recursive: true });

const exact = (r, g, b) => (pixels, i) =>
  Math.abs(pixels[i] - r) <= 2 && Math.abs(pixels[i + 1] - g) <= 2 && Math.abs(pixels[i + 2] - b) <= 2;
const ink = (pixels, i) => pixels[i] > 130 && pixels[i + 1] > 130 && pixels[i + 2] > 110;
const mint = (p, i) => p[i + 1] > 130 && p[i + 1] - p[i] > 28 && p[i + 1] - p[i + 2] > 10;
const amber = (p, i) => p[i] > 135 && p[i] - p[i + 1] > 18 && p[i + 1] - p[i + 2] > 22;
const success = (pixels, i) => pixels[i + 1] > 145 && pixels[i + 1] > pixels[i] + 35;
const town = exact(70, 84, 55);
const growthBg = exact(11, 23, 29);
const inventoryBg = exact(24, 43, 53);
const menuBg = exact(20, 31, 39);
const pressedBg = exact(48, 85, 79);

function project({ width, height }, x, y) {
  const scale = Math.min(width / 1120, height / 704);
  return [
    Math.round((width - 1120 * scale) / 2 + x * scale),
    Math.round((height - 704 * scale) / 2 + y * scale),
  ];
}
function count(frame, [x1, y1, x2, y2], match) {
  const [left, top] = project(frame, x1, y1);
  const [right, bottom] = project(frame, x2, y2);
  return matchingPixels(frame, { left, top, right, bottom }, match).count;
}
function at(frame, x, y, match) {
  const [px, py] = project(frame, x, y);
  return match(frame.data, (py * frame.width + px) * 4);
}
function sameRegion(first, second, [x1, y1, x2, y2]) {
  const [left, top] = project(first, x1, y1);
  const [right, bottom] = project(first, x2, y2);
  for (let y = top; y < bottom; y++) {
    const start = (y * first.width + left) * 4;
    const end = (y * first.width + right) * 4;
    if (!first.data.subarray(start, end).equals(second.data.subarray(start, end))) return false;
  }
  return true;
}

const browser = await launch();
try {
  for (const [width, height] of [[1120, 704], [1024, 768]]) {
    const page = await browser.newPage({ viewport: { width, height }, deviceScaleFactor: 1 });
    const errors = [];
    page.on('pageerror', error => errors.push(error.message));
    page.on('console', message => {
      if (message.type() === 'error') errors.push(message.text());
    });

    const shot = (name, sample) => writeFile(new URL(name + '-' + width + '.png', output), sample.bytes);
    const wait = (condition, description) => waitForFrame(page, condition, 15_000, description);
    const exploring = frame => at(frame, 130, 100, town);
    const growth = frame => at(frame, 10, 100, growthBg) && count(frame, [22, 22, 230, 71], ink) > 100;
    const saveMenu = frame => count(frame, [340, 130, 780, 570], menuBg) > 4500;
    const notice = frame => count(frame, [22, 643, 400, 672], amber) > 40;
    const modal = frame => count(frame, [360, 280, 750, 420], exact(64, 64, 64)) > 5000;
    const applyEnabled = frame => at(frame, 950, 608, inventoryBg);
    const linksList = [35, 425, 235, 578];
    const click = async (x, y) => {
      await page.mouse.click(...project(page.viewportSize(), x, y));
      await page.mouse.move(...project(page.viewportSize(), 1109, 696));
    };

    async function loadFixture() {
      assert((await page.goto(url.href))?.ok(), 'the Web export is served');
      await wait(exploring, 'Japanese Ashford');
      const status = await page.evaluate(primary => new Promise(resolve => {
        const bridge = window.theLastWorldSave;
        bridge.request('read', 'manual', '{}', '{}', response => {
          const { pair } = JSON.parse(response);
          bridge.request('commit', 'manual', JSON.stringify(pair),
            JSON.stringify({ ...pair, primary }), reply => resolve(JSON.parse(reply).status));
        });
      }), fixture);
      assert.equal(status, 'ok', 'installed a validated save in the isolated browser context');
      await click(652, 27);
      await wait(saveMenu, 'save menu');
      await page.keyboard.press('ArrowDown');
      await page.keyboard.press('Enter');
      await wait(frame => exploring(frame) && !saveMenu(frame)
        && count(frame, [24, 668, 500, 697], success) > 55, 'manual save loaded');
    }

    async function readManual() {
      return page.evaluate(() => new Promise(resolve => {
        window.theLastWorldSave.request('read', 'manual', 'null', 'null', response => {
          const { pair } = JSON.parse(response);
          resolve(JSON.parse(pair.primary));
        });
      }));
    }

    async function saveAndCheckChanges() {
      await click(652, 27);
      await wait(saveMenu, 'save menu after growth');
      await page.keyboard.press('Enter');
      const before = JSON.parse(fixture);
      let saved;
      for (let attempt = 0; attempt < 80; attempt++) {
        saved = await readManual();
        if (saved.generation === before.generation + 1) break;
        await page.waitForTimeout(50);
      }
      assert.equal(saved.generation, before.generation + 1, 'updated growth saved through the real menu');
      assert.equal(saved.growth.revision, before.growth.revision + 4, 'only the four confirmed edits changed the revision');
      assert.deepEqual(saved.growth.members.p_rowan.inherited_art_ids, ['pulse', 'mend']);
      assert.equal(saved.growth.members.p_rowan.equipment_slots.armor, null, 'unequip cleared the armor slot');
      assert.equal(saved.growth.members.p_rowan.equipment_slots.weapon, 'starter_reed_blade', 'incompatible incumbent was retained');
      assert.equal(saved.growth.links.p_rowan, 'lynx_mira');
      assert.equal(saved.growth.links.p_mira, 'lynx_rowan');
    }

    try {
      await loadFixture();
      await page.keyboard.press('g');
      const overview = await wait(growth, 'Japanese growth screen');
      assert.equal(overview.frame.width, width);
      assert.equal(overview.frame.height, height);
      await shot('overview', overview);

      await click(508, 146);
      const links = await wait(frame => at(frame, 500, 136, pressedBg), 'link tab');
      await shot('links', links);
      await click(446, 404);
      const confirm = await wait(modal, 'confirmation window');
      assert(count(confirm.frame, [373, 318, 659, 342], ink) > 75, 'link confirmation question is visible');
      await shot('link-confirmation', confirm);
      await click(490, 402);
      const cancelled = await wait(frame => growth(frame) && !modal(frame), 'Cancel closes confirmation');
      assert(sameRegion(links.frame, cancelled.frame, linksList), 'cancelling preserves the displayed pairings');

      await click(682, 144);
      const inheritance = await wait(frame => at(frame, 665, 135, pressedBg), 'inheritance tab');
      await click(1003, 269);
      const reordered = await wait(frame => notice(frame)
        && !sameRegion(inheritance.frame, frame, [287, 260, 350, 278]), 'first inherited art changes');
      await shot('inheritance', reordered);

      await click(846, 144);
      await shot('formation', await wait(frame => at(frame, 845, 135, pressedBg), 'formation tab'));
      await click(1005, 144);
      await wait(frame => at(frame, 1020, 135, pressedBg), 'equipment tab');
      await click(730, 229);
      const original = await wait(frame => at(frame, 1010, 224, pressedBg), 'armor slot selected');
      await click(390, 388);
      const comparison = await wait(frame => applyEnabled(frame)
        && count(frame, [539, 328, 712, 350], mint) > 50, 'armor comparison with stat increase');
      assert(count(comparison.frame, [820, 372, 950, 398], ink) > 50, 'replacement name is visible');
      await shot('comparison', comparison);
      await page.keyboard.press('Escape');
      await wait(frame => !applyEnabled(frame) && sameRegion(original.frame, frame, [700, 219, 882, 242]),
        'Escape cancels preview without changing incumbent');
      await click(390, 388);
      await wait(applyEnabled, 'replacement can be applied');
      await click(830, 604);
      const equipped = await wait(frame => !applyEnabled(frame)
        && !sameRegion(original.frame, frame, [700, 219, 882, 242]), 'armor slot displays the replacement');
      await shot('equipped', equipped);
      await click(387, 347);
      await shot('unequip-preview', await wait(frame => applyEnabled(frame)
        && count(frame, [539, 328, 711, 349], amber) > 50, 'unequip shows negative stat changes'));
      await click(830, 604);
      await shot('unequipped', await wait(frame => !applyEnabled(frame)
        && !sameRegion(equipped.frame, frame, [700, 219, 882, 242]), 'armor slot changes after removal'));

      await click(508, 146);
      await wait(frame => at(frame, 500, 136, pressedBg), 'return to link tab');
      await click(446, 404);
      await wait(modal, 'reopened link exchange confirmation');
      await click(631, 402);
      await shot('link-confirmed', await wait(frame => !modal(frame) && notice(frame)
        && !sameRegion(links.frame, frame, linksList), 'confirmed exchange changes the displayed pairings'));
      await click(1005, 144);
      await click(480, 228);
      await wait(frame => at(frame, 660, 226, pressedBg), 'weapon slot selected');
      await click(390, 389);
      const unavailable = await wait(frame => !applyEnabled(frame)
        && count(frame, [540, 292, 720, 322], amber) > 65, 'ineligible weapon explains why it cannot be equipped');
      await shot('unavailable', unavailable);
      await page.mouse.move(...project(page.viewportSize(), 936, 517));
      await page.mouse.wheel(0, 220);
      await wait(frame => !sameRegion(unavailable.frame, frame, [817, 546, 1040, 575])
        && count(frame, [817, 546, 1040, 575], ink) > 35, 'the bottom of the comparison is reachable by scrolling');

      await click(1030, 50);
      await wait(exploring, 'back in Japanese Ashford');
      await saveAndCheckChanges();
      await page.keyboard.press('Escape');
      await shot('exploration', await wait(frame => exploring(frame) && !saveMenu(frame), 'exploration after saving'));

      assert.deepEqual(errors, []);
      console.log(`PASS: ${width} × ${height}, link confirmation/cancellation, inheritance ordering, equipment comparison/exchange/removal/restriction and exploration return`);
    } catch (error) {
      await shot('failure', await capture(page));
      throw error;
    } finally {
      await page.context().close();
    }
  }
} finally {
  await browser.close();
}
