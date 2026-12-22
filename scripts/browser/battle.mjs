import assert from 'node:assert/strict';
import { matchingPixels } from './rendered.mjs';

const box = (left, top, right, bottom) => ({ left, top, right, bottom });
const mint = [167, 226, 206];
const blue = [144, 198, 237];
const coral = [255, 166, 142];
const amber = [240, 196, 138];
const results = { victory: mint, escaped: amber, defeat: coral };

const pixel = (frame, x, y) => (y * frame.width + x) * 4;
const near = (rgba, i, color, tolerance = 4) => color.every((v, c) => Math.abs(v - rgba[i + c]) <= tolerance);
const count = (frame, area, color, tolerance) => matchingPixels(frame, area,
  (rgba, i) => near(rgba, i, color, tolerance)).count;

export const outcome = (frame) => {
  if (!near(frame.data, pixel(frame, 255, 190), [17, 31, 40])) return undefined;
  return Object.keys(results).find((key) => count(frame, box(265, 160, 465, 220), results[key]) > 100);
};
export const isBattle = (frame) => Boolean(outcome(frame))
  || (near(frame.data, pixel(frame, 8, 8), [11, 23, 29]) && count(frame, box(22, 13, 182, 35), mint) > 30);
const ready = (frame) => isBattle(frame) && !outcome(frame)
  && ([[24, 43, 53], [38, 66, 76]].some((color) => near(frame.data, pixel(frame, 45, 526), color)));

const cardX = [32, 158, 836, 962];
const backdrop = [7, 16, 24];
const gauge = (frame, card, kind, result = false) => {
  const x = cardX[card] + 8;
  const y = kind === 'hp' ? 436 : 452;
  const color = kind === 'hp' ? (card < 2 ? mint : coral) : blue;
  // The result panel covers the rightmost 25 pixels of Mira’s gauges.
  const end = result ? Math.min(x + 100, 241) : x + 100;
  const tint = result ? color.map((v, i) => Math.round((v * 70 + backdrop[i] * 185) / 255)) : color;
  return count(frame, box(x, y, end, y + 1), tint, 3);
};
const vitals = (frame, result = false) => ['hp', 'ap'].flatMap((kind) =>
  [0, 1].map((index) => gauge(frame, index, kind, result)));
