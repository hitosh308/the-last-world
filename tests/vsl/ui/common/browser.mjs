import assert from 'node:assert/strict';
import { mkdir } from 'node:fs/promises';
import { createRequire } from 'node:module';
import { join } from 'node:path';

const requireBrowser = createRequire(new URL('../../../../scripts/browser/package.json', import.meta.url));
const { chromium } = requireBrowser('playwright');
const { PNG } = requireBrowser('pngjs');
const url = process.env.HORIZON_DEMO_URL || 'http://127.0.0.1:8766/';
const evidence = process.env.HORIZON_EVIDENCE_DIR || 'build/horizon-evidence';
const browser = await chromium.launch({
  executablePath: process.env.BROWSER_EXECUTABLE || undefined,
  args: ['--enable-webgl', '--use-gl=angle', '--use-angle=swiftshader'],
});
const ivory = [238, 227, 204];
const oceanBlue = [47, 99, 120];

function countColor(image, rect, color) {
  let matches = 0;
  for (let y = rect.y; y < rect.y + rect.height; y += 1) {
    for (let x = rect.x; x < rect.x + rect.width; x += 1) {
      const offset = (image.width * y + x) * 4;
      if (color.every((channel, index) => channel === image.data[offset + index])) {
        matches += 1;
      }
    }
  }
  return matches;
}

async function frame(page, name) {
  await page.evaluate(() => new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(resolve))));
  const options = name ? { path: join(evidence, name) } : {};
  return PNG.sync.read(await page.screenshot(options));
}

async function waitForColor(page, rect, color, minimum) {
  for (let attempt = 0; attempt < 30; attempt += 1) {
    if (countColor(await frame(page), rect, color) >= minimum) return;
  }
  assert.fail(`Expected [${color}] in ${JSON.stringify(rect)}`);
}

await mkdir(evidence, { recursive: true });
try {
  for (const [width, height, dpr] of [[1920, 1080, 1], [1120, 704, 1], [1024, 768, 1], [1120, 704, 2]]) {
    const page = await browser.newPage({ viewport: { width, height }, deviceScaleFactor: dpr });
    const errors = [];
    page.on('pageerror', error => errors.push(String(error)));
    page.on('console', message => {
      if (message.type() === 'error') errors.push(message.text());
    });
    await page.goto(url);
    await page.locator('#status').waitFor({ state: 'hidden', timeout: 60000 });
    const topLeft = { x: 0, y: 0, width: 12, height: 12 };
    await waitForColor(page, topLeft, ivory, 100);
    const overview = await frame(page, dpr === 1 ? `overview-${width}x${height}.png` : undefined);
    assert.equal(overview.width, width * dpr);
    assert.equal(overview.height, height * dpr);

    if (width === 1120 && dpr === 1) {
      await page.mouse.click(width - 88, 46);
      const foreground = {x: 325, y: 295, width: 470, height: 125};
      await waitForColor(page, foreground, oceanBlue, 40);
      const modal = await frame(page, 'modal-1120x704.png');
      assert.equal(countColor(modal, topLeft, ivory), 0, 'modal dims the entire background');
      await page.mouse.click(154, 228);
      assert.equal(countColor(await frame(page), topLeft, ivory), 0, 'click outside does not close modal');
      await page.keyboard.press('Escape');
      await waitForColor(page, topLeft, ivory, 100);
      await page.keyboard.press('Enter');
      assert.equal(countColor(await frame(page), topLeft, ivory), 0, 'keyboard focus returned to modal opener');
      await page.keyboard.press('Escape');
      await waitForColor(page, topLeft, ivory, 100);
      await page.mouse.move(830, 552);
      await page.mouse.wheel(0, 900);
      await page.waitForTimeout(250);
      await frame(page, 'components-1120x704.png');
    }

    if (width === 1024) {
      await page.mouse.click(160, 226);
      await page.waitForTimeout(200);
      await page.keyboard.press('Enter');
      const equipment = {x: 290, y: 206, width: 205, height: 40};
      await waitForColor(page, equipment, oceanBlue, 1000);
      await page.mouse.click(945, 48);
      await frame(page, 'personal-1024x768.png');
      await page.keyboard.press('Escape');
      const functionFocus = {x: 34, y: 200, width: 220, height: 55};
      await waitForColor(page, functionFocus, oceanBlue, 60);
    }

    assert.deepEqual(errors, []);
    console.log(`HORIZON browser: ${width}x${height} @ DPR ${dpr} passed`);
    await page.close();
  }
} finally {
  await browser.close();
}
