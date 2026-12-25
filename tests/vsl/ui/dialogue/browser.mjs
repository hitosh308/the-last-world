import assert from 'node:assert/strict';
import { mkdir, writeFile } from 'node:fs/promises';
import { createRequire } from 'node:module';
import path from 'node:path';

const require = createRequire(new URL('../../../../scripts/browser/package.json', import.meta.url));
const { chromium } = require('playwright');
const { PNG } = require('pngjs');
const url = process.env.D2_URL ?? 'http://127.0.0.1:8765/';
const output = path.resolve(process.env.D2_EVIDENCE ?? 'build/dialogue-evidence');
await mkdir(output, { recursive: true });

const browser = await chromium.launch({
  executablePath: process.env.CHROMIUM_BIN,
  args: ['--enable-webgl', '--use-angle=swiftshader', '--enable-unsafe-swiftshader', '--mute-audio'],
});
const results = [];

async function run(width, height, dpr) {
  const label = `${width}x${height}-dpr${dpr}`;
  const page = await browser.newPage({ viewport: { width, height }, deviceScaleFactor: dpr });
  const errors = [];
  page.on('pageerror', (error) => errors.push(error.message));
  page.on('console', (message) => {
    if (message.type() === 'error') errors.push(message.text());
  });
  const state = () => page.evaluate(() => JSON.parse(window.d2State));
  const wait = (condition, expected) => page.waitForFunction(condition, expected, { timeout: 15000 });
  const press = (key = 'Enter') => page.keyboard.press(key);
  const capture = (name) => page.screenshot({ path: path.join(output, `${label}-${name}.png`) });
  async function click(key) {
    const [x, y] = (await state())[key];
    const canvas = await page.locator('#canvas').boundingBox();
    await page.mouse.click(canvas.x + x * canvas.width, canvas.y + y * canvas.height);
  }
  const readsBody = (pattern) => wait((wanted) => JSON.parse(window.d2State).body.includes(wanted), pattern);
  const reachesStep = (step) => wait((wanted) => JSON.parse(window.d2State).step === wanted, step);

  try {
    await page.goto(url);
    await page.waitForFunction(() => typeof window.d2State === 'string');
    await readsBody('出発');
    assert.equal(await page.evaluate(() => window.devicePixelRatio), dpr);
    assert.equal((await state()).portrait, 144);
    await capture('01-companion');

    await page.keyboard.down('Enter');
    await page.keyboard.down('Enter');
    assert.match((await state()).body, /出発/);
    await page.keyboard.up('Enter');
    await readsBody('よかった');
    assert.equal((await state()).portrait, 120);
    await capture('02-expression');
    await click('dialogue_advance_at');
    await readsBody('先へ');
    assert.equal((await state()).portrait, 144);
    await press();
    await readsBody('間に合った');
    await press();
    await readsBody('こちらです');
    assert.equal((await state()).portrait, 0);
    await capture('03-npc');
    await press();
    await readsBody('ありがとう');
    await press();
    await readsBody('一行は');
    assert.equal((await state()).speaker, '');
    assert.equal((await state()).portrait, 0);
    await capture('04-narration');

    await press();
    await reachesStep(1);
    await wait(() => JSON.parse(window.d2State).scroll_end > 0);
    await capture('05-long');
    await press();
    await wait(() => JSON.parse(window.d2State).scroll_y > 0);
    assert.equal((await state()).step, 1);
    while ((await state()).scroll_end - (await state()).scroll_y > 1) {
      const current = (await state()).scroll_y;
      await press();
      await wait((before) => JSON.parse(window.d2State).scroll_y > before, current);
    }
    await capture('06-long-end');
    await press();
    await reachesStep(2);
    assert.equal((await state()).cg_cancel, true);
    assert(Math.abs((await state()).picture_ratio - 16 / 9) < 0.001);
    const screenshot = PNG.sync.read(await capture('07-cg'));
    assert.equal(screenshot.width, width * dpr);
    assert.equal(screenshot.height, height * dpr);
    assertCgBounds(screenshot);

    await click('cg_cancel_at');
    await reachesStep(3);
    assert.equal((await state()).cg_cancel, false);
    await press('Escape');
    await page.evaluate(() => new Promise(requestAnimationFrame));
    assert.equal((await state()).step, 3);
    await click('cg_confirm_at');
    await reachesStep(5);
    assert.deepEqual((await state()).replies, ['done', 'done', 'cancelled', 'done', 'done']);
    assert.equal((await state()).quiet_cue_seen, true);
    assert.deepEqual(errors, []);
    results.push({ width, height, dpr, result: 'passed' });
    console.log(`PASS ${label}`);
  } catch (error) {
    console.error(label, errors, await state().catch(() => null));
    throw error;
  } finally {
    await page.close();
  }
}

function assertCgBounds(screenshot) {
  // The existing fixture is a full-frame gradient against a dark, solid scrim.
  // Sample its center axes, which exclude captions and buttons.
  const runs = [[screenshot.width, screenshot.height / 2], [screenshot.height, screenshot.width / 2]]
    .map(([limit, middle], axis) => {
      let run = 0;
      let longest = 0;
      for (let offset = 0; offset < limit; offset += 1) {
        const [x, y] = axis === 0 ? [offset, Math.floor(middle)] : [Math.floor(middle), offset];
        const [r, g] = screenshot.data.subarray((y * screenshot.width + x) * 4);
        run = r >= 30 && g >= 60 ? run + 1 : 0;
        longest = Math.max(longest, run);
      }
      assert(longest > 0, 'The CG gradient was rendered');
      return longest;
    });
  // Test unclipped shape with a tolerance for interpolation and screenshot pixels.
  assert(Math.abs(runs[0] / runs[1] - 16 / 9) < 0.04,
    `Visible CG bounds ${runs.join('×')} preserve 16:9`);
}

try {
  for (const [width, height] of [[1920, 1080], [1120, 704], [1024, 768]]) {
    for (const dpr of [1, 2]) await run(width, height, dpr);
  }
  await writeFile(path.join(output, 'chromium.json'), JSON.stringify({ browser: browser.version(), results }, null, 2));
} finally {
  await browser.close();
}
