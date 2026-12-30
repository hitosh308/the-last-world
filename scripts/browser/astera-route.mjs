import assert from "node:assert/strict";
import { createServer } from "node:http";
import { mkdir, readFile, writeFile } from "node:fs/promises";
import { extname, join } from "node:path";
import { setTimeout as delay } from "node:timers/promises";
import { fileURLToPath } from "node:url";
import { chromium } from "playwright";
import { verifyBattleLayout } from "./astera-battle-layout.mjs";

const build = fileURLToPath(new URL("../../build/", import.meta.url));
const route = process.env.ASTERA_ROUTE ?? "full";
assert.ok(["full", "full-with-layout", "smoke"].includes(route), "Unknown ASTERA_ROUTE");
const smoke = route === "smoke";
const checkLayout = route !== "full";
const battleLayoutOnly = process.env.ASTERA_BATTLE_LAYOUT === "1";
const site = battleLayoutOnly ? "horizon-battle-web" : "astera-browser-web";
const output = smoke ? join(build, "astera-browser", "smoke") : join(build, "astera-browser");
const mime = { ".html": "text/html", ".js": "text/javascript", ".pck": "application/octet-stream",
    ".wasm": "application/wasm", ".png": "image/png" };
const server = createServer(async (request, response) => {
    const match = /^\/([\w.-]*)$/.exec(new URL(request.url, "http://localhost").pathname);
    const file = match?.[1] || "index.html";
    try {
        assert.ok(match && mime[extname(file)]);
        const bytes = await readFile(join(build, site, file));
        response.writeHead(200, { "Content-Type": mime[extname(file)] }).end(bytes);
    } catch {
        response.writeHead(404).end();
    }
});
const matrix = [
    [1120, 704, 1], [1120, 704, 2], [1920, 1080, 1],
    [1920, 1080, 2], [1024, 768, 1], [1024, 768, 2],
];
const directions = [[1, 0, "ArrowRight"], [-1, 0, "ArrowLeft"], [0, 1, "ArrowDown"], [0, -1, "ArrowUp"]];
const started = "vs_s02_evacuated";
const complete = "vs_s03_complete";
const cell = frame => frame.state.location.position_cell.map(Math.floor);

function observe() {
    window.vslContractObserve?.();
    return JSON.parse(window.vslContractFrame || "{}");
}

function pathTo(frame, goal) {
    const origin = cell(frame);
    const paths = new Map([[origin.toString(), []]]);
    const queue = [origin];
    for (const point of queue) {
        const path = paths.get(point.toString());
        if (point.toString() === goal.toString()) return path;
        for (const [dx, dy, key] of directions) {
            const next = [point[0] + dx, point[1] + dy];
            if (frame.collision[next[1]]?.[next[0]] === false && !paths.has(next.toString())) {
                queue.push(next);
                paths.set(next.toString(), [...path, { point: next, key }]);
            }
        }
    }
    assert.fail(`No walkable route from ${origin} to ${goal} on ${frame.location}`);
}

