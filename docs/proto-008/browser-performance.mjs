import assert from 'node:assert/strict';
import { mkdir, readFile, writeFile } from 'node:fs/promises';
import { capture, launch, matchingPixels, waitForFrame } from '../../scripts/browser/rendered.mjs';

const build = new URL('../../build/', import.meta.url);
const output = new URL('proto-008/', build);
const fixture = await readFile(new URL('proto-007b-preboss.json', build), 'utf8');
await mkdir(output, { recursive: true });
const browser = await launch();
const cdp = await browser.newBrowserCDPSession();
const { gpu } = await cdp.send('SystemInfo.getInfo');
const url = new URL(process.env.PROTO_WEB_URL ?? 'http://127.0.0.1:8765/');
const stats = { renderer: gpu.auxAttributes?.glRenderer, resolution: [1120, 704], samples: {} };

const match = (rgb, n = 3) => (p, i) => rgb.every((v, c) => Math.abs(p[i + c] - v) <= n);
const at = (f, x, y, rgb) => match(rgb)(f.data, (y * f.width + x) * 4);
const box = (left, top, right, bottom) => ({ left, top, right, bottom });
const world = box(25, 89, 855, 663);
const marker = (frame, rgb) => matchingPixels(frame, world, match(rgb, 0));
const hero = frame => marker(frame, [255, 229, 161]);
const panel = frame => matchingPixels(frame, box(340, 130, 780, 570), match([20, 31, 39])).count > 4000;
const ready = frame => at(frame, 404, 490, [16, 29, 40])
  && [[24, 43, 53], [38, 66, 76]].some(rgb => at(frame, 416, 523, rgb));
const option = frame => matchingPixels(frame, box(584, 522, 803, 553), match([167, 226, 206], 22)).count > 35;

async function sample(page, name, duration, act = async () => {}) {
  const recording = page.evaluate(ms => window.proto008Sample(ms), duration);
  await act();
  const frames = await recording;
  assert(frames.length > 2, 'got browser animation frame samples');
  const deltas = frames.slice(1).map((frame, i) => frame.time - frames[i].time).sort((a, b) => a - b);
  const drawings = frames.filter(frame => frame.draws > 0).map(frame => frame.draws).sort((a, b) => a - b);
  const percentile = (values, n) => values[Math.ceil(values.length * n) - 1] ?? null;
  const pageSession = await page.context().newCDPSession(page);
  const heap = await pageSession.send('Runtime.getHeapUsage');
  await pageSession.detach();
  const { processInfo } = await cdp.send('SystemInfo.getProcessInfo');
  const memory = await Promise.all(processInfo.map(async ({ id, type }) => {
    const file = await readFile('/proc/' + id + '/smaps_rollup', 'utf8').catch(() => '');
    return { type, pssKiB: Number(file.match(/^Pss:\s+(\d+)/m)?.[1]) || null };
  }));
  stats.samples[name] = {
    fps: deltas.length * 1000 / (frames.at(-1).time - frames[0].time),
    frameIntervals: deltas.length, p50Ms: percentile(deltas, 0.5), p95Ms: percentile(deltas, 0.95),
    maxMs: deltas.at(-1), drawSamples: drawings.length,
    drawCallsP50: percentile(drawings, 0.5), drawCallsMax: drawings.at(-1) ?? null, heap, memory,
  };
  console.log(name, JSON.stringify(stats.samples[name]));
}

async function run(fx) {
  const page = await browser.newPage({ viewport: { width: 1120, height: 704 }, deviceScaleFactor: 1 });
  const wait = (test, label) => waitForFrame(page, test, 40_000, label);
  const click = (x, y) => page.mouse.click(x, y);
  const press = key => page.keyboard.press(key);
  await page.addInitScript(() => {
    let draws = 0;
    // Count WebGL calls made against the game's canvas. This hook is used only in the measurement context.
    for (const method of ['drawArrays', 'drawElements', 'drawArraysInstanced', 'drawElementsInstanced', 'drawRangeElements']) {
      const original = WebGL2RenderingContext.prototype[method];
      WebGL2RenderingContext.prototype[method] = function (...args) {
        if (this.canvas.id === 'canvas') draws++;
        return original.apply(this, args);
      };
    }
    window.proto008Sample = duration => new Promise(resolve => {
      const frames = [];
      let first;
      function tick(time) {
        first ??= time;
        frames.push({ time, draws });
        draws = 0;
        if (time - first < duration) requestAnimationFrame(tick);
        else resolve(frames.slice(1));
      }
      requestAnimationFrame(tick);
    });
  });

  async function walk(key, ms) {
    await page.keyboard.down(key);
    try {
      await page.waitForTimeout(ms);
    } finally {
      await page.keyboard.up(key);
    }
  }

  try {
    url.search = '?prototype=006&exploration_art=1' + (fx ? '&battle_fx=1' : '');
    assert((await page.goto(url.href))?.ok());
    await page.locator('#status').waitFor({ state: 'hidden', timeout: 50_000 });
    await wait(frame => hero(frame).count > 2, 'exploration startup');
    if (fx) {
      await sample(page, 'ashford-idle', 6000);
      await sample(page, 'ashford-moving', 6000, async () => {
        for (const direction of ['d', 'a', 'd', 'a', 'd', 'a']) await walk(direction, 850);
      });
    }

    const installed = await page.evaluate(primary => new Promise(resolve => {
      const bridge = window.theLastWorldSave;
      bridge.request('read', 'manual', '{}', '{}', reply => {
        const { pair } = JSON.parse(reply);
        bridge.request('commit', 'manual', JSON.stringify(pair),
          JSON.stringify({ ...pair, primary }), response => resolve(JSON.parse(response).status));
      });
    }), fixture);
    assert.equal(installed, 'ok');
    await click(652, 27);
    await wait(panel, 'save menu');
    await press('ArrowDown');
    await press('Enter');
    const seal = frame => marker(frame, [255, 105, 87]);
    await wait(frame => hero(frame).count > 2 && seal(frame).count > 5 && !panel(frame), 'fixture mine landing');
    for (let i = 0; i < 18; i++) {
      const { frame } = await capture(page);
      const dx = seal(frame).x - hero(frame).x;
      assert(Number.isFinite(dx), 'player and seal visible');
      if (Math.abs(dx) < 32) break;
      await walk(dx > 0 ? 'd' : 'a', Math.min(320, Math.max(65, (Math.abs(dx) - 23) * 4)));
    }
    await press('e');
    await wait(ready, 'Warden commands');
    const name = fx ? 'fx-on' : 'fx-off';
    await sample(page, name + '-command-idle', 6000);
    await click(472, 659);
    await wait(option, 'Link Art');
    await click(653, 534);
    await wait(frame => option(frame) && at(frame, 789, 568, [24, 43, 53]), 'Warden and fox targets');
    await sample(page, name + '-after-confirmation', 6000, () => click(653, 534));
    await wait(ready, 'command input returned');
  } finally {
    await page.close();
  }
}

try {
  await run(false);
  await run(true);
  console.log(stats.renderer);
} finally {
  await writeFile(new URL('browser-performance.json', output), JSON.stringify(stats, null, 2) + '\n');
  await cdp.detach();
  await browser.close();
}
