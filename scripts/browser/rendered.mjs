import { chromium } from 'playwright';
import { PNG } from 'pngjs';

export async function launch() {
  const browser = await chromium.launch({
    executablePath: process.env.BROWSER_EXECUTABLE || undefined,
    args: ['--use-gl=angle', '--use-angle=swiftshader', '--enable-unsafe-swiftshader'],
  });
  console.log(`Chromium ${browser.version()}`);
  return browser;
}

export function matchingPixels(frame, region, matches) {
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

export async function capture(page) {
  const bytes = await page.screenshot({ timeout: 10_000 });
  return { bytes, frame: PNG.sync.read(bytes) };
}

export async function waitForFrame(page, predicate, timeout, description = 'the expected state') {
  const deadline = Date.now() + timeout;
  do {
    const sample = await capture(page);
    if (predicate(sample.frame)) return sample;
  } while (Date.now() < deadline);
  throw new Error(`The rendered canvas did not show ${description}.`);
}
