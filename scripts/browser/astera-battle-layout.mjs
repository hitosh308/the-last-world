import assert from "node:assert/strict";
import { mkdir, writeFile } from "node:fs/promises";
import { join } from "node:path";
import { capture, matchingPixels } from "./rendered.mjs";

const commands = ["attack", "art", "guard", "item", "swap", "escape"];
const withinPixel = (actual, expected, label) => {
    assert.ok(Math.abs(actual - expected) <= 1, `${label}: ${actual} vs ${expected}`);
};

function enclosed(outer, inner, label) {
    assert.ok(inner?.w > 0 && inner.h > 0 && inner.x >= outer.x - 1 && inner.y >= outer.y - 1
        && inner.x + inner.w <= outer.x + outer.w + 1 && inner.y + inner.h <= outer.y + outer.h + 1,
    `${label}: ${JSON.stringify(inner)} inside ${JSON.stringify(outer)}`);
}

function pixels(frame, box, dpr, hex) {
    const [red, green, blue] = Buffer.from(hex, "hex");
    return matchingPixels(frame, {
        left: Math.max(0, Math.ceil(box.x * dpr)),
        top: Math.max(0, Math.ceil(box.y * dpr)),
        right: Math.min(frame.width, Math.floor((box.x + box.w) * dpr)),
        bottom: Math.min(frame.height, Math.floor((box.y + box.h) * dpr)),
    }, (data, i) => data[i] === red && data[i + 1] === green && data[i + 2] === blue).count;
}

function battleLayout(state, frame, bounds, dpr) {
    const { ActiveStatus: dock, Combatants: stage, CommandPalette: palette,
        BattleFeedback: feedback, CommandAvailability: availability } = state.nodes;
    enclosed(bounds, dock, "Battle dock");
    enclosed(bounds, stage, "battle stage");
    enclosed(dock, palette, "command palette");
    assert.ok(stage.y + stage.h <= dock.y, "Dock clears the combatants");
    enclosed(bounds, feedback, "Feedback");
    enclosed(feedback, availability, "Command availability");
    assert.equal(availability.text, "交代：控えなし  /  逃走：逃走不可");
    assert.ok(availability.w >= availability.min_w, "Both reasons fit without clipping");
    assert.ok(pixels(frame, availability, dpr, "78451b") > 20, "Reasons are rendered before pointer input");
    assert.ok(state.nodes.Command_swap.disabled && state.nodes.Command_escape.disabled);
    const cards = Array.from({ length: 4 }, (_, i) => state.nodes[`Status_party_${i}`]);
    const gap = cards[1].x - (cards[0].x + cards[0].w);
    assert.ok(gap >= 0, "Dock divisions have separate frames");
    const share = (dock.w - 4 * gap) / 5;
    for (const [i, panel] of [...cards, palette].entries()) {
        enclosed(dock, panel, `Dock division ${i + 1}`);
        withinPixel(panel.w, share, "One fifth of the dock");
        withinPixel(panel.x, dock.x + i * (share + gap), "Dock column position");
        withinPixel(panel.y, dock.y, "Dock column alignment");
        withinPixel(panel.h, dock.h, "Dock column height");
    }
    withinPixel(palette.x + palette.w, dock.x + dock.w, "Commands occupy the rightmost slot");
    assert.ok(pixels(frame, palette, dpr, "182a3c") > 100 * dpr ** 2, "Navy command panel");
    for (const [i, card] of cards.entries()) {
        const gauges = state.gauges[`Status_party_${i}`];
        for (const [name, color, value] of [
            ["HP", "3b8c66", `${i === 2 ? 0 : 120 + 10 * i} / 180`],
            ["AP", "2e748a", `${24 + 2 * i} / 36`],
        ]) {
            const gauge = gauges[name];
            enclosed(card, gauge, name);
            enclosed(gauge, gauge.track, `${name} track`);
            assert.equal(gauge.value, value);
            assert.equal(gauge.fill, color);
            const count = pixels(frame, gauge.track, dpr, color);
            if (gauge.fraction > 0) assert.ok(count > 8 * dpr ** 2, `${name} fill is rendered for card ${i + 1}`);
            else assert.equal(count, 0, `${name} depletion is rendered for card ${i + 1}`);
        }
        assert.ok(gauges.HP.y + gauges.HP.h <= gauges.AP.y + 1, "HP and AP do not overlap");
    }

    const buttons = commands.map(command => state.nodes[`Command_${command}`]);
    const [left, right] = buttons;
    assert.ok(left.x + left.w <= right.x, "Two distinct command columns");
    for (let row = 0; row < 3; row++) {
        const [a, b] = buttons.slice(row * 2, row * 2 + 2);
        withinPixel(a.x, left.x, "Left command alignment");
        withinPixel(b.x, right.x, "Right command alignment");
        withinPixel(a.y, b.y, "Command row alignment");
        withinPixel(a.w, left.w, "Left command width");
        withinPixel(b.w, right.w, "Right command width");
        withinPixel(a.w, b.w, "Equal command widths");
        if (row > 0) assert.ok(buttons[(row - 1) * 2].y + buttons[(row - 1) * 2].h <= a.y,
            "Three distinct command rows");
        for (const button of [a, b]) {
            enclosed(palette, button, "Command");
            const color = button.disabled ? "576066" : "233649";
            assert.ok(pixels(frame, button, dpr, color) > 4, "Command label is rendered");
        }
    }
}

