import assert from 'node:assert/strict';
import { mkdir } from 'node:fs/promises';
import { createRequire } from 'node:module';
import { join } from 'node:path';

const browserRequire = createRequire(new URL('../../../../scripts/browser/package.json', import.meta.url));
const { chromium } = browserRequire('playwright');
const { PNG } = browserRequire('pngjs');
const url = process.env.H2_FIXTURE_URL || 'http://127.0.0.1:8793/';
const evidence = process.env.H2_EVIDENCE_DIR || 'build/h2-evidence';
const browser = await chromium.launch({
  executablePath: process.env.BROWSER_EXECUTABLE || undefined,
  args: ['--enable-webgl', '--use-gl=angle', '--use-angle=swiftshader'],
});

async function probe(page, predicate) {
  if (!predicate) return page.evaluate(() => window.h2Probe);
  const result = await page.waitForFunction(predicate, undefined, { timeout: 10000 });
  return result.jsonValue();
}

async function capture(page, name) {
  const path = name ? join(evidence, name + '.png') : undefined;
  return PNG.sync.read(await page.screenshot({ path, scale: 'device' }));
}

function assertNearest(image, rect, scale) {
  const [left, top] = rect.map(Math.round);
  const colors = new Set();
  function pixel(x, y) {
    const offset = (y * image.width + x) * 4;
    return image.data.readUInt32BE(offset);
  }
  const matte = pixel(left - 1, top - 1);
  assert.equal(pixel(left, top - 1), matte);
  assert.equal(pixel(left - 1, top), matte);
  assert.notEqual(pixel(left, top), matte, 'upper-left raster pixel agrees with the projection');
  assert.notEqual(pixel(left + 480 * scale - 1, top + 270 * scale - 1), matte);
  assert.equal(pixel(left + 480 * scale, top + 270 * scale - 1), matte);
  assert.equal(pixel(left + 480 * scale - 1, top + 270 * scale), matte);
  for (let y = 90; y < 154; y += 1) {
    for (let x = 195; x < 420; x += 1) {
      const dx = left + x * scale;
      const dy = top + y * scale;
      const first = pixel(dx, dy);
      colors.add(first);
      for (let oy = 0; oy < scale; oy += 1) {
        for (let ox = 0; ox < scale; ox += 1) {
          assert.equal(pixel(dx + ox, dy + oy), first, 'each source pixel remains a solid device-pixel block');
        }
      }
    }
  }
  assert.ok(colors.size >= 8, 'sample contains multiple tile colors');
}

async function clickDevice(page, dpr, [x, y]) {
  const canvas = await page.locator('canvas').boundingBox();
  await page.mouse.click(canvas.x + x / dpr, canvas.y + y / dpr);
}

async function moveDevice(page, dpr, [x, y]) {
  const canvas = await page.locator('canvas').boundingBox();
  await page.mouse.move(canvas.x + x / dpr, canvas.y + y / dpr);
}

async function assertEdgeCells(page, dpr, { rect, camera }) {
  const [x, top, width, height] = rect;
  const middleX = x + width * 0.38;
  const middleY = top + height * 0.46;
  const scale = width / 480;
  const cellAt = (dx, dy) => [
    Math.floor((camera[0] + dx / scale) / 24), Math.floor((camera[1] + dy / scale) / 24),
  ];
  // Sample on both sides of each border with actual pointer events, including on DPR 2.
  for (const [point, expected] of [
    [[x + 2, middleY], cellAt(2, middleY - top)],
    [[x - 2, middleY], null],
    [[middleX, top + 2], cellAt(middleX - x, 2)],
    [[middleX, top - 2], null],
    [[x + width - 2, middleY], cellAt(width - 2, middleY - top)],
    [[x + width + 2, middleY], null],
    [[middleX, top + height - 2], cellAt(middleX - x, height - 2)],
    [[middleX, top + height + 2], null],
  ]) {
    await moveDevice(page, dpr, point);
    await page.waitForFunction(expected => JSON.stringify(window.h2Probe.pointer_cell) === JSON.stringify(expected),
      expected, { timeout: 3000 });
  }
}