async function play(browser, origin, [width, height, dpr]) {
    const id = `${width}x${height}-dpr${dpr}`;
    const chapterBattles = dpr === 1 && ((width === 1120 && height === 704) || (width === 1024 && height === 768));
    const context = await browser.newContext({ viewport: { width, height }, deviceScaleFactor: dpr });
    const page = await context.newPage();
    const log = [];
    const errors = [];
    const screens = new Set();
    const out = join(output, id);
    await mkdir(out, { recursive: true });
    const record = (message) => {
        log.push(message);
        console.log(`[${id}] ${message}`);
    };
    let checkpoint;
    page.on("pageerror", error => errors.push(error.message));
    page.on("console", message => {
        if (message.type() === "error" && !/favicon|AudioContext/.test(message.text())) errors.push(message.text());
    });
    const wait = async (predicate, message, arg) => {
        checkpoint = message;
        const deadline = performance.now() + 45000;
        do {
            const frame = await page.evaluate(observe);
            if (predicate(frame, arg)) return frame;
            await delay(60);
        } while (performance.now() < deadline);
        assert.fail("Timed out: " + message);
    };
    const capture = async (name) => {
        if (!screens.has(name)) {
            screens.add(name);
            await page.screenshot({ path: join(out, name + ".png"), timeout: 20000 });
        }
    };
    const click = async (point, label) => {
        const canvas = page.locator("canvas");
        const box = await canvas.boundingBox();
        assert.ok(box && point.every(n => n > 0 && n < 1), `Visible pointer coordinates for ${label}: ${point}`);
        const coords = [box.x + box.width * point[0], box.y + box.height * point[1]];
        const input = await page.evaluate(() => ({
            focus: document.hasFocus(), active: document.activeElement?.tagName,
            viewport: [innerWidth, innerHeight], dpr: devicePixelRatio,
        }));
        assert.equal(input.focus, true, "The game tab has focus");
        if (label !== "はじめから") assert.equal(input.active, "CANVAS");
        record(`click ${label} css=${coords.map(n => n.toFixed(1))} canvas=${[box.width, box.height]} ${JSON.stringify(input)}`);
        await page.mouse.click(...coords);
    };
    const layout = async (frame) => {
        assert.equal(Math.round(frame.ui_width), width, "UI uses the logical viewport width");
        const canvas = await page.locator("canvas").evaluate(node => {
            const rect = node.getBoundingClientRect();
            return [rect.x, rect.y, rect.width, rect.height, node.width, node.height, devicePixelRatio];
        });
        assert.deepEqual(canvas, [0, 0, width, height, width * dpr, height * dpr, dpr]);
        for (const { text, x, y } of frame.buttons) {
            assert.ok(x > 0 && x < 1 && y > 0 && y < 1, `Visible button center for ${text}: ${[x, y]}`);
        }
    };
    const button = async (text) => {
        const f = await wait((f, t) => f.buttons?.some(b => b.text.startsWith(t)), "button " + text, text);
        const b = f.buttons.find(b => b.text.startsWith(text));
        await click([b.x, b.y], text);
    };
    async function checkSavePreview(expectedProgress, expectedPlace, generation, screenshot) {
        const frame = await wait(f => f.save_preview?.progress?.includes(expectedProgress)
            && f.save_preview.readable, "readable save preview for " + expectedProgress);
        assert.match(frame.save_preview.place, expectedPlace);
        assert.equal(frame.save_preview.generation, String(generation));
        await layout(frame);
        await capture(screenshot);
    }
    const enter = () => page.keyboard.press("Enter", { delay: 35 });
    const ready = () => wait(f => f.input_ready && !f.locked, "exploration accepts input");
    async function walk(x, y, contact = false) {
        const origin = (await ready()).location;
        for (let segment = 0; segment < 140; segment++) {
            const frame = await ready();
            if (contact && frame.location !== origin) return;
            const path = pathTo(frame, [x, y]);
            if (!path.length) return;
            const key = path[0].key;
            let end = 1;
            while (end < path.length && path[end].key === key) end++;
            const goal = path[end - 1].point;
            const axis = key === "ArrowRight" || key === "ArrowLeft" ? 0 : 1;
            const positive = key === "ArrowRight" || key === "ArrowDown";
            checkpoint = "walk " + goal;
            // Use short taps at turns. An 8-megapixel software-rendered canvas
            // can delay delivery of a key release after a continuous hold.
            if (end <= 2 && !(contact && end === path.length)) {
                await page.keyboard.press(key, { delay: 66 });
                await delay(25);
                continue;
            }
            await page.keyboard.down(key);
            try {
                await page.waitForFunction(([axis, positive, goal, endContact]) => {
                    window.vslContractObserveMotion();
                    const [position, locked] = JSON.parse(window.vslContractMotion);
                    const p = position[axis];
                    return (endContact && locked) || (Number.isFinite(p)
                        && (positive ? p >= goal[axis] + 0.15 : p <= goal[axis] + 0.85));
                }, [axis, positive, goal, contact && end === path.length], { timeout: 30000 });
            } finally {
                await page.keyboard.up(key);
            }
            if (contact) {
                const arrived = await page.evaluate(observe);
                if (arrived.locked || arrived.location !== origin) return;
            }
        }
        assert.fail(`Cannot reach ${x},${y}`);
    }
    async function interact(id, x, y, keyboard = false) {
        await walk(x, y);
        let f = await ready();
        for (let nudge = 0; f.target !== id && nudge < 6; nudge++) {
            const target = f.placements[id]?.cell;
            assert.ok(target, "The projected interaction target exists: " + id);
            const [dx, dy] = target.map((n, axis) => n + 0.5 - f.state.location.position_cell[axis]);
            const key = Math.abs(dx) > Math.abs(dy)
                ? dx > 0 ? "ArrowRight" : "ArrowLeft"
                : dy > 0 ? "ArrowDown" : "ArrowUp";
            await page.keyboard.press(key, { delay: 90 });
            f = await ready();
        }
        assert.equal(f.target, id, "The player is within range of the interaction");
        if (keyboard) await enter();
        else await click(f.target_point, id);
        await wait(f => f.locked, "first input accepted for " + id);
    }
    let presentationRetries = 0;
    let openingCgChecked = false;
    let openingLayoutPending = checkLayout;
    async function prepareCgConfirmation(frame) {
        if (!frame.cg_playback) return;
        const cg01 = frame.event === "vs_s00_window";
        const waitWithoutSkipping = width === 1120 && dpr === 1;
        const current = await wait(f => f.cg_playback && f.locked, "protected CG owns input");
        if (cg01 && checkLayout) await capture("laboratory-cg01-input");
        if (current.cg_elapsed < 5) {
            await enter();
            assert.equal((await page.evaluate(observe)).step, current.step, "A short press does not advance the CG");
        }
        if (waitWithoutSkipping && cg01) {
            await wait(f => f.cg_phase === "receiver" && f.cg_receiver_light > 0.5,
                "CG01 shows a local receiver strike");
            await capture("laboratory-cg01-receiver");
        }
        if (waitWithoutSkipping && !cg01) {
            await wait(f => f.cg_phase === "reveal", "CG02 opens from the port toward the ship");
            await capture("harbor-cg02-reveal");
        }
        if (!waitWithoutSkipping) {
            const active = await wait(f => f.cg_can_confirm || f.buttons.some(b => b.text.includes("長押しでスキップ")),
                "CG skip becomes available or the CG finishes naturally");
            if (!active.cg_can_confirm) {
                const mouse = !cg01;
                if (mouse) {
                    const point = active.buttons.find(b => b.text.includes("長押しでスキップ"));
                    const canvas = await page.locator("canvas").boundingBox();
                    await page.mouse.move(canvas.x + canvas.width * point.x, canvas.y + canvas.height * point.y);
                    await page.mouse.down();
                } else {
                    await page.keyboard.down("s");
                }
                try {
                    await wait(f => f.cg_holding_skip, "Dedicated CG skip input is held");
                    const held = await wait(f => f.cg_holding_skip && f.cg_elapsed >= 10, "CG hold reaches the final image");
                    assert.equal(held.step, current.step, "Completion of a hold does not advance the event");
                    assert.equal(held.cg_can_confirm, false, "The skip control must be released");
                } finally {
                    if (mouse) await page.mouse.up();
                    else await page.keyboard.up("s");
                }
                record(`${frame.event} CG skip held with ${mouse ? "pointer" : "keyboard"}`);
            }
        }
        const final = await wait(f => f.cg_can_confirm && f.cg && f.locked, "CG allows a separate confirmation");
        assert.equal(final.step, current.step);
        assert.equal(final.cg_phase, cg01 ? "dark" : "plate");
        assert.equal(final.cg_receiver_light, 0);
        if (waitWithoutSkipping && !cg01) await capture("harbor-cg02-final");
        if (waitWithoutSkipping) record(`${frame.event} CG natural playback completed`);
    }

    async function finishEvent(node) {
        const presented = f => (f.input_ready && f.state.scenario_node_id === node)
            || f.cg || f.page >= 0 || f.battle || f.pose || f.retry_step
            || ["astera_emergency_lever_cut", "astera_sea_wall_falls"].includes(f.cue)
            || (f.return_shot && f.cue);
        let acknowledged;
        for (let advance = 0; advance < 35; advance++) {
            // A short cut may already be active on the frame that acknowledged the last page.
            const f = acknowledged && presented(acknowledged) ? acknowledged : await wait(presented, "step toward " + node);
            acknowledged = undefined;
            if (f.retry_step) {
                assert.equal(process.env.ASTERA_DEFEAT, "1");
                assert.equal(f.event, "vs_s02_bridge");
                assert.equal(++presentationRetries, 1);
                await capture("07-retry");
                await button("再試行");
                await wait(f => !f.retry_step, "presentation retry accepted");
            } else if (f.cue === "astera_emergency_lever_cut") {
                assert.equal(f.cut_visible, true);
                assert.equal(f.input_ready, false);
                assert.equal(f.state.scenario_node_id, "vs_s01_boat_seen");
                assert.notDeepEqual(cell(f), [19, 4], "The emergency travel is still staged during the cut");
                record("PASS E14 blackout before travel to the emergency lever");
                await wait(f => !f.cut_visible, "E14 clears the cut");
            } else if (f.return_shot && f.cue) {
                assert.equal(f.event, "vs_s03_return_bakery");
                assert.equal(f.location, "astera_backstreet", "E23 keeps the event at its original rollback point");
                assert.equal(f.staged_map, "astera_harbor");
                assert.equal(f.input_ready, false);
                if (f.return_shot === "astera_clinic_front_entrance") {
                    await wait(next => next.return_shot === f.return_shot && next.staged_feet[1] < 10,
                        "E23 Kai takes a step toward the entrance");
                    await capture("clinic-entrance");
                }
                await wait((next, shot) => next.return_shot !== shot, "E23 scene advances", f.return_shot);
            } else if (f.cue === "astera_sea_wall_falls") {
                assert.equal(f.rescue_shot, "sea_fall");
                assert.equal(f.input_ready, false);
                assert.equal(f.state.scenario_node_id, "vs_s03_bridge_closed", "Return access waits for the scene to finish");
                const fall = await wait(next => next.cue === "astera_sea_wall_falls" && next.effect_alpha > 0.2,
                    "E22 sea wall falls after the skiff leaves");
                assert.equal(fall.skiff_departure, 1);
                await capture("harbor-e22-sea-fall");
                await wait(next => next.cue !== "astera_sea_wall_falls", "E22 clears the effect");
            } else if (f.pose) {
                if (f.cue === "astera_cue_mina_throw") {
                    assert.equal(f.bridge_shot, "flight");
                    const flight = await wait(next => next.bridge_shot === "flight" && next.cue_remaining < 0.55,
                        "E19 tube in flight");
                    assert.equal(flight.harbor_illustrated, true, "The illustrated harbor remains visible during the throw");
                    await capture("harbor-e19-tube");
                }
                if (f.cue === "astera_cue_abduction_east") {
                    const abduction = await wait(f => f.pose && f.cue_remaining <= 0.71, "soldier carries Mina");
                    assert.equal(abduction.harbor_illustrated, true, "The illustrated harbor remains visible during the abduction");
                    await capture("07-abduction");
                }
                if (f.pose === "child_trapped") {
                    assert.equal(f.harbor_illustrated, true, "The illustrated harbor remains visible during the rescue");
                    await capture("08-rescue");
                }
                await wait(f => !f.pose, "pose cleanup");
            } else if (f.cg || f.page >= 0) {
                if (f.event === "vs_s06_test_empty_armor" || f.event === "vs_s06_lift_exterior_clasp") {
                    const stage = f.event === "vs_s06_test_empty_armor" ? "both" : "cut";
                    assert.equal(f.armor_demo, stage);
                    assert.equal(f.armor_above_dialogue, true, "The diagram leaves the dialogue readable");
                    assert.equal(f.audio_levels[1], 0, "The experiment remains visible with effects muted");
                    assert.equal(f.input_ready, false, "The diagram shares the dialogue input lock");
                    await capture("chapter-one-armor-" + stage);
                }
                if (f.event === "vs_s02_bridge") {
                    if (f.dialogue === "兵が黒い杭を打った。") assert.equal(f.bridge_shot, "stake");
                    if (f.dialogue === "橋板が音を立ててめくれる。") {
                        assert.equal(f.bridge_shot, "planks");
                        assert.equal(f.state.scenario_node_id, "vs_s02_beast_cleared");
                        await capture("harbor-e18-planks");
                    }
                    if (f.dialogue.startsWith("兵はミナを連れて")) assert.equal(f.bridge_shot, "departed");
                }
                if (f.return_shot === "toko_return") {
                    assert.equal(f.staged_map, "astera_harbor");
                    assert.equal(f.location, "astera_backstreet");
                    assert.equal(f.input_ready, false);
                    assert.deepEqual(f.staged_feet, [4.5, 9.5], "Kai clears the gate to meet Toko at the bakery");
                    await capture("clinic-bakery-return");
                }
                if (f.event === "vs_s03_clinic" && f.dialogue.startsWith("窓が白む頃")) {
                    const firstLight = await wait(next => next.world_tone === "f8dfd5", "E24 first light inside the clinic");
                    assert.equal(firstLight.clinic_illustrated, true);
                    assert.equal(firstLight.input_ready, false);
                    assert.equal(firstLight.state.scenario_node_id, "vs_s03_back_at_bakery");
                    await capture("clinic-first-light");
                }
                if (f.event === "vs_s03_dawn" && f.page === 0) {
                    const crew = await wait(next => next.event === "vs_s03_dawn" && next.harbor_illustrated,
                        "E24 crew against the illustrated harbor");
                    assert.deepEqual(crew.dawn_crew, [7, 10]);
                    assert.equal(crew.input_ready, false);
                    await capture("harbor-e24-crew");
                }
                if (f.event === "vs_s03_rescue_child") {
                    if (f.dialogue.startsWith("カイは小艇に足をかけようとした。")) assert.equal(f.rescue_shot, "skiff");
                    if (f.dialogue === "お兄ちゃん、足が抜けないよ") assert.equal(f.rescue_shot, "child_trapped");
                    if (f.dialogue.startsWith("地図筒を板の上に置く。")) assert.equal(f.rescue_shot, "prepare_tool");
                    if (f.dialogue.startsWith("大通りは瓦礫で通れない。")) {
                        assert.equal(f.rescue_shot, "return_hold");
                        await capture("harbor-e22-rubble");
                    }
                }
                if (f.cg) await capture(f.event === "vs_s00_window" ? "02-cg01" : "05-cg02");
                if (openingLayoutPending && f.cg && !openingCgChecked) {
                    await layout(f);
                    openingCgChecked = true;
                }
                if (openingLayoutPending && f.page >= 0 && f.dialogue && !screens.has("04-dialogue")) {
                    await layout(f);
                    await capture("04-dialogue");
                }
                if (f.portrait) await capture("04-d2-companion");
                if (f.dialogue === "ミナお姉ちゃん！") await capture("06-d2-npc");
                if (f.event === "vs_s02_black_beast") {
                    const liftPage = f.dialogue.startsWith("昇降機は上げた。");
                    assert.equal(f.lift_shot, liftPage && f.page >= 0, "E17 frames the lift only on the worker's page");
                    if (f.lift_shot) {
                        assert.equal(f.input_ready, false);
                        assert.deepEqual(f.minimap, {});
                        await capture("harbor-e17-lift");
                    }
                }
                if (f.cg) await prepareCgConfirmation(f);
                await enter();
                acknowledged = await wait((f, [index, page, event]) => f.event !== event || f.step !== index || f.page !== page,
                    "presentation acknowledges advance", [f.step, f.page, f.event]);
            } else {
                return f;
            }
        }
        assert.fail("Too many presentation pages toward " + node);
    }
    async function sayAt(target, x, y, node, keyboard = false) {
        await interact(target, x, y, keyboard);
        return finishEvent(node);
    }
    async function nextTurn(previous, action) {
        return wait((f, previous) => f.battle_request && f.battle_request !== previous
            || f.buttons?.some(b => ["再戦", "つづける"].includes(b.text)), "battle acknowledges " + action, previous);
    }
    function checkBattleGuide(frame, text) {
        const { BattleGuide: guide, CommandAvailability: reasons, BattleInputHelp: help } = frame.battle_feedback;
        assert.equal(guide?.text, text);
        assert.match(reasons.text, /逃走：逃走不可/);
        assert.match(help.text, /Esc/);
        for (const label of [guide, reasons, help]) {
            assert.ok(label.width >= label.minimum_width && label.lines === label.visible_lines, label.text);
        }
        assert.ok(guide.left >= 0 && guide.right <= reasons.left && reasons.right <= help.left && help.right <= width,
            "The guide clears the unavailable commands and the keyboard help");
    }
    const openingGuide = "強攻撃には防御。『アーツ』の照準・工具斬りで異界場を崩せる。";
    async function win() {
        let bandage = true;
        let firstArt = true;
        for (let turn = 0; turn < 8; turn++) {
            const frame = await wait(f => f.buttons?.some(b => ["アーツ", "再戦", "つづける"].includes(b.text)),
                "battle command or result");
            if (frame.buttons.some(b => b.text === "つづける")) return;
            assert.ok(frame.battle_request, `Unexpected defeat before victory: Kai ${frame.battle_hp}, beast ${frame.beast_hp}`);
            record(`battle command ${frame.battle_request} Kai HP=${frame.battle_hp} beast HP=${frame.beast_hp}`);
            if (turn === 0) {
                checkBattleGuide(frame, openingGuide);
                await capture("09-bt3");
                await button("アーツ");
                await button("ルクス照準・工具斬り");
                await page.keyboard.press("Escape");
                await wait(f => !f.battle_feedback.BattleGuide && f.buttons.some(b => b.text.includes("工具斬り")),
                    "Escape returns to the art list");
                await page.keyboard.press("Escape");
                const resumed = await wait(f => f.battle_feedback.BattleGuide, "Escape restores the guide");
                checkBattleGuide(resumed, openingGuide);
            }
            if (bandage && frame.battle_hp <= 35 && frame.beast_hp > 28) {
                await button("アイテム");
                await button("応急包帯");
                await button("カイ");
                bandage = false;
                await nextTurn(frame.battle_request, "bandage");
            } else {
                await button("アーツ");
                await wait(f => !f.battle_feedback.BattleGuide && f.buttons.some(b => b.text.includes("工具斬り")),
                    "the art submenu replaces the guide");
                await button("ルクス照準・工具斬り");
                await wait(f => !f.battle_feedback.BattleGuide && f.buttons.some(b => b.text.startsWith("黒い獣  /")),
                    "the target picker takes precedence over the guide");
                await button("黒い獣  /");
                const after = await nextTurn(frame.battle_request, "aimed cut");
                if (firstArt) {
                    const brokenGuide = "法則ブレイク中。黒い獣の強攻撃が止まっている。";
                    const broken = after.battle_feedback.BattleGuide?.text === brokenGuide ? after
                        : await wait(f => f.battle_feedback.BattleGuide?.text === brokenGuide, "Law Break guide");
                    checkBattleGuide(broken, brokenGuide);
                    await capture("09-law-break-guide");
                    firstArt = false;
                }
            }
        }
        assert.fail("Battle did not reach victory");
    }
    async function defeat() {
        for (let i = 0; i < 8; i++) {
            const f = await wait(f => f.buttons?.some(b => ["防御", "再戦"].includes(b.text)), "guard or defeat");
            if (f.buttons.some(b => b.text === "再戦")) {
                assert.equal(f.battle_feedback.BattleGuide, undefined);
                return;
            }
            if (i === 0) checkBattleGuide(f, openingGuide);
            await button("防御");
            await nextTurn(f.battle_request, "guard");
        }
        assert.fail("Guard-only play did not reach defeat");
    }
    async function winChapterBoss(core, part, targetPart) {
        for (let turn = 0; turn < 24; turn++) {
            const frame = await wait(f => f.buttons?.some(b => b.text === "つづける" || b.text === "再戦")
                || (f.battle_request && f.buttons?.some(b => b.text === "攻撃")), "Chapter 1 command or result");
            if (frame.buttons.some(b => b.text === "つづける")) {
                assert.equal(frame.battle_units[part]?.hp === 0, targetPart, "The chosen strategy reaches victory");
                await button("つづける");
                return;
            }
            assert.ok(frame.battle_request, "Chapter 1 party reaches victory");
            const units = frame.battle_units;
            const kai = units.astera_kai;
            const actor = frame.battle_actor;
            const target = targetPart && units[part].hp > 0 ? units[part] : units[core];
            if (actor === "eden_rina" && units[actor].ap >= 3 && kai.hp > 0 && kai.hp <= 26) {
                await button("アーツ");
                await button("ミュー・応急処置");
                await button("カイ  /");
            } else {
                const art = actor === "novapolis_gald" ? "バルト・救助用打撃"
                    : actor === "astera_kai" ? "ルクス照準・工具斬り" : null;
                if (art && units[actor].ap >= 3) {
                    await button("アーツ");
                    await button(art);
                } else {
                    await button("攻撃");
                }
                await button(target.name + "  /");
            }
            await nextTurn(frame.battle_request, target.name);
        }
        assert.fail("Chapter 1 battle did not reach victory");
    }

    async function retryCaptainAfterDefeat(entry) {
        for (let turn = 0; turn < 40; turn++) {
            const frame = await wait(f => f.buttons.some(b => b.text === "再戦")
                || (f.battle_request && f.buttons.some(b => b.text === "防御")), "B01 guard or defeat");
            if (frame.buttons.some(b => b.text === "再戦")) {
                const { RecoveryDirections: directions, RecoveryInputHelp: help } = frame.battle_feedback;
                assert.match(directions.text, /戦闘開始時.*\n.*保存地点/);
                assert.match(help.text, /Enter 決定/);
                assert.equal(directions.lines, directions.visible_lines);
                assert.equal(frame.focused_control, "Exit_retry");
                await capture("chapter-one-b01-defeat");
                await page.keyboard.press("ArrowRight");
                await wait(f => f.focused_control === "Exit_load_checkpoint", "keyboard selects B01 checkpoint");
                await page.keyboard.press("ArrowLeft");
                await wait(f => f.focused_control === "Exit_retry", "keyboard returns to B01 retry");
                await enter();
                const retry = await wait(f => f.battle_attempt === 2 && f.battle_request, "B01 retry commands");
                assert.equal(retry.battle_actor, entry.battle_actor);
                assert.deepEqual(retry.battle_units, entry.battle_units);
                assert.deepEqual(retry.state.growth, entry.state.growth);
                assert.deepEqual(retry.state.claimed_reward_ids, entry.state.claimed_reward_ids);
                await capture("chapter-one-b01-retry");
                record("PASS B01 defeat and retry restore the start of combat");
                return;
            }
            await button("防御");
            await nextTurn(frame.battle_request, "B01 guard");
        }
        assert.fail("B01 guard-only play did not reach defeat");
    }

    async function playChapterBattles() {
        let sectionStarted = performance.now();
        const measure = (name) => {
            const now = performance.now();
            segmentTimes[name] = (now - sectionStarted) / 1000;
            sectionStarted = now;
        };
        await sayAt("workwear_rack", 7, 8, "vs_s04_m01_pending");
        await button("メニュー");
        await button("装備");
        await button("防具");
        await button("軽作業服");
        const preview = await wait(f => f.buttons.some(b => b.text === "選んだ品を装備"), "workwear preview and apply");
        await layout(preview);
        await capture("chapter-one-equipment");
        await button("選んだ品を装備");
        await wait(f => f.state.growth.members.astera_kai.equipment_slots.armor === "eden_light_workwear_01",
            "light workwear commits through the menu");
        await button("メニューへ戻る");
        await button("戻る");
        await ready();
        await interact("pressure_gate", 7, 5);
        await finishEvent("vs_s04_m01_cleared");
        const m01 = await wait(f => f.battle_request && f.buttons.some(b => b.text === "攻撃"), "M01 battle");
        assert.deepEqual(m01.chapter_art, { kai: true, lux: true, rina: false, quay: false });
        await capture("chapter-one-m01");
        await winChapterBoss("iron_beast", "feed_pipe", true);
        await wait(f => f.input_ready && f.state.scenario_node_id === "vs_s04_m01_cleared", "M01 commits its victory");
        measure("S04_after_M01_reload");
        await sayAt("pressure_gate", 7, 5, "vs_s05_at_fire_door");
        await sayAt("fire_door", 13, 5, "vs_s05_underfloor_ready");
        await sayAt("underfloor_hatch", 11, 6, "vs_s05_at_release_wheel");
        await sayAt("release_wheel", 16, 7, "vs_s05_fire_door_open");
        await sayAt("evacuee_register", 16, 5, "vs_s05_evacuees_clear");
        await sayAt("return_ladder", 16, 2, "vs_s05_ledger_ready");
        await sayAt("ines_ledger", 4, 4, "vs_s05_ledger_read");
        await sayAt("capital_exit", 12, 5, "vs_s06_clinic_arrived");
        measure("S05");
        await sayAt("prisoner_bed", 4, 5, "vs_s06_test_armor_ready");
        await sayAt("empty_armor", 10, 5, "vs_s06_clasp_identified");
        await sayAt("external_clasp", 11, 7, "vs_s06_exterior_stopped");
        assert.ok(screens.has("chapter-one-armor-both") && screens.has("chapter-one-armor-cut"));
        assert.equal((await ready()).armor_demo, "", "The experiment closes before walking resumes");
        record("PASS muted armor experiment shows both states and clears before exploration");
        await sayAt("prisoner_bed", 4, 5, "vs_s06_prisoner_treated");
        await sayAt("corridor_radio", 13, 7, "vs_s06_seawall_report");
        await sayAt("seawall_exit", 12, 5, "vs_s07_seawall_arrived");
        measure("S06");
        await sayAt("pile_driver", 11, 4, "vs_s07_b01_pending");
        await wait(f => f.auto?.reason === "saved" && !f.locked, "B01 approach autosave");
        const beforeCaptain = JSON.parse((await readSlot("auto")).primary);
        assert.equal(beforeCaptain.checkpoint_id, "novapolis_captain_approach");
        assert.equal(beforeCaptain.scenario_node_id, "vs_s07_b01_pending");
        assert.equal(beforeCaptain.generation, 9);
        await button("メニュー");
        await button("ロード");
        await checkSavePreview("隊長に挑む", /ノヴァポリス・北の防潮堤/, 9, "chapter-one-b01-resume");
        await page.keyboard.press("Escape");
        await wait(f => f.buttons.some(b => b.text === "ロード"), "back to the exploration menu");
        await page.keyboard.press("Escape");
        await ready();
        await interact("pile_driver", 11, 4);
        const b01 = await wait(f => f.battle_request && f.buttons.some(b => b.text === "攻撃"), "B01 battle");
        assert.deepEqual(b01.chapter_art, { kai: true, lux: true, rina: false, quay: false });
        const driver = b01.battle_units.pile_driver;
        assert.ok(b01.driver_caption.text.endsWith(`${driver.hp}/${driver.max_hp}`));
        assert.ok(b01.driver_caption.text_width + 8 <= b01.driver_caption.width, "The complete B01 HP fits below the sprite");
        await capture("chapter-one-b01");
        if (process.env.ASTERA_DEFEAT === "1") {
            const start = performance.now();
            await retryCaptainAfterDefeat(b01);
            const elapsed = performance.now() - start;
            segmentTimes.B01_retry_check = elapsed / 1000;
            sectionStarted += elapsed;
        }
        await winChapterBoss("pile_driver", "outer_clasp", false);
        await wait(f => f.input_ready && f.state.scenario_node_id === "vs_s07_b01_cleared", "B01 commits its victory");
        await sayAt("tracking_console", 15, 7, "vs_s07_departure_ready");
        await sayAt("family_line", 16, 7, "vs_s07_complete");
        const saved = await wait(f => f.input_ready && f.auto?.reason === "saved"
            && f.autosave_notice.text === "オートセーブ完了", "Chapter 1 ending autosave notice");
        assert.equal(saved.autosave_notice.clear, true);
        await capture("chapter-one-autosave-complete");
        measure("S07");
        const slot = JSON.parse((await readSlot("auto")).primary);
        assert.equal(slot.checkpoint_id, "novapolis_departure");
        assert.equal(slot.generation, 11);
        assert.deepEqual(slot.growth.roster, ["astera_kai", "eden_rina", "novapolis_gald"]);
        for (const reward of ["fixed:astera_quay_beast", "fixed:eden_iron_battle",
            "fixed:novapolis_captain_battle", "eden_workwear_supplies"]) {
            assert.ok(slot.claimed_reward_ids.includes(reward), reward);
        }
        await page.reload();
        await button("つづきから");
        await button("オートセーブ");
        await checkSavePreview("第1章「二つの鐘」終了", /ノヴァポリス・北の防潮堤/, 11, "chapter-one-ending-resume");
        await button("ロードする");
        const ending = await wait(f => f.input_ready && f.state.scenario_node_id === "vs_s07_complete",
            "Chapter 1 ending resumes");
        assert.deepEqual(ending.state.growth.roster, slot.growth.roster);
        await capture("chapter-one-ending");
        record("PASS Chapter 1 equipment, M01, B01, chapter ending and checkpoint restore");
    }
    async function readSlot(slot) {
        return page.evaluate(slot => new Promise(resolve => window.theLastWorldVslSave.request(
            "read", slot, null, null, value => resolve(JSON.parse(value).pair))), slot);
    }
    const begin = performance.now();
    const segmentTimes = {};
    try {
        if (chapterBattles) {
            await page.addInitScript(() => { window.vslAsteraChapter = true; window.vslContractSeed = 17; });
        }
        if (process.env.ASTERA_DEFEAT === "1") {
            await page.addInitScript(() => { window.vslAsteraRetry = true; });
        }
        await page.goto(origin + "/?mode=vsl");
        await page.bringToFront();
        const title = await wait(f => f.buttons?.some(b => b.text === "はじめから"), "T3 title");
        assert.equal(Math.round(title.ui_width), width);
        if (checkLayout) await layout(title);
        await capture("01-t3");
        if (chapterBattles) {
            await button("設定");
            await button("BGMを下げる");
            await wait(f => f.audio_levels[0] === 90, "BGM changes on mouse input");
            await button("効果音を下げる");
            await wait(f => f.audio_levels[1] === 90, "effect volume changes on mouse input");
            for (let level = 80; level >= 0; level -= 10) {
                await enter();
                await wait((f, value) => f.audio_levels[1] === value, "effect volume " + level, level);
            }
            const quiet = await wait(f => f.audio_levels[0] === 90 && f.audio_levels[1] === 0, "sound settings take effect");
            await layout(quiet);
            await capture("chapter-one-volume-settings");
            await button("戻る");
            await page.reload();
            const reopened = await wait(f => f.buttons?.some(b => b.text === "はじめから"), "title after reloading settings");
            assert.deepEqual(reopened.audio_levels, [90, 0]);
            assert.equal(reopened.location, "");
            record("PASS independent audio settings persist on browser reload");
        }
        await button("はじめから");
        const firstPage = await wait(f => f.opening_page === 0 && f.buttons.some(b => b.text.startsWith("次へ")), "N01 starts");
        assert.match(firstPage.dialogue, /^地球から、月へ。/);
        assert.equal(firstPage.input_ready, false);
        assert.equal(firstPage.world_visible, false);
        await capture("laboratory-n01-earth-moon");
        await enter();
        const secondPage = await wait(f => f.opening_page === 1 && f.opening_projection, "N01 Lux projection");
        assert.match(secondPage.dialogue, /リンクスと呼ばれる相棒AI/);
        await capture("laboratory-n01-lux");
        await button("次へ");
        const finalPage = await wait(f => f.opening_page === 2, "N01 Astera subtitle");
        assert.match(finalPage.dialogue, /^地球の海沿いの町、アステラ。/);
        assert.equal(finalPage.world_visible, false);
        await button("閉じる");
        const laboratory = await ready();
        assert.equal(laboratory.opening_page, -1);
        assert.equal(laboratory.placements.fogged_window?.asset_id, "astera_opening_fogged_window");
        assert.equal(laboratory.collision[5][11], true);
        assert.deepEqual(laboratory.minimap.goals, [[3, 2]]);
        assert.equal(laboratory.minimap.clear_of_lab_door, true, "The closed door clears the upper-right HUD");
        assert.deepEqual(laboratory.hud_context, { text: "方向キー　移動", is_clear: true });
        await capture("laboratory-opening");
        await page.keyboard.down("Tab");
        const details = await wait(f => f.buttons.some(b => b.text === "閉じる"), "exploration details via Tab");
        await layout(details);
        assert.deepEqual(details.minimap, {});
        assert.deepEqual(details.hud_context, {}, "The exploration hint is hidden behind details");
        assert.equal(details.input_ready, false);
        assert.deepEqual(details.state, laboratory.state, "opening the details preserves the current run");
        await capture("laboratory-exploration-details");
        await page.keyboard.up("Tab");
        await page.keyboard.press("Escape");
        assert.deepEqual((await ready()).state, laboratory.state, "returning to H2 leaves the position and story unchanged");
        await page.keyboard.press("Tab");
        await button("閉じる");
        await ready();
        const labLocked = await sayAt("fogged_window", 3, 3, "vs_s00_window_seen");
        assert.deepEqual(labLocked.minimap.goals, [[11, 5]]);
        const labOpened = await sayAt("lab_door", 11, 6, "vs_s00_exit_ready");
        assert.equal(labOpened.collision[5][11], false);
        assert.deepEqual(labOpened.minimap.goals, [[11, 5]]);
        assert.equal(labOpened.minimap.clear_of_lab_door, true, "The open door clears the upper-right HUD");
        assert.notEqual(labOpened.hud_context.text, "方向キー　移動", "The first-move hint expires");
        assert.equal(await page.evaluate(() => localStorage.getItem("the-last-world-vsl-first-move-hint")), "1");
        await capture("laboratory-door-open");
        await walk(11, 5, true);
        const morning = await finishEvent("vs_s01_morning");
        assert.equal(morning.minimap.map, "astera_harbor");
        assert.deepEqual(morning.minimap.goals, [[4, 8]]);
        segmentTimes.S00 = (performance.now() - begin) / 1000;
        await capture("03-h2-harbor");
        const bakerySeen = await sayAt("bakery", 4, 9, "vs_s01_bakery_seen");
        assert.deepEqual(bakerySeen.minimap.goals, [[8, 8]]);
        if (checkLayout) {
            assert.ok(openingCgChecked && screens.has("04-dialogue"), "CG and dialogue were checked");
            const harbor = await ready();
            assert.equal(harbor.location, "astera_harbor");
            await layout(harbor);
            await button("メニュー");
            const menu = await wait(f => f.buttons?.some(b => b.text === "ロード"), "save/load menu");
            await layout(menu);
            await capture("05-menu");
            await page.keyboard.press("ArrowRight", { delay: 200 });
            assert.deepEqual((await page.evaluate(observe)).state.location, harbor.state.location,
                "The modal blocks field movement");
            await page.keyboard.press("Escape");
            await ready();
            openingLayoutPending = false;
            record("PASS Astera title, CG, dialogue, harbor and menu layout and input");
        }
        if (smoke) {
            assert.deepEqual(errors, []);
            return;
        }
        await sayAt("mina", 8, 9, "vs_s01_mina_met");
        const outbound = await sayAt("bakery_alley", 2, 10, "vs_s01_in_alley");
        assert.equal(outbound.location, "astera_backstreet");
        assert.deepEqual(cell(outbound), [2, 7]);
        assert.deepEqual(outbound.minimap, {}, "The first passage does not disclose the undiscovered exit");
        await capture("backstreet-west-entry");
        await sayAt("east_exit", 16, 3, "vs_s01_upper_lane", true);
        await sayAt("white_lever", 19, 4, "vs_s01_lights_on");
        await sayAt("keeper_terminal", 21, 4, "vs_s01_lighthouse_seen");
        await sayAt("boat_view", 21, 15, "vs_s01_boat_seen");
        segmentTimes.S01 = (performance.now() - begin) / 1000 - segmentTimes.S00;
        const emergency = await sayAt("seaward_view", 24, 15, "vs_s02_ship_seen");
        assert.deepEqual(cell(emergency), [19, 4], "E14 uses the existing emergency lever landing");
        assert.equal(emergency.cut_visible, false);
        assert.ok(log.some(line => line.startsWith("PASS E14")), "E14 displays the cut before travel");
        await sayAt("white_lever", 19, 4, "vs_s02_lights_cut");
        await sayAt("port_worker", 11, 11, started);
        await wait(f => f.auto?.reason === "saved", "evacuation autosave");
        await interact("astera_quay_beast", 17, 11);
        await finishEvent("vs_s02_beast_cleared");
        let explicitRestarts = 0;
        if (process.env.ASTERA_DEFEAT === "1") {
            await defeat();
            await capture("10-defeat");
            await button("再戦");
            await wait(f => f.battle_attempt === 2, "retry mounts attempt 2");
            await defeat();
            await button("保存地点");
            const recovered = await wait(f => f.input_ready && f.state.scenario_node_id === "vs_s02_evacuated", "load recovery");
            assert.deepEqual(recovered.state.claimed_reward_ids, {});
            assert.deepEqual(cell(recovered), [10, 12]);
            assert.deepEqual(recovered.minimap.goals, [[17, 11]], "Checkpoint recovery restores the current cart encounter");
            await interact("astera_quay_beast", 17, 11);
            await finishEvent("vs_s02_beast_cleared");
            explicitRestarts = 1;
        }
        await win();
        await wait(f => f.buttons?.every(b => b.text !== "成長演出をスキップ"), "growth animation reaches final values");
        await capture("11-r1-r2");
        await button("つづける");
        const cleared = await finishEvent("vs_s02_beast_cleared");
        assert.equal(cleared.lift_shot, false);
        assert.ok(screens.has("harbor-e17-lift"), "The worker's lift shot was rendered");
        assert.equal(cleared.state.encounter_serial, 1 + explicitRestarts);
        assert.equal(cleared.state.growth.members.astera_kai.exp, 20);
        assert.equal(Object.keys(cleared.state.growth.equipment_instances).length, 1);
        assert.deepEqual(Object.keys(cleared.state.claimed_reward_ids), ["fixed:astera_quay_beast"]);
        await walk(26, 12, true);
        const broken = await finishEvent("vs_s03_bridge_closed");
        assert.ok(screens.has("harbor-e18-planks") && screens.has("harbor-e19-tube"), "The bridge and tube shots played");
        assert.equal(broken.bridge_shot, "", "The bridge returns to the committed projection");
        assert.deepEqual(broken.state.location.position_cell, [26.5, 12.5]);
        assert.equal(broken.target, "child_trapped", "The child is selectable immediately after the cut");
        assert.deepEqual(broken.minimap.goals, [[27, 12]], "The rescue remains the current objective until its commit");
        assert.deepEqual(broken.minimap.exits, [], "The return exit stays hidden before the rescue");
        assert.equal(presentationRetries, process.env.ASTERA_DEFEAT === "1" ? 1 : 0);
        segmentTimes.S02 = (performance.now() - begin) / 1000 - segmentTimes.S00 - segmentTimes.S01;
        await click(broken.target_point, "child_trapped");
        const rescued = await finishEvent("vs_s03_child_rescued");
        assert.ok(screens.has("harbor-e22-sea-fall"), "The sea wall cut played on the route");
        assert.equal(rescued.rescue_shot, "", "Rescue staging clears before the HUD returns");
        assert.equal(rescued.minimap.status, "ready", "The committed rescue mounts the return map");
        assert.equal(rescued.minimap.guide, "帰路の木戸へ進む");
        assert.deepEqual(rescued.minimap.markers, ["blocked", "exit"]);
        assert.equal(rescued.minimap.within_hud, true);
        assert.equal(rescued.minimap.objective_visible, false);
        await capture("backstreet-harbor-approach-minimap");
        await click(rescued.minimap.center, "ミニマップ");
        const afterMapClick = await ready();
        assert.deepEqual(afterMapClick.state.location, rescued.state.location, "The map is display-only");
        await button("メニュー");
        const menuFrame = await wait(f => f.buttons.some(b => b.text === "ロード"), "menu covers the minimap");
        assert.deepEqual(menuFrame.minimap, {});
        await page.keyboard.press("Escape");
        const returnedToField = await ready();
        assert.equal(returnedToField.minimap.guide, rescued.minimap.guide);
        const inbound = await sayAt("upper_alley", 14, 9, "vs_s03_in_alley");
        assert.equal(inbound.location, "astera_backstreet");
        assert.deepEqual(cell(inbound), [16, 5]);
        assert.equal(inbound.minimap.map, inbound.location, "The alley projection replaces the harbor view");
        assert.equal(inbound.minimap.guide, "西の木戸へ進む");
        assert.deepEqual(inbound.minimap.exits, [["in", "closed", false], ["out", "open", true]]);
        assert.equal(inbound.minimap.within_hud, true);
        assert.equal(inbound.minimap.clear_of_actor, true, "The east arrival sprite clears the right-hand HUD");
        await capture("backstreet-east-entry");
        const clinic = await sayAt("west_exit", 1, 7, "vs_s03_back_at_bakery");
        assert.ok(screens.has("clinic-bakery-return") && screens.has("clinic-entrance"),
            "The bakery dialogue and the exterior entrance both precede the clinic arrival");
        assert.equal(clinic.return_shot, "", "The transient harbor view leaves the scene on commit");
        assert.equal(clinic.location, "astera_clinic");
        assert.deepEqual(cell(clinic), [5, 5]);
        assert.equal(clinic.minimap.map, clinic.location);
        assert.deepEqual(clinic.minimap.markers, ["goal"], "Only the reachable clinic interaction remains");
        assert.deepEqual(clinic.minimap.exits, []);
        assert.equal(clinic.minimap.within_hud, true);
        await wait(f => f.location === "astera_clinic" && f.target === "yui"
            && f.clinic_illustrated && f.world_tone === "a4b2d5", "Yui is selectable in the illustrated clinic at night");
        await capture("clinic-arrival");
        const dawn = await sayAt("yui", 5, 5, "vs_s03_dawn_ready");
        assert.equal(dawn.location, "astera_harbor");
        assert.ok(screens.has("clinic-first-light"), "Dawn follows the first light inside the clinic");
        assert.deepEqual(cell(dawn), [5, 10]);
        assert.equal(dawn.minimap.map, "astera_harbor");
        assert.deepEqual(dawn.minimap.goals, [[5, 10]], "The harbor rendezvous replaces the clinic objective");
        await wait(f => f.harbor_illustrated && f.world_tone === "f8dfd5", "The illustrated harbor remains visible at dawn");
        await capture("harbor-e24-dawn");
        const done = await sayAt("dawn", 5, 10, complete);
        assert.ok(screens.has("harbor-e24-crew"));
        assert.deepEqual(done.dawn_crew, [], "The scene-only crew placement clears on commit");
        segmentTimes.S03 = (performance.now() - begin) / 1000 - segmentTimes.S00 - segmentTimes.S01 - segmentTimes.S02;
        assert.equal(Object.keys(done.state.completed_event_ids).length, 20);
        assert.deepEqual(done.state.claimed_reward_ids, cleared.state.claimed_reward_ids);
        await capture("12-dawn");
        const savedDawn = await wait(f => f.auto?.reason === "saved"
            && f.autosave_notice.text === "オートセーブ完了", "dawn autosave notice");
        assert.equal(savedDawn.autosave_notice.clear, true);
        await button("メニュー");
        await button("セーブ");
        const saveScreen = await wait(f => f.buttons.some(b => b.text === "保存する"), "manual save screen");
        assert.deepEqual(saveScreen.autosave_notice, {}, "Navigation hides the exploration save notice");
        await button("保存する");
        await wait(f => f.status.includes("保存完了"), "manual save confirmed");
        await capture("13-save");
        // Resume the autosave last so this run can advance it. A cold manual
        // load deliberately protects a separate pre-existing autosave.
        for (const slot of ["manual", "auto"]) {
            const pair = await readSlot(slot);
            const envelope = JSON.parse(pair.primary);
            assert.equal(envelope.scenario_node_id, complete);
            assert.equal(envelope.generation, slot === "auto" ? 2 : 1);
            assert.deepEqual(envelope.claimed_reward_ids, ["fixed:astera_quay_beast"]);
            await page.reload();
            await button("つづきから");
            await button(slot === "auto" ? "オートセーブ" : "01");
            await button("ロードする");
            const restored = await wait((f, node) => f.input_ready && f.state.scenario_node_id === node
                && f.harbor_illustrated && f.world_tone === "f8dfd5", "restart at dawn via " + slot, complete);
            assert.equal(restored.opening_page, -1);
            assert.notEqual(restored.hud_context.text, "方向キー　移動", "Loading a save does not repeat the opening hint");
            assert.equal(restored.minimap.guide, "南西の丘道から観測所へ", "Both dawn saves guide toward Chapter 1");
            assert.deepEqual(restored.minimap.exits, [["out", "open", true]]);
            assert.deepEqual(restored.minimap.markers, ["exit"], "Dawn reveals the hill road and removes the rescue guide");
            assert.deepEqual(restored.state.growth, done.state.growth);
            assert.deepEqual(restored.state.claimed_reward_ids, done.state.claimed_reward_ids);
            assert.equal(restored.auto.status, slot === "auto" ? "enabled" : "protected");
            assert.deepEqual(restored.autosave_notice,
                slot === "auto" ? {} : { text: "オートセーブ枠は保護中", clear: true });
        }
        const chapter = await sayAt("hill_route", 3, 11, "vs_s04_eden_arrived");
        assert.equal(chapter.location, "eden_observatory");
        assert.deepEqual(chapter.minimap.goals, [[4, 5]], "The recording scene starts at the observatory bench");
        await capture("chapter-one-observatory");
        await sayAt("research_bench", 4, 6, "vs_s04_recording_ready");
        const reviewed = await sayAt("recording_console", 10, 5, "vs_s04_descent_ready");
        assert.equal(reviewed.collision[2][7], false, "Reviewing the recording opens the descent");
        const water = await sayAt("underground_hatch", 7, 3, "vs_s04_waterworks_entered");
        assert.equal(water.location, "eden_waterworks");
        assert.deepEqual(water.minimap.goals, [[8, 5]]);
        await capture("chapter-one-waterworks");
        const approach = await sayAt("pressure_gate", 7, 5, "vs_s04_m01_pending");
        assert.equal(approach.collision[5][8], true, "The M01 gate is still closed at the checkpoint");
        assert.deepEqual(approach.state.claimed_reward_ids, done.state.claimed_reward_ids);
        await wait(f => f.auto?.reason === "saved" && !f.locked, "Chapter 1 saves at the M01 approach");
        const preBattle = JSON.parse((await readSlot("auto")).primary);
        assert.equal(preBattle.scenario_node_id, "vs_s04_m01_pending");
        assert.equal(preBattle.checkpoint_id, "eden_iron_approach");
        assert.equal(preBattle.generation, 5);
        await page.reload();
        await button("つづきから");
        await button("オートセーブ");
        await checkSavePreview("鉄の獣に挑む", /地下送水路/, 5, "chapter-one-m01-resume");
        await button("ロードする");
        const resumedChapter = await wait(f => f.input_ready && f.state.scenario_node_id === "vs_s04_m01_pending",
            "resume Chapter 1 before M01");
        assert.deepEqual(cell(resumedChapter), [7, 5]);
        assert.equal(resumedChapter.opening_page, -1);
        assert.equal(resumedChapter.collision[5][8], true);
        record("PASS Chapter 1 entry, observatory, waterworks and M01 checkpoint restore");
        if (chapterBattles) await playChapterBattles();
        assert.deepEqual(errors, []);
        record("PASS scripted input only " + JSON.stringify(segmentTimes));
    } catch (error) {
        await capture("failure").catch(() => {});
        const frame = await page.evaluate(observe).catch(() => ({}));
        record(`FAIL ${checkpoint}: ${JSON.stringify({ scene: frame.scene, target: frame.target, position: frame.state?.location,
            event: frame.event, page: frame.page, buttons: frame.buttons, auto: frame.auto,
            audio_levels: frame.audio_levels, errors })}`);
        throw error;
    } finally {
        await writeFile(join(out, "run.log"), log.join("\n") + "\n");
        await context.close();
    }
}

await new Promise(resolve => server.listen(0, "127.0.0.1", resolve));
let browser;
try {
    browser = await chromium.launch({
        executablePath: process.env.BROWSER_EXECUTABLE || undefined,
        args: ["--enable-unsafe-swiftshader", "--no-sandbox"],
    });
    const selection = process.env.ASTERA_VIEWPORT;
    const variants = matrix.filter(parts => !selection || parts.join("x") === selection);
    assert.ok(variants.length, "Unknown ASTERA_VIEWPORT");
    const origin = `http://127.0.0.1:${server.address().port}`;
    for (const entry of variants) {
        if (battleLayoutOnly) {
            const [width, height, dpr] = entry;
            await verifyBattleLayout(browser, origin, { width, height, dpr },
                join(build, "astera-browser", `${width}x${height}-dpr${dpr}`, "battle-layout"));
        } else {
            await play(browser, origin, entry);
        }
    }
} finally {
    await browser?.close();
    server.close();
}