const actor = (frame) => count(frame, box(54, 366, 123, 370), mint) > 20 ? 0 : 1;
export function battleControls(page, wait, save) {
  const click = (x, y) => page.mouse.click(x, y);
  const choose = (row = 0) => click(486, 535 + 32 * row);
  const selection = (previous) => wait((frame) =>
    count(frame, box(436, 518, 751, 614), mint) > 45
      && (!previous || matchingPixels(frame, box(437, 492, 730, 516),
        (rgba, i) => Math.abs(rgba[i] - previous.frame.data[i]) > 30).count > 35),
    'the selectable battle option');
  const command = () => wait((frame) => ready(frame) || outcome(frame), 'a command or battle result', 13_000);

  async function act(kind, actorIndex = 0, target = 0) {
    switch (kind) {
      case 'guard':
        await click(95, 575);
        break;
      case 'escape':
        await click(285, 615);
        break;
      case 'attack':
        await click(95, 535);
        await selection();
        await choose(target);
        break;
      case 'art':
      case 'mend': {
        await click(285, 535);
        const arts = await selection();
        await choose(kind === 'mend' || actorIndex === 0 ? 0 : 1);
        await selection(arts);
        await choose();
        break;
      }
      case 'revive':
      case 'tonic': {
        await click(285, 575);
        const items = await selection();
        await choose(kind === 'revive' ? 0 : 1);
        await selection(items);
        await choose();
        break;
      }
      default:
        assert.fail(`Unsupported browser command ${kind}`);
    }
    await page.mouse.move(1108, 692);
    await wait((frame) => !ready(frame) || outcome(frame), `the ${kind} command to resolve`);
  }

  function assertVitals(entry, expected) {
    const incoming = vitals(entry.frame).map((value, index) => index % 2 ? Math.min(value, 75) : value);
    assert.deepEqual(incoming, expected, 'Both HP/AP gauges carry forward from the result');
  }

  async function fight(strategy, label) {
    let shot = await command();
    let usedArt = false;
    let tonicsUsed = 0;
    let usedRevive = false;
    for (let step = 0; step < 24 && !outcome(shot.frame); step++) {
      const frame = shot.frame;
      const active = actor(frame);
      const [, , rowanAP, miraAP] = vitals(frame);
      assert(isBattle(frame), 'Battle remains open during command input');
      if (strategy === 'guard') {
        await act('guard');
      } else if (strategy === 'escape') {
        const twoEnemies = gauge(frame, 2, 'hp') > 0 && gauge(frame, 3, 'hp') > 0;
        const rowanHP = gauge(frame, 0, 'hp');
        // After the rear bat falls, two living party members guarantee escape,
        // even against Cave Wisp. Mira can heal Rowan or help kill the bat.
        if (!twoEnemies) await act('escape');
        else if (active === 1 && rowanHP > 0 && rowanHP <= 80 && miraAP >= 19) await act('mend', active);
        else await act('attack', active, 1);
      } else {
        const rowanHP = Math.round(gauge(frame, 0, 'hp') * 44 / 100);
        const miraHP = Math.round(gauge(frame, 1, 'hp') * 32 / 100);
        const hp = active === 0 ? rowanHP : miraHP;
        const otherHP = active === 0 ? miraHP : rowanHP;
        const wardenHP = gauge(frame, 2, 'hp') * 64 / 100;
        const foxHP = gauge(frame, 3, 'hp') * 24 / 100;
        const pulse = active === 1 && miraAP >= 31;
        if (strategy === 'fixed') {
          if (pulse && wardenHP <= 19 && foxHP <= 20) {
            await act('art', active);
          } else if (active === 0 && wardenHP <= 21 && foxHP === 0) {
            await act('attack');
          } else if (otherHP === 0 && !usedRevive && (hp >= 17 || hp < 8)) {
            await act('revive');
            usedRevive = true;
          } else if (tonicsUsed < 3 && foxHP === 0 && wardenHP > 23
              && (rowanHP || miraHP) >= 9 && (rowanHP || miraHP) <= 18) {
            await act('tonic');
            tonicsUsed++;
          } else if (pulse) {
            await act('art', active);
          } else {
            const targetFox = foxHP > 0 && (active === 1 || foxHP > 20 || miraHP === 0 || miraAP < 31);
            await act('attack', active, targetFox ? 1 : 0);
          }
        } else if (!usedArt && (pulse || (active === 0 && rowanAP >= 30))) {
          await act('art', active);
          usedArt = true;
        } else {
          await act('attack', active);
        }
      }
      shot = await command();
    }
    const expected = { guard: 'defeat', escape: 'escaped', victory: 'victory', fixed: 'victory' }[strategy];
    assert.equal(outcome(shot.frame), expected, `${label} reaches the ${expected} screen`);
    if (expected === 'victory') {
      // Both reward rows extend beyond the corresponding rows of an escape or defeat result.
      for (const top of [299, 327]) {
        assert(count(shot.frame, box(463, top, 540, top + 22), [233, 238, 231]) > 20,
          'Victory presents an EXP value for each character');
      }
    }
    await save(label, shot);
    const remaining = vitals(shot.frame, true);
    console.log(`PASS: ${label} (${expected}) gauges ${remaining.join('/')}`);
    return remaining;
  }

  async function fixedCommand() {
    const shot = await command();
    assert(near(shot.frame.data, pixel(shot.frame, 375, 624), [20, 35, 43]),
      'The fixed encounter disables the Escape command');
    return shot;
  }

  return { command, fight, fixedCommand, assertVitals, return: () => click(410, 520), retry: () => click(370, 520),
    checkpoint: () => click(690, 520) };
}