function assertHudFits(state) {
  const [x, y, width, height] = state.rect;
  for (const [panelX, panelY, panelWidth, panelHeight] of [
    state.region_rect, state.objective_rect, state.leader_rect, state.menu_rect,
  ]) {
    assert.ok(panelX >= x && panelY >= y && panelX + panelWidth <= x + width && panelY + panelHeight <= y + height,
      'HUD corner plates stay inside the fitted field');
  }
  assert.ok(state.region_rect[2] / width <= 0.20);
  assert.ok(state.objective_rect[2] / width <= 0.27);
  assert.ok(state.leader_rect[2] / width <= 0.23);
}

async function overrideMetrics(page, session, width, height, dpr, rect) {
  await session.send('Emulation.setDeviceMetricsOverride', { width, height, deviceScaleFactor: dpr, mobile: false });
  await page.waitForFunction(({ width, height, dpr, rect }) => {
    const canvas = document.querySelector('canvas');
    return window.devicePixelRatio === dpr && canvas.width === width * dpr && canvas.height === height * dpr
      && window.h2Probe.rect.every((value, i) => Math.round(value) === rect[i]);
  }, { width, height, dpr, rect }, { timeout: 5000 });
}

async function assertCueCenter(page) {
  await probe(page, () => window.h2Probe.fx.length === 2 &&
    window.h2Probe.fx.every((value, i) => Math.abs(value - window.h2Probe.cells.guard[i]) < 0.5));
}

async function moveUntil(page, key, reached) {
  await page.keyboard.down(key);
  try {
    await probe(page, reached);
  } finally {
    await page.keyboard.up(key);
  }
}