export async function verifyBattleLayout(browser, origin, { width, height, dpr }, directory) {
    await mkdir(directory, { recursive: true });
    const context = await browser.newContext({ viewport: { width, height }, deviceScaleFactor: dpr });
    const page = await context.newPage();
    const errors = [];
    page.on("pageerror", error => errors.push(error.stack || error.message));
    page.on("console", message => {
        const content = message.text();
        if ((message.type() === "error" || /SCRIPT ERROR:|Parse Error:/.test(content))
            && !/favicon|AudioContext/.test(content) && !errors.includes(content)) errors.push(content);
    });
    const model = () => page.evaluate(() => window.horizonBattle);
    const wait = (condition, arg) => page.waitForFunction(condition, arg, { timeout: 30000 });
    const focus = name => wait(name => window.horizonBattle?.focus === name, name);
    const click = async name => {
        const node = (await model()).nodes[name];
        assert.ok(node && !node.disabled, `Enabled ${name}`);
        await page.mouse.click(node.x + node.w / 2, node.y + node.h / 2);
    };
    const screenshot = async name => {
        const { frame, bytes } = await capture(page);
        await writeFile(join(directory, name + ".png"), bytes);
        assert.deepEqual([frame.width, frame.height], [width * dpr, height * dpr]);
        return frame;
    };

    try {
        await page.goto(origin + "/index.html?case=ci&count=4");
        await page.bringToFront();
        await wait(() => window.horizonBattle?.gauges?.Status_party_3?.AP?.track.w > 0
            && window.horizonBattle?.nodes?.Command_escape?.w > 0);
        const canvas = await page.locator("canvas").evaluate(node => {
            const rect = node.getBoundingClientRect();
            return [rect.x, rect.y, rect.width, rect.height, node.width, node.height, devicePixelRatio];
        });
        assert.deepEqual(canvas, [0, 0, width, height, width * dpr, height * dpr, dpr]);
        const bounds = { x: 0, y: 0, w: width, h: height };
        const battle = await model();
        assert.deepEqual([battle.width, battle.height], [width, height]);
        battleLayout(battle, await screenshot("battle-4"), bounds, dpr);

        // Enter opens the target picker, Escape returns focus, and a pointer click submits an actual UI intent.
        await focus("Command_attack");
        await page.keyboard.press("Enter");
        await wait(() => window.horizonBattle?.nodes?.Target_enemy_0?.w > 0);
        const targetSelection = await model();
        enclosed(targetSelection.nodes.Combatants, targetSelection.nodes.CommandChoices, "Stage submenu");
        enclosed(targetSelection.nodes.CommandChoices, targetSelection.nodes.Target_enemy_0, "Visible target row");
        for (const name of ["Combatants", "ActiveStatus", "CommandPalette", "CommandAvailability",
            ...commands.map(command => `Command_${command}`)]) {
            assert.deepEqual(targetSelection.nodes[name], battle.nodes[name], `Fixed geometry while targeting: ${name}`);
        }
        await page.keyboard.press("Escape");
        await focus("Command_attack");
        await click("Command_attack");
        await wait(() => window.horizonBattle?.nodes?.Target_enemy_0?.w > 0);
        await click("Target_enemy_0");

        await wait(() => window.horizonBattle?.nodes?.Growth_party_3?.w > 0
            && window.horizonBattle?.nodes?.Exit_return?.w > 0
            && window.horizonBattle?.text.some(text => text.includes("人物EXP +140")));
        const result = await model();
        assert.equal(result.nodes.CommandAvailability, undefined, "Reasons are hidden on the result screen");
        assert.deepEqual(result.event, { request: "turn-2-1", option: "attack", target: "enemy_0" });
        const panel = result.nodes.BattleResult;
        enclosed(bounds, panel, "Result panel");
        enclosed(panel, result.nodes.Exit_return, "Return action");
        enclosed(panel, result.nodes.LootScroll, "Loot list");
        enclosed(panel, result.nodes.GrowthDetailScroll, "Growth detail");
        assert.ok(result.nodes.LootScroll.scroll_max > 0, "Loot overflow is scrollable");
        for (let i = 0; i < 4; i++) {
            const card = result.nodes[`Growth_party_${i}`];
            enclosed(panel, card, `Growth row ${i + 1}`);
            assert.ok(card.x + card.w <= result.nodes.LootScroll.x + 1, "Growth and loot columns do not overlap");
        }
        assert.ok(result.text.some(text => text.includes("LEVEL UP!  Lv 8 → 10")));
        assert.ok(result.text.some(text => text.includes("VERSION UP!  Ver. 1 → 3")));
        const frame = await screenshot("result-4");
        assert.ok(pixels(frame, panel, dpr, "eee3cc") > 100, "The result panel is painted");
        assert.ok(pixels(frame, result.nodes.Exit_return, dpr, "2f6378") > 100, "The return button is painted");

        await focus("Exit_return");
        await page.keyboard.press("ArrowUp");
        await focus("GrowthDetailScroll");
        await page.keyboard.press("ArrowLeft");
        await focus("LootScroll");
        await page.keyboard.press("End");
        await wait(() => {
            const loot = window.horizonBattle.nodes.LootScroll;
            return loot.scroll > 0 && Math.abs(loot.scroll - loot.scroll_max) <= 1;
        });
        await page.keyboard.press("Escape");
        await focus("Exit_return");
        await click("Exit_return");
        await wait(() => window.horizonBattle?.event?.action === "return");
        assert.deepEqual(errors, []);
        await writeFile(join(directory, "layout.json"), JSON.stringify({ width, height, dpr, battle, result }, null, 2) + "\n");
        console.log(`PASS ${width}×${height} DPR ${dpr}: five dock divisions, 2×3 commands, disabled reasons, target selection, victory and return`);
    } catch (error) {
        await page.screenshot({ path: join(directory, "failure.png"), timeout: 10000 }).catch(() => {});
        console.error("Battle layout failure:", JSON.stringify({ errors, state: await model().catch(() => null) }));
        throw error;
    } finally {
        await context.close();
    }
}
