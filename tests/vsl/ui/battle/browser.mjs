import assert from 'node:assert/strict';
import { mkdir } from 'node:fs/promises';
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

async function fixture(mode, count, width, height, dpr = 1) {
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
    await page.goto(url.href);
    await page.waitForFunction(() => window.horizonBattle?.nodes?.CommandPalette
        || window.horizonBattle?.nodes?.BattleResult || window.horizonBattle?.nodes?.Combatants, null, { timeout: 30_000 });
    await page.waitForFunction(({ mode, count }) => {
        const state = window.horizonBattle;
        if (['battle', 'fields'].includes(mode)) return !!state?.nodes?.Command_attack?.w;
        if (mode === 'missing') return !!state?.nodes?.CancelBattle?.w;
        if (mode === 'fx') return state?.nodes?.Combatants?.h > 0;
        if (['defeat', 'escaped'].includes(mode)) return !!state?.nodes?.BattleResult?.w;
        return !!state?.nodes?.['Growth_party_' + (count - 1)]?.w
            && state.text.some((text) => text.includes('人物EXP +140'));
    }, { mode, count });
    assert.equal(await page.evaluate(() => devicePixelRatio), dpr);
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
    for (const [width, height, dpr] of [[1920, 1080, 1], [1120, 704, 1], [1024, 768, 1], [1120, 704, 2]]) {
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

        const result = await fixture('both', 4, width, height, dpr);
        const growth = await model(result.page);
        for (let i = 0; i < 4; i++) inBounds(growth.nodes['Growth_party_' + i], growth, 'growth row');
        inBounds(growth.nodes.Exit_return, growth, 'return');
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
        ['version', 3], ['capped', 4], ['fixed', 4], ['escaped', 2], ['defeat', 4], ['fx', 4]]) {
        const test = await fixture(mode, count, 1120, 704);
        const state = await model(test.page);
        const has = (value) => state.text.some((text) => text.includes(value));
        if (['none', 'level', 'version', 'capped', 'fixed'].includes(mode)) {
            assert.equal(Object.keys(state.nodes).filter((name) => name.startsWith('Growth_party_')).length, count);
            assert.equal(has('LEVEL UP!'), ['level', 'fixed'].includes(mode));
            assert.equal(has('VERSION UP!'), ['version', 'fixed'].includes(mode));
        }
        if (mode === 'fixed') assert.ok(has('イベント完了時に確定'));
        if (mode === 'capped') assert.ok(has('戦利品なし') && state.text.includes('+0pt'));
        if (mode === 'escaped') assert.ok(!has('人物EXP') && state.nodes.Exit_return);
        if (mode === 'defeat') assert.ok(state.nodes.Exit_retry && state.nodes.Exit_load_checkpoint);
        if (mode === 'battle') {
            assert.equal(Object.keys(state.nodes).filter((name) => name.startsWith('Status_party_')).length, count);
        }
        await capture(test);
    }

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
    console.log(`HORIZON CHROMIUM: ${checked} captured layouts plus input and scrolling checks`);
} finally {
    await browser.close();
}
