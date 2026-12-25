import assert from 'node:assert/strict';
import { mkdir } from 'node:fs/promises';
import { createRequire } from 'node:module';
import { join } from 'node:path';

const requireBrowser = createRequire(new URL('../../../../scripts/browser/package.json', import.meta.url));
const { chromium } = requireBrowser('playwright');
const { PNG } = requireBrowser('pngjs');
const url = process.env.START_SAVE_URL || 'http://127.0.0.1:8766/';
const evidence = process.env.START_SAVE_EVIDENCE || 'build/ui-imp-02-evidence';
const browser = await chromium.launch({
  executablePath: process.env.BROWSER_EXECUTABLE || undefined,
  args: ['--enable-webgl', '--use-gl=angle', '--use-angle=swiftshader', '--enable-unsafe-swiftshader'],
});
const layouts = [[1920, 1080, 1], [1120, 704, 1], [1024, 768, 1], [1120, 704, 2]];

async function wait(page, options = {}) {
  await page.waitForFunction(({ key, text, disabled, focused, arrivals, auto, label, absent, party }) => {
    const probe = JSON.parse(window.startSaveProbe ?? 'null');
    if (!probe) return false;
    const button = probe.buttons[key];
    return (!key || button)
      && (!text || probe.status.includes(text))
      && (!auto || probe.auto.includes(auto))
      && (!label || button.text.includes(label))
      && (!absent || !probe.buttons[absent])
      && (!party || (probe.active === party[0] && probe.standby === party[1]))
      && (disabled === undefined || button.disabled === disabled)
      && (focused === undefined || button.focused === focused)
      && (arrivals === undefined || JSON.stringify(probe.arrivals) === JSON.stringify(arrivals));
  }, options, { timeout: 20000 });
}

async function click(page, key) {
  await wait(page, { key, disabled: false });
  const point = await page.evaluate(key => {
    const { buttons, size } = JSON.parse(window.startSaveProbe);
    const { x, y } = buttons[key];
    const rect = document.querySelector('canvas').getBoundingClientRect();
    return { x: rect.left + x * rect.width / size[0], y: rect.top + y * rect.height / size[1] };
  }, key);
  await page.mouse.click(point.x, point.y);
}

async function capture(page, screen, width, height, dpr) {
  await page.evaluate(() => new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(resolve))));
  const probe = await page.evaluate(() => JSON.parse(window.startSaveProbe));
  for (const [key, { x, y }] of Object.entries(probe.buttons)) {
    assert.ok(x >= 0 && y >= 0 && x <= probe.size[0] && y <= probe.size[1], `${screen}: ${key} is in view`);
  }
  const png = PNG.sync.read(await page.screenshot({ path: join(evidence, `${screen}-${width}x${height}-dpr${dpr}.png`) }));
  assert.deepEqual([png.width, png.height], [width * dpr, height * dpr]);
  const distinctColors = new Set();
  for (let i = 0; i < png.data.length; i += 256) {
    distinctColors.add(png.data.readUInt32BE(i));
  }
  assert.ok(distinctColors.size > 18, `${screen} has rendered content`);
}