await mkdir(evidence, { recursive: true });
try {
  const sizes = [
    [1920, 1080, 1, 3, [240, 135]],
    [1120, 704, 1, 2, [80, 82]],
    [1024, 768, 1, 2, [32, 113]],
    [1920, 1080, 2, 7, [240, 135]],
    [1024, 768, 2, 4, [64, 227]],
    [1120, 704, 2, 4, [160, 164]],
  ];
  for (const [width, height, dpr, scale, margins] of sizes) {
    const page = await browser.newPage({ viewport: { width, height }, deviceScaleFactor: dpr });
    const errors = [];
    page.on('pageerror', error => errors.push(error.message));
    page.on('console', message => {
      if (message.type() === 'error') errors.push(message.text());
    });
    await page.goto(url);
    await page.locator('#status').waitFor({ state: 'hidden', timeout: 60000 });
    await probe(page, () => window.h2Probe?.hud && window.h2Probe.target.includes('案内人'));
    const initial = await probe(page);
    assert.deepEqual(initial.rect.map(Math.round), [...margins, 480 * scale, 270 * scale]);
    assert.deepEqual(initial.issues, []);
    const overview = await capture(page, `field-${width}x${height}-dpr${dpr}`);
    assert.equal(overview.width, width * dpr);
    assert.equal(overview.height, height * dpr);
    assertHudFits(initial);
    assertNearest(overview, initial.rect, scale);
    await assertEdgeCells(page, dpr, initial);

    if (width === 1120 && dpr === 1) {
      const [x, y, w, h] = initial.menu_rect;
      await clickDevice(page, dpr, [x + w / 2, y + h / 2]);
      await probe(page, () => window.h2Probe.menu);
      await page.keyboard.down('ArrowRight');
      await capture(page, 'menu-modal');
      await page.keyboard.press('Escape');
      await probe(page, () => window.h2Probe.hud);
      await page.waitForTimeout(200);
      assert.deepEqual((await probe(page)).feet, initial.feet, 'holding direction across menu closure does not move');
      await page.keyboard.up('ArrowRight');
      await page.keyboard.press('F2');
      await probe(page, () => !window.h2Probe.objective);
      await page.keyboard.press('F2');
      await probe(page, () => window.h2Probe.objective_tail && window.h2Probe.objective_scroll[1] > 100);
      const long = await probe(page);
      assertHudFits(long);
      assert.ok(long.objective_rect[3] < 135, 'long objective scrolls inside a bounded panel');
      await capture(page, 'long-objective');
      const [goalX, goalY, goalWidth, goalHeight] = long.objective_rect;
      await moveDevice(page, dpr, [goalX + goalWidth / 2, goalY + goalHeight / 2]);
      await page.mouse.wheel(0, 2400);
      await page.mouse.wheel(0, 2400);
      await probe(page, () => {
        const [position, end] = window.h2Probe.objective_scroll;
        return end > 0 && position >= end - 1;
      });
      await capture(page, 'long-objective-end');
      await page.keyboard.press('F2');
      await probe(page, () => !window.h2Probe.objective_tail && window.h2Probe.objective_scroll[0] === 0);

      await moveUntil(page, 'ArrowDown', () => window.h2Probe.feet[1] > 9);
      await moveUntil(page, 'ArrowRight', () => window.h2Probe.camera[0] > 60);
      assert.equal((await probe(page)).target, '', 'distant targets have no action prompt');
      await page.keyboard.press('l');
      await probe(page, () => window.h2Probe.feet[0] === 6.5 && window.h2Probe.target.includes('案内人'));
    }

    await clickDevice(page, dpr, initial.cells.gate);
    assert.equal((await probe(page)).locked, false, 'clicking a different cell cannot interact with the guide');
    await clickDevice(page, dpr, initial.cells.guide);
    await probe(page, () => window.h2Probe.dialogue && !window.h2Probe.hud);
    if (width === 1120 && dpr === 2) {
      await capture(page, 'dialogue-dpr2');
      await page.keyboard.down('ArrowRight');
      await page.keyboard.press('Enter');
      await page.keyboard.press('Enter');
      await probe(page, () => window.h2Probe.cg && !window.h2Probe.hud);
      await page.keyboard.press('Enter');
      await probe(page, () => window.h2Probe.hud && !window.h2Probe.locked);
      const restored = await probe(page);
      assert.deepEqual(restored.feet, initial.feet);
      await page.keyboard.up('ArrowRight');
      await page.waitForTimeout(100);
      await moveUntil(page, 'ArrowRight', () => window.h2Probe.feet[0] > 8.2);
      await probe(page, () => window.h2Probe.target.includes('調べる'));
      await clickDevice(page, dpr, (await probe(page)).cells.gate);
      await probe(page, () => window.h2Probe.map === 'lookout' && window.h2Probe.hud);
      await moveUntil(page, 'ArrowRight', () => window.h2Probe.feet[0] > 7.6);
      await probe(page, () => window.h2Probe.target.includes('調べる'));
      // Same running page: resize, then change only DPR, before clicking the guard.
      const session = await page.context().newCDPSession(page);
      await overrideMetrics(page, session, 1024, 768, 2, [64, 227, 1920, 1080]);
      await assertEdgeCells(page, 2, await probe(page));
      await overrideMetrics(page, session, 1024, 768, 1, [32, 113, 960, 540]);
      await assertEdgeCells(page, 1, await probe(page));
      const [guardX, guardY] = (await probe(page)).cells.guard;
      const cellLeft = guardX - 24;
      await moveDevice(page, 1, [cellLeft - 2, guardY]);
      await probe(page, () => window.h2Probe.pointer_cell?.join(',') === '7,7');
      await clickDevice(page, 1, [cellLeft - 2, guardY]);
      // Two clicks this close can otherwise be classified as a double click by Godot.
      await page.waitForTimeout(500);
      assert.equal((await probe(page)).locked, false, 'an adjacent cell does not activate the guard after resizing');
      await moveDevice(page, 1, [cellLeft + 2, guardY]);
      await probe(page, () => window.h2Probe.pointer_cell?.join(',') === '8,7');
      await clickDevice(page, 1, [cellLeft + 2, guardY]);
      await probe(page, () => window.h2Probe.battle && !window.h2Probe.hud);
      await page.keyboard.press('Enter');
      await assertCueCenter(page);
      // Keep the same active cue while changing the backing scale and then the logical viewport.
      await overrideMetrics(page, session, 1024, 768, 2, [64, 227, 1920, 1080]);
      await assertCueCenter(page);
      await overrideMetrics(page, session, 1120, 704, 2, [160, 164, 1920, 1080]);
      await assertCueCenter(page);
      await capture(page, 'cue-after-resize-dpr2');
      await probe(page, () => window.h2Probe.hud && window.h2Probe.hp === 17 && window.h2Probe.ap === 3);
      await capture(page, 'battle-return-dpr2');
      assert.equal((await probe(page)).objective, false);
      await page.keyboard.press('l');
      await probe(page, () => window.h2Probe.hud && window.h2Probe.map === 'glade' && window.h2Probe.hp === 20);
      assert.deepEqual((await probe(page)).feet, initial.feet);
    }
    assert.deepEqual(errors, []);
    console.log(`H2 ${width}×${height} @ DPR ${dpr}: pixel blocks, HUD and pointer passed`);
    await page.close();
  }
} finally {
  await browser.close();
}
