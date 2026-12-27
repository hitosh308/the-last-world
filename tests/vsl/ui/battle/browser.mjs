import assert from 'node:assert/strict';
import { mkdir, writeFile } from 'node:fs/promises';
import { createRequire } from 'node:module';
import path from 'node:path';

const require = createRequire(new URL('../../../../scripts/browser/package.json', import.meta.url));
const { chromium } = require('playwright');
const base = process.env.HORIZON_BATTLE_URL || 'http://127.0.0.1:8765/';
const output = process.env.HORIZON_BATTLE_EVIDENCE || 'build/horizon-battle-evidence';
await mkdir(output, { recursive: true });
const browser = await chromium.launch({
    executablePath: process.env.BROWSER_EXECUTABLE || undefined,
    args: ['--use-gl=angle', '--use-angle=swiftshader', '--enable-unsafe-swiftshader'],
});
let checked = 0;
const measurements = [];
const matrix = [1, 2].flatMap((dpr) => [[1920, 1080, dpr], [1120, 704, dpr], [1024, 768, dpr]]);

async function fixture(mode, count, width, height, dpr = 1, holdGrowth = false) {
    const page = await browser.newPage({ viewport: { width, height }, deviceScaleFactor: dpr });
    const errors = [];
    page.on('pageerror', (error) => errors.push(String(error)));
    page.on('console', (message) => {
        if (/SCRIPT ERROR:|Parse Error:|Failed loading resource:|Aborted\(/.test(message.text())) {
            errors.push(message.text());
        }
    });
    const url = new URL(base);
    url.searchParams.set('case', mode);
    url.searchParams.set('count', count);
    if (holdGrowth) url.searchParams.set('hold_growth', '');
    await page.goto(url.href);
    await page.waitForFunction(() => window.horizonBattle?.nodes?.CommandPalette
        || window.horizonBattle?.nodes?.BattleResult || window.horizonBattle?.nodes?.Combatants, null, { timeout: 30_000 });
    await page.waitForFunction(({ mode, count, holdGrowth }) => {
        const state = window.horizonBattle;
        if (['battle', 'fields'].includes(mode)) return !!state?.nodes?.Command_attack?.w;
        if (mode === 'missing') return !!state?.nodes?.CancelBattle?.w;
        if (holdGrowth) return !!state?.nodes?.SkipGrowth?.w;
        if (mode === 'fx') return state?.nodes?.Combatants?.h > 0;
        if (['defeat', 'escaped'].includes(mode)) return !!state?.nodes?.BattleResult?.w;
        if (mode === 'zero') return !!state?.nodes?.Growth_party_0?.w && !state.nodes.SkipGrowth;
        return !!state?.nodes?.['Growth_party_' + (count - 1)]?.w
            && state.text.some((text) => text.includes('人物EXP +140'));
    }, { mode, count, holdGrowth });
    assert.equal(await page.evaluate(() => devicePixelRatio), dpr);
    const canvas = await page.locator('canvas').evaluate((node) =>
        [node.clientWidth, node.clientHeight, node.width, node.height]);
    assert.deepEqual(canvas, [width, height, width * dpr, height * dpr]);
    return { page, errors, label: `${mode}-${count}-${width}x${height}-dpr${dpr}` };
}

async function model(page) {
    return page.evaluate(() => window.horizonBattle);
}

function inBounds(box, bounds, label) {
    assert.ok(box && box.x >= -1 && box.y >= -1
        && box.x + box.w <= bounds.width + 1 && box.y + box.h <= bounds.height + 1,
    `${label}: ${JSON.stringify(box)} in ${bounds.width}×${bounds.height}`);
}

function resultFormation(state, count) {
    const figures = [];
    const panel = state.nodes.BattleResult;
    const stage = state.nodes.Combatants;
    const bottom = (rect) => rect.y + rect.h;
    assert.equal(Object.keys(state.result_pairs).length, count);
    for (let i = 0; i < count; i++) {
        const { figure, lynx } = state.result_pairs[`party_${i}`];
        for (const box of [figure, lynx]) {
            inBounds(box, state, 'result sprite');
            assert.ok(box.w > 0 && box.h > 0 && box.x >= stage.x
                && box.x + box.w <= panel.x - 4 && bottom(box) <= bottom(stage),
                `Sprite stays in the left lane: ${JSON.stringify(box)}`);
        }
        assert.ok(lynx.x + lynx.w < figure.x && bottom(lynx) < bottom(figure));
        assert.ok(bottom(figure) >= state.height * 0.75 && bottom(figure) <= state.height * 0.92,
            `Feet are on the mine floor: ${bottom(figure)}`);
        figures.push(figure);
    }
    if (count >= 2) {
        assert.equal(bottom(figures[0]), bottom(figures[1]));
        assert.ok(figures[0].x + figures[0].w < state.result_pairs.party_1.lynx.x);
    }
    for (const rear of figures.slice(2)) {
        assert.ok(bottom(figures[0]) - bottom(rear) >= state.height * 0.10);
        assert.ok(rear.h < figures[0].h);
    }
    if (count === 4) {
        assert.ok(figures[2].x + figures[2].w < state.result_pairs.party_3.lynx.x);
    }
}

async function click(page, name) {
    const state = await model(page);
    const node = state.nodes[name];
    assert.ok(node && !node.disabled, `Expected enabled ${name}`);
    const canvas = await page.locator('canvas').boundingBox();
    await page.mouse.click(canvas.x + (node.x + node.w / 2) * canvas.width / state.width,
        canvas.y + (node.y + node.h / 2) * canvas.height / state.height);
}

async function capture(test) {
    assert.deepEqual(test.errors, [], test.label);
    await test.page.screenshot({ path: path.join(output, `${test.label}.png`) });
    await test.page.close();
    checked++;
    console.log('PASS', test.label);
}


async function waitFocus(page, name) {
    await page.waitForFunction((target) => window.horizonBattle?.focus === target, name);
}

async function waitScroll(page, name, end) {
    await page.waitForFunction(({ name, end }) => {
        const region = window.horizonBattle?.nodes?.[name];
        return region && Math.abs(region.scroll - (end ? region.scroll_max : 0)) <= 1;
    }, { name, end });
}

function fieldText(state, name, expected) {
    const region = state.nodes.OtherworldField;
    const label = state.nodes[name];
    inBounds(region, state, 'field panel');
    inBounds(label, state, name);
    assert.equal(label.text, expected);
    assert.ok(label.w >= label.min_w && label.x + label.w <= region.x + region.w + 1);
}

try {
    for (const [width, height, dpr] of matrix) {
        const test = await fixture('battle', 4, width, height, dpr);
        const state = await model(test.page);
        const palette = state.nodes.CommandPalette;
        const combatants = state.nodes.Combatants;
        inBounds(palette, state, 'command palette');
        assert.ok(combatants.y + combatants.h <= palette.y);
        for (const command of ['attack', 'art', 'guard', 'item', 'swap', 'escape']) {
            inBounds(state.nodes['Command_' + command], state, command);
        }
        for (let i = 0; i < 4; i++) inBounds(state.nodes['Status_party_' + i], state, 'status card');
        await capture(test);

        const fields = await fixture('fields', 4, width, height, dpr);
        fieldText(await model(fields.page), 'OtherworldValue', '12345 / 67890');
        await fields.page.keyboard.press('Shift+Tab');
        await waitFocus(fields.page, 'FieldNext');
        await fields.page.keyboard.press('Enter');
        await fields.page.waitForFunction(() => window.horizonBattle?.nodes?.OtherworldBreak?.w);
        fieldText(await model(fields.page), 'OtherworldValue', '0 / 123456');
        fieldText(await model(fields.page), 'OtherworldBreak', '法則ブレイク　残り12ラウンド');
        await capture(fields);

        for (const [mode, count] of [['none', 1], ['level', 2], ['version', 3]]) {
            const layout = await fixture(mode, count, width, height, dpr);
            resultFormation(await model(layout.page), count);
            await capture(layout);
        }

        const result = await fixture('both', 4, width, height, dpr);
        const growth = await model(result.page);
        resultFormation(growth, 4);
        const panel = growth.nodes.BattleResult;
        const button = growth.nodes.Exit_return;
        inBounds(panel, growth, 'result panel');
        let rowBottom = panel.y;
        for (let i = 0; i < 4; i++) {
            const row = growth.nodes['Growth_party_' + i];
            inBounds(row, growth, 'growth row');
            assert.ok(row.y >= rowBottom && row.y + row.h <= button.y);
            rowBottom = row.y + row.h;
            const art = growth.nodes['PairArt_party_' + i];
            assert.ok(art.w >= 74 && art.h >= 64 && art.x >= row.x);
        }
        inBounds(button, growth, 'return');
        assert.equal(button.text, 'つづける');
        assert.ok(Math.abs((button.x + button.w / 2) - (panel.x + panel.w / 2)) <= 1);
        assert.ok(Math.abs(button.w / growth.width - 0.271) < 0.01);
        assert.ok(growth.nodes.LootScroll.y < growth.nodes.GrowthDetailScroll.y);
        assert.ok(growth.nodes.GrowthDetailScroll.scroll_max > 0, 'Long growth detail scrolls');
        measurements.push({ width, height, dpr, panel, button,
            title: growth.nodes.ResultTitle, outcome: growth.nodes.ResultOutcome });
        assert.ok(growth.nodes.LootScroll.scroll_max > 0, 'Only loot list scrolls for 20 drops');
        assert.ok(growth.text.some((text) => text.includes('LEVEL UP!  Lv 8 → 10')));
        assert.ok(growth.text.some((text) => text.includes('VERSION UP!  Ver. 1 → 3')));
        await result.page.keyboard.press('ArrowUp');
        await waitFocus(result.page, 'GrowthDetailScroll');
        await result.page.keyboard.press('End');
        await waitScroll(result.page, 'GrowthDetailScroll', true);
        await result.page.keyboard.press('ArrowLeft');
        await waitFocus(result.page, 'LootScroll');
        await result.page.keyboard.press('PageDown');
        await result.page.waitForFunction(() => window.horizonBattle?.nodes?.LootScroll?.scroll > 0);
        await result.page.keyboard.press('End');
        await waitScroll(result.page, 'LootScroll', true);
        await result.page.keyboard.press('Home');
        await waitScroll(result.page, 'LootScroll', false);
        await result.page.keyboard.press('Escape');
        await waitFocus(result.page, 'Exit_return');
        await result.page.keyboard.press('Shift+Tab');
        await waitFocus(result.page, 'GrowthDetailScroll');
        await result.page.keyboard.press('Home');
        await waitScroll(result.page, 'GrowthDetailScroll', false);
        await capture(result);
    }
    for (const [mode, count] of [['battle', 1], ['battle', 2], ['battle', 3], ['none', 1], ['level', 2],
        ['version', 3], ['capped', 4], ['fixed', 4], ['escaped', 2], ['defeat', 4], ['fx', 4], ['long', 4], ['zero', 1]]) {
        const test = await fixture(mode, count, 1120, 704);
        const state = await model(test.page);
        const has = (value) => state.text.some((text) => text.includes(value));
        if (['none', 'level', 'version', 'capped', 'fixed'].includes(mode)) {
            assert.equal(Object.keys(state.nodes).filter((name) => name.startsWith('Growth_party_')).length, count);
            assert.equal(has('LEVEL UP!'), ['level', 'fixed'].includes(mode));
            assert.equal(has('VERSION UP!'), ['version', 'fixed'].includes(mode));
        }
        if (mode === 'fixed') assert.ok(has('イベント完了時に確定'));
        if (mode === 'long') {
            const name = state.nodes.SelectedGrowthName;
            assert.equal(name.text, '第七研究区画・遠征調査隊の主任観測員ローワン   /   長距離同調試験用リンクス・シンダー');
            assert.ok(name.h > name.font_size * 2 && name.w <= state.nodes.GrowthDetailScroll.w);
            assert.ok(has('第七研究区画の遠征調査で使用した長距離用の水路の守護具'));
        }
        if (mode === 'zero') {
            assert.ok(has('人物EXP +0   学習データ +0   シンクロ +0pt'));
            assert.ok(has('能力値の変化なし') && has('戦利品なし'));
            assert.ok(!has('LEVEL UP!') && !has('VERSION UP!'));
        }
        if (mode === 'capped') assert.ok(has('戦利品なし') && state.text.includes('+0pt'));
        if (mode === 'escaped') assert.ok(!has('人物EXP') && state.nodes.Exit_return);
        if (mode === 'defeat') {
            resultFormation(state, count);
            assert.ok(state.nodes.BattleResult.h < state.height * 0.5);
            inBounds(state.nodes.Exit_retry, state, 'retry');
            inBounds(state.nodes.Exit_load_checkpoint, state, 'checkpoint');
        }
        if (mode === 'battle') {
            assert.equal(Object.keys(state.nodes).filter((name) => name.startsWith('Status_party_')).length, count);
        }
        await capture(test);
    }

    const skipped = await fixture('both', 4, 1024, 768, 2, true);
    const beforeSkip = await model(skipped.page);
    assert.ok(beforeSkip.text.includes('人物EXP +0   学習データ +0   シンクロ +0pt'));
    await click(skipped.page, 'SkipGrowth');
    await skipped.page.waitForFunction(() => !window.horizonBattle.nodes.SkipGrowth
        && window.horizonBattle.text.some((text) => text.includes('人物EXP +140')));
    await waitFocus(skipped.page, 'Exit_return');
    assert.deepEqual((await model(skipped.page)).event, {});
    await click(skipped.page, 'Exit_return');
    await skipped.page.waitForFunction(() => window.horizonBattle.event?.action === 'return'
        && window.horizonBattle.nodes.Exit_return?.disabled);
    skipped.label = 'skipped-and-return-1024x768-dpr2';
    await capture(skipped);

    const missing = await fixture('missing', 4, 1120, 704);
    await waitFocus(missing.page, 'CancelBattle');
    assert.ok(!(await model(missing.page)).nodes.Exit_return);
    await capture(missing);

    const commands = await fixture('battle', 4, 1024, 768);
    await click(commands.page, 'Command_art');
    await commands.page.waitForFunction(() => window.horizonBattle?.nodes?.Option_art_long?.disabled);
    await commands.page.keyboard.press('Enter');
    await commands.page.waitForFunction(() => window.horizonBattle?.nodes?.Target_enemy_0);
    await commands.page.keyboard.press('Escape');
    await commands.page.waitForFunction(() => window.horizonBattle?.focus === 'Option_art_strike');
    await commands.page.keyboard.press('Escape');
    await commands.page.waitForFunction(() => window.horizonBattle?.focus === 'Command_art');
    await click(commands.page, 'Command_item');
    await commands.page.waitForFunction(() => window.horizonBattle?.nodes?.Option_item_salve);
    await click(commands.page, 'Option_item_salve');
    await commands.page.waitForFunction(() => window.horizonBattle?.nodes?.Target_party_0);
    await click(commands.page, 'Target_party_0');
    await commands.page.waitForFunction(() => window.horizonBattle?.event?.option === 'item/salve');
    assert.equal((await model(commands.page)).event.target, 'party_0');
    assert.deepEqual(commands.errors, []);
    await commands.page.close();
    console.log('PASS mouse selection, unavailable art, keyboard confirm/cancel, focus and item target');

    const details = await fixture('both', 4, 1120, 704);
    const state = await model(details.page);
    const scroll = state.nodes.LootScroll;
    await details.page.mouse.move(scroll.x + 30, scroll.y + 30);
    await details.page.mouse.wheel(0, 450);
    await details.page.waitForFunction(() => window.horizonBattle.nodes.LootScroll.scroll > 0);
    await click(details.page, 'StandbyGrowth');
    await details.page.keyboard.press('ArrowDown');
    await details.page.keyboard.press('Enter');
    await details.page.waitForFunction(() => window.horizonBattle.text.some((text) => text === 'セラ   /   エコー'));
    details.label = 'standby-growth-and-loot-1120x704-dpr1';
    await capture(details);

    const unpaired = await fixture('unpaired', 3, 1120, 704);
    await click(unpaired.page, 'StandbyGrowth');
    await unpaired.page.keyboard.press('ArrowDown');
    await unpaired.page.keyboard.press('Enter');
    await unpaired.page.waitForFunction(() => window.horizonBattle.text.includes('スパーク（ペア未編成）'));
    assert.ok((await model(unpaired.page)).text.includes('VERSION UP!  Ver. 0 → 2'));
    await capture(unpaired);
    await writeFile(path.join(output, 'measurements.json'), JSON.stringify(measurements, null, 2) + '\n');
    console.log(`HORIZON CHROMIUM: ${checked} captured layouts plus input and scrolling checks`);
} finally {
    await browser.close();
}