await mkdir(evidence, { recursive: true });
try {
  for (const [width, height, dpr] of layouts) {
    const context = await browser.newContext({ viewport: { width, height }, deviceScaleFactor: dpr });
    const page = await context.newPage();
    const errors = [];
    page.on('pageerror', error => errors.push(String(error)));
    page.on('console', message => {
      if (message.type() === 'error') errors.push(message.text());
    });
    await page.goto(url);
    await wait(page, { key: 'resume', disabled: true, text: '再開できる保存データがありません' });
    await capture(page, 'title', width, height, dpr);
    await click(page, 'new');
    await wait(page, { key: 'menu', focused: true, arrivals: [false] });
    await click(page, 'menu');
    await wait(page, { key: 'save', focused: true });
    await capture(page, 'menu', width, height, dpr);
    await click(page, 'save');
    await wait(page, { key: 'action', disabled: false });
    await capture(page, 'save', width, height, dpr);
    await click(page, 'action');
    await wait(page, { key: 'action', disabled: false, focused: true, text: '保存完了' });
    await page.keyboard.press('Enter');
    await wait(page, { key: 'cancel', focused: true });
    if (width === 1120 && dpr === 1) await capture(page, 'overwrite', width, height, dpr);
    await page.keyboard.press('Escape');
    await wait(page, { key: 'action', focused: true });
    await page.keyboard.press('Escape');
    await wait(page, { key: 'save', focused: true });
    await click(page, 'load');
    await wait(page, { key: 'manual', focused: true });
    await capture(page, 'load', width, height, dpr);
    await click(page, 'action');
    await wait(page, { key: 'cancel', focused: true });
    await click(page, 'confirm');
    await wait(page, { key: 'menu', arrivals: [false, true] });
    await page.reload();
    await wait(page, { key: 'resume', disabled: false, arrivals: [] });
    await page.close();
    const reopened = await context.newPage();
    reopened.on('pageerror', error => errors.push(String(error)));
    reopened.on('console', message => {
      if (message.type() === 'error') errors.push(message.text());
    });
    await reopened.goto(url);
    await click(reopened, 'resume');
    await wait(reopened, { key: 'manual', focused: true });
    await click(reopened, 'action');
    await wait(reopened, { key: 'menu', arrivals: [true] });

    if (width === 1120 && dpr === 1) {
      // Keep the real reader; inject rejection at the production Web bridge boundary.
      await reopened.evaluate(() => {
        const bridge = window.theLastWorldVslSave;
        const rejected = new Set();
        window.theLastWorldVslSave = { version: bridge.version, request: (...args) => {
          if (args[0] !== 'commit' || rejected.has(args[1])) return bridge.request(...args);
          rejected.add(args[1]);
          queueMicrotask(() => args[4](JSON.stringify({ status: 'save_unavailable', reason: 'test_quota' })));
        } };
      });
      await click(reopened, 'menu');
      await click(reopened, 'save');
      await click(reopened, 'action');
      await click(reopened, 'confirm');
      await wait(reopened, { text: '失敗' });
      await capture(reopened, 'save-failure', width, height, dpr);
      await reopened.keyboard.press('Escape');
      await wait(reopened, { key: 'save', focused: true });
      await reopened.keyboard.press('Escape');
      await click(reopened, 'checkpoint');
      await wait(reopened, { key: 'checkpoint', disabled: true });
      await click(reopened, 'menu');
      await wait(reopened, { key: 'save', auto: '失敗' });
      await click(reopened, 'save');
      await wait(reopened, { key: 'retry_auto', disabled: false, auto: '失敗' });
      await capture(reopened, 'autosave-failure', width, height, dpr);
      await click(reopened, 'retry_auto');
      await wait(reopened, { key: 'auto', label: '正常', auto: '有効', absent: 'retry_auto' });
      await reopened.reload();
      await wait(reopened, { key: 'resume', disabled: false });
      await click(reopened, 'new');
      await click(reopened, 'menu');
      await wait(reopened, { key: 'save', auto: '保護中' });
      await click(reopened, 'save');
      await wait(reopened, { key: 'auto', label: '正常', auto: '保護中', absent: 'retry_auto' });
      await capture(reopened, 'autosave-protected', width, height, dpr);
    }
    await context.close();
    if (dpr === 1) {
      const full = await browser.newPage({ viewport: { width, height } });
      full.on('pageerror', error => errors.push(String(error)));
      full.on('console', message => {
        if (message.type() === 'error') errors.push(message.text());
      });
      const fullUrl = new URL(url);
      fullUrl.searchParams.set('full_roster', '1');
      await full.goto(fullUrl.href);
      await wait(full, { key: 'new', disabled: false, text: '再開できる保存データがありません' });
      await click(full, 'new');
      await click(full, 'menu');
      await wait(full, { key: 'save', party: [4, 1] });
      await capture(full, 'menu-full', width, height, dpr);
      await full.close();
    }
    assert.deepEqual(errors, []);
    console.log(`UI-IMP-02 Chromium: ${width}x${height} @ DPR ${dpr} passed`);
  }
} finally {
  await browser.close();
}
