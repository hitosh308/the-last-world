import assert from 'node:assert/strict';
import { createServer } from 'node:http';
import { readFile, mkdir } from 'node:fs/promises';
import { createRequire } from 'node:module';
import { join } from 'node:path';

const require = createRequire(new URL('../../../scripts/browser/package.json', import.meta.url));
const { chromium } = require('playwright');
const output = process.env.ASTERA_EVIDENCE || 'build/astera-fixture/evidence';
const content = { html: 'text/html', js: 'application/javascript', wasm: 'application/wasm',
  pck: 'application/octet-stream', png: 'image/png' };
const server = createServer(async (request, response) => {
  const path = new URL(request.url, 'http://localhost').pathname;
  const file = path === '/' ? 'index.html' : path.slice(1);
  if (!/^(index\.[a-z.-]+|indexed_db(_vsl)?\.js)$/.test(file)) {
    response.writeHead(404).end();
    return;
  }
  try {
    const bytes = await readFile(join('build/astera-fixture/site', file));
    response.writeHead(200, { 'Content-Type': content[file.split('.').at(-1)] }).end(bytes);
  } catch {
    response.writeHead(404).end();
  }
});
await mkdir(output, { recursive: true });
await new Promise(resolve => server.listen(0, '127.0.0.1', resolve));
let browser;
try {
  browser = await chromium.launch({
    executablePath: process.env.BROWSER_EXECUTABLE || '/usr/bin/chromium',
    args: ['--enable-webgl', '--use-gl=angle', '--use-angle=swiftshader', '--disable-background-timer-throttling'],
  });
  for (const [width, height] of [[1920, 1080], [1120, 704], [1024, 768]]) {
    const page = await browser.newPage({ viewport: { width, height } });
    const errors = [];
    page.on('pageerror', error => errors.push(error.message));
    page.on('console', message => {
      if (/^(SCRIPT )?ERROR:/.test(message.text())) errors.push(message.text());
    });
    const state = () => page.evaluate(() => window.astera);
    async function wait(screen, qualifier = {}) {
      await page.waitForFunction(({ screen, qualifier }) => {
        const view = window.astera;
        return view?.screen === screen && Object.entries(qualifier).every(([key, value]) =>
          key === 'button' ? !!view.buttons[value] : view[key] === value);
      }, { screen, qualifier }, { timeout: 30000 });
      return state();
    }
    const capture = name => page.screenshot({ path: join(output, `${name}-${width}x${height}.png`) });
    async function button(label) {
      const point = (await state()).buttons[label];
      assert.ok(point, `visible enabled button: ${label}`);
      assert.ok(point[0] > 0 && point[0] < width && point[1] > 0 && point[1] < height);
      await page.mouse.click(...point);
    }
    async function target(id, arrow, expected) {
      await wait('harbor', { ready: true });
      if ((await state()).nearby !== id) {
        try {
          await page.keyboard.down(arrow);
          await page.waitForFunction(id => window.astera.nearby === id, id, { timeout: 3000 });
        } finally {
          await page.keyboard.up(arrow);
        }
      }
      const cell = (await state()).cells[id];
      assert.deepEqual(cell.cell, expected);
      await page.mouse.click(...cell.point);
      return cell.point;
    }
    try {
      await page.goto(`http://127.0.0.1:${server.address().port}/?capture_telegraph`);
      await wait('title', { button: 'はじめから' });
      await capture('title');
      await button('はじめから');
      const harbor = await wait('harbor', { locked: false });
      assert.equal(harbor.bridge_blocked, true);
      await capture('harbor');

      const guide = await target('guide', 'ArrowLeft', [8, 6]);
      const firstPage = await wait('dialogue', { asset: '' });
      assert.match(firstPage.last_effect.asset, /\/astera\/fx\/fx_receive_pulse\.png$/);
      assert.ok(Math.hypot(...firstPage.last_effect.point.map((value, i) => value - guide[i])) < 0.5);
      await page.keyboard.press('Escape');
      await wait('harbor', { status: 'cancelled', locked: false });
      await target('guide', 'ArrowLeft', [8, 6]);
      await wait('dialogue');
      await page.keyboard.press('Enter');
      await wait('dialogue', { asset: 'res://assets/vsl/astera/portrait/kai_neutral.png' });
      await page.keyboard.press('Enter');
      await wait('dialogue', { asset: 'res://assets/vsl/astera/portrait/kai_resolve.png' });
      await capture('dialogue');
      await page.keyboard.press('Enter');
      await wait('dialogue', { asset: '' });
      await page.keyboard.press('Enter');
      await wait('cg', { asset: 'res://assets/vsl/astera/cg/cg01_opening_r1.png' });
      await capture('cg');
      await page.keyboard.press('Enter');
      await wait('cg', { asset: 'res://assets/vsl/astera/cg/cg02_wind_r1.png' });
      await page.keyboard.press('Escape');
      await wait('harbor', { status: 'cancelled', locked: false });

      const mina = await target('mina', 'ArrowRight', [10, 6]);
      await wait('retry', { button: '再試行' });
      await button('再試行');
      const abduction = await wait('pose', { pose: 'mina', stale_ignored: true });
      assert.equal(abduction.asset, 'res://assets/vsl/astera/object/pose_soldier_abduction_r2.png');
      assert.deepEqual(abduction.pose_point, mina);
      assert.deepEqual(abduction.hidden, ['mina']);
      await wait('pose', { pose: 'mina', pose_row: 1 });
      await capture('abduction');
      await wait('harbor', { locked: false });

      const child = await target('child', 'ArrowUp', [9, 5]);
      const rescue = await wait('pose', { pose: 'child' });
      assert.equal(rescue.asset, 'res://assets/vsl/astera/object/pose_kai_carry_rescue_r2.png');
      assert.deepEqual(rescue.pose_point, child);
      assert.deepEqual(rescue.hidden, ['child', '']);
      await capture('rescue');
      await wait('harbor', { bridge: 'astera_event_bridge_plank', bridge_blocked: false, locked: false });

      const beforeBattle = await state();
      await target('guard', 'ArrowDown', [9, 7]);
      const telegraph = await page.waitForFunction(() => {
        const state = window.astera;
        return state?.screen === 'battle' && state.cast?.option_id === 'attack' &&
          state.cast.targets?.includes('nagi') && state;
      }, undefined, { timeout: 30000 }).then(result => result.jsonValue());
      assert.match(telegraph.asset, /\/astera\/bg\/astella_battle_background\.png$/);
      assert.ok(Object.values(telegraph.art).every(asset => asset.startsWith('res://assets/vsl/astera/battle/')));
      assert.match(telegraph.lynx, /\/lux_hover\.png$/);
      await capture('telegraph');
      await page.evaluate(() => { window.asteraResumeTelegraph = true; });

      await wait('battle', { button: '攻撃' });
      await capture('battle');
      await button('攻撃');
      await page.waitForFunction(() => Object.keys(window.astera.buttons).some(label => label.startsWith('黒い獣')));
      await button(Object.keys((await state()).buttons).find(label => label.startsWith('黒い獣')));
      const result = await wait('result', { button: 'つづける' });
      assert.ok(result.result_art.some(path => path.endsWith('/lux_hover.png')));
      assert.ok(result.result_art.every(path => path.startsWith('res://assets/vsl/astera/')));
      assert.equal(result.revision, beforeBattle.revision, 'result remains an uncommitted candidate');
      await capture('result');
      await button('つづける');
      const returned = await wait('harbor', { scenario: 'goal', locked: false });
      assert.ok(returned.revision > beforeBattle.revision);
      assert.equal(returned.bridge, 'astera_event_bridge_plank');
      assert.deepEqual(returned.issues, []);
      assert.deepEqual(errors, []);
      console.log(`Astera Chromium ${width}x${height}: passed`);
    } catch (error) {
      await capture('failure');
      console.error(await state(), errors);
      throw error;
    } finally {
      await page.close();
    }
  }
} finally {
  await browser?.close();
  server.close();
}
