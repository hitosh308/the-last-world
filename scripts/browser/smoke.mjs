import assert from 'node:assert/strict';
import { mkdir, writeFile } from 'node:fs/promises';
import { chromium } from 'playwright';
import { PNG } from 'pngjs';

const url = new URL(process.env.PROTO_WEB_URL ?? 'http://127.0.0.1:8765/');
const output = new URL('../../build/browser-smoke/', import.meta.url);
const field = { left: 48, top: 208, right: 766, bottom: 620 };
const coordinates = { left: 807, top: 404, right: 1048, bottom: 439 };
const fieldName = { left: 808, top: 224, right: 1052, bottom: 261 };

function matchingPixels(frame, region, matches) {
  let count = 0;
  let xTotal = 0;
  let yTotal = 0;
  for (let y = region.top; y < region.bottom; y++) {
    for (let x = region.left; x < region.right; x++) {
      const index = (y * frame.width + x) * 4;
      if (matches(frame.data, index)) {
        count++;
        xTotal += x;
        yTotal += y;
      }
    }
  }
  return { count, x: xTotal / count, y: yTotal / count };
}

function marker(frame) {
  return matchingPixels(frame, field, (rgba, i) =>
    rgba[i] >= 240 && rgba[i + 1] >= 202 && rgba[i + 2] >= 127 && rgba[i + 2] <= 149);
}

function brightText(frame, region) {
  return matchingPixels(frame, region, (rgba, i) =>
    rgba[i] > 170 && rgba[i + 1] > 185 && rgba[i + 2] > 170).count;
}

async function capture(page) {
  const bytes = await page.screenshot({ timeout: 10_000 });
  return { bytes, frame: PNG.sync.read(bytes) };
}

async function waitForFrame(page, predicate, timeout) {
  const deadline = Date.now() + timeout;
  do {
    const captureResult = await capture(page);
    if (predicate(captureResult.frame)) return captureResult;
  } while (Date.now() < deadline);
  throw new Error('The expected state did not appear in the rendered canvas.');
}

await mkdir(output, { recursive: true });
const browser = await chromium.launch({
  executablePath: process.env.BROWSER_EXECUTABLE || undefined,
  args: ['--use-gl=angle', '--use-angle=swiftshader', '--enable-unsafe-swiftshader'],
});
console.log(`Chromium ${browser.version()}`);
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

try {
  const response = await page.goto(url.href);
  assert(response?.ok(), 'Web entry point is served');
  const canvas = page.locator('canvas');
  await canvas.waitFor({ state: 'visible' });
  const initial = await waitForFrame(page, (frame) => marker(frame).count > 80, 25_000);
  await writeFile(new URL('initial.png', output), initial.bytes);
  assert(packLoaded, 'Godot loads the exported data pack');
  const spawn = marker(initial.frame);
  assert(Math.abs(spawn.x - 407) < 2 && Math.abs(spawn.y - 414) < 2, 'Marker is drawn at JSON spawn');
  assert(brightText(initial.frame, fieldName) > 100, 'Field name is drawn');
  assert(brightText(initial.frame, coordinates) > 100, 'Initial coordinates are drawn');

  await canvas.click({ position: { x: 400, y: 410 } });
  const inputs = [
    ['ArrowRight', 1, 0], ['ArrowLeft', -1, 0],
    ['ArrowDown', 0, 1], ['ArrowUp', 0, -1],
    ['d', 1, 0], ['a', -1, 0], ['s', 0, 1], ['w', 0, -1],
  ];
  let current = initial;
  for (const [key, x, y] of inputs) {
    const before = marker(current.frame);
    await page.keyboard.down(key);
    try {
      current = await waitForFrame(page, (frame) => {
        const after = marker(frame);
        return (after.x - before.x) * x + (after.y - before.y) * y >= 18;
      }, 4_000);
    } finally {
      await page.keyboard.up(key);
    }
    const changed = matchingPixels(current.frame, coordinates, (rgba, i) =>
      Math.abs(rgba[i] - initial.frame.data[i]) > 30).count;
    if (key === 'ArrowRight') {
      assert(changed > 30, 'Coordinates update when the marker moves');
      await writeFile(new URL('arrow-right.png', output), current.bytes);
    }
    console.log(`PASS: ${key} moves the rendered marker`);
    // Let Godot consume the key release and use the settled position for the next key.
    await page.evaluate(() => new Promise((resolve) => requestAnimationFrame(() => requestAnimationFrame(resolve))));
    current = await capture(page);
  }

  assert.deepEqual(errors, [], 'The browser reports no JavaScript or console errors');
  console.log('PASS: data pack, rendered field name, spawn, coordinate update and all 8 keys');
} catch (error) {
  await page.screenshot({ path: new URL('failure.png', output).pathname, timeout: 10_000 }).catch(() => {});
  if (errors.length) console.error(errors);
  throw error;
} finally {
  await browser.close();
}
