import assert from "node:assert/strict";
import { createServer } from "node:http";
import { mkdir, readFile, writeFile } from "node:fs/promises";
import { extname, join } from "node:path";
import { setTimeout as delay } from "node:timers/promises";
import { fileURLToPath } from "node:url";
import { chromium } from "playwright";

const build = fileURLToPath(new URL("../../build/", import.meta.url));
const evidence = join(build, "vsl-browser");
const launches = { release: "web", verification: "vsl-web", alternate: "vsl-web" };
const types = {
    ".html": "text/html", ".js": "text/javascript", ".wasm": "application/wasm",
    ".pck": "application/octet-stream", ".png": "image/png",
};
const server = createServer(async (request, response) => {
    const match = /^\/(release|verification|alternate)\/([\w.-]*)$/.exec(
        new URL(request.url, "http://127.0.0.1").pathname);
    const file = match?.[2] || "index.html";
    const type = types[extname(file)];
    if (match && type) {
        try {
            const content = await readFile(join(build, launches[match[1]], file));
            response.writeHead(200, { "Content-Type": type });
            response.end(content);
            return;
        } catch (error) {
            console.error(request.url, error.message);
        }
    }
    response.writeHead(404).end();
});

const empty = { primary: null, backup: null };
const vsl = "?mode=vsl";
const route = "/verification/";
const launchScene = "res://scenes/vsl/exploration.tscn";
const events = [];
const openPages = [];
let step = "boot";
let browser;

function log(message) {
    console.log(message);
    events.push(message);
}

function observe() {
    if (!window.vslContractObserve) return {};
    window.vslContractObserve();
    return JSON.parse(window.vslContractFrame || "{}");
}

async function until(read, predicate, description, timeout = 45_000) {
    step = description;
    const deadline = Date.now() + timeout;
    let sample;
    do {
        sample = await read();
        if (predicate(sample)) return sample;
        await delay(50);
    } while (Date.now() < deadline);
    assert.fail(`Timed out: ${description}. Last reading: ${JSON.stringify(sample)}`);
}

function wait(page, predicate, description, timeout) {
    return until(() => page.evaluate(observe), predicate, description, timeout);
}

async function capture(page, name) {
    await page.screenshot({ path: join(evidence, name + ".png"), timeout: 10000 });
}

async function go(context, path) {
    const page = await context.newPage();
    openPages.push(page);
    page.on("console", (msg) => log(`[${path}] ${msg.type()}: ${msg.text()}`));
    page.on("pageerror", (error) => log(`[${path}] pageerror: ${error.stack}`));
    page.on("requestfailed", (request) => log(`[${path}] ${request.url()}: ${request.failure().errorText}`));
    page.on("response", (response) => {
        if (response.status() >= 400) log(`[${path}] HTTP ${response.status()} ${response.url()}`);
    });
    await page.goto(origin + path);
    return page;
}

async function press(page, id) {
    step = "click " + id;
    await page.bringToFront();
    const find = (state) => state.buttons?.find(({ id: name, text }) => name === id || text.startsWith(id));
    await wait(page, find, step);
    await page.evaluate(() => new Promise((resolve) => requestAnimationFrame(() => requestAnimationFrame(resolve))));
    const button = find(await wait(page, find, step));
    const box = await page.locator("canvas").boundingBox();
    assert.ok(box);
    log(`click ${button.text} (${button.x.toFixed(3)}, ${button.y.toFixed(3)})`);
    await page.mouse.click(box.x + button.x * box.width, box.y + button.y * box.height);
}

async function enter(page) {
    assert.equal(await page.evaluate(() => document.activeElement.tagName), "CANVAS", "Canvas owns keyboard focus");
    await page.keyboard.press("Enter", { delay: 80 });
}

async function holdUntil(page, key, predicate, description) {
    assert.equal(await page.evaluate(() => document.activeElement.tagName), "CANVAS", "Canvas owns keyboard focus");
    await page.keyboard.down(key);
    try {
        return await wait(page, predicate, description, 10_000);
    } finally {
        await page.keyboard.up(key);
    }
}

function storage(page, kind, slot, expected = null, replacement = null) {
    return page.evaluate(({ kind, slot, expected, replacement }) => new Promise((resolve) => {
        window[kind === "vsl" ? "theLastWorldVslSave" : "theLastWorldSave"].request(
            replacement ? "commit" : "read", slot, JSON.stringify(expected), JSON.stringify(replacement),
            (value) => resolve(JSON.parse(value)));
    }), { kind, slot, expected, replacement });
}

async function pair(page, kind, slot) {
    const reply = await storage(page, kind, slot);
    assert.equal(reply.status, "ok");
    return reply.pair;
}

async function pairs(page, kind) {
    return Promise.all(["manual", "auto"].map((slot) => pair(page, kind, slot)));
}

function progress(state) {
    const { checkpoint_id, scenario_node_id, claimed_reward_ids, location, growth, map_deltas } = state;
    return { checkpoint_id, scenario_node_id, claimed_reward_ids, location, growth, map_deltas };
}

async function play(page) {
    const title = await wait(page, (s) => s.scene === "res://scenes/vsl/exploration.tscn"
        && s.buttons.some((b) => b.id === "New"), "open VSL title");
    assert.equal(title.audio_available, false);
    assert.deepEqual(title.state, {});
    await capture(page, "01-title");
    await press(page, "New");
    await wait(page, (s) => s.audio_available && s.input_ready && !s.locked
        && s.location.includes("Enter: guide"), "new game and first audio gesture");
    await press(page, "Manual");
    await wait(page, (s) => s.status.includes("saved · generation 1"), "manual checkpoint at glade");

    const dialogue = await holdUntil(page, "Enter", (s) => s.dialogue && s.locked, "guide dialogue page 1");
    await capture(page, "02-dialogue");
    await enter(page);
    const second = await wait(page, (s) => s.portrait && s.dialogue, "guide dialogue page 2 and portrait");
    assert.notEqual(second.dialogue, dialogue.dialogue);
    await enter(page);
    await wait(page, (s) => s.cg, "CG loads from the PCK");
    await capture(page, "03-cg");
    await enter(page);
    await wait(page, (s) => s.state.flags?.met_guide && !s.locked, "guide event and recruitment commit");
    assert.deepEqual((await page.evaluate(observe)).state.growth.roster, ["nagi", "ito"]);

    await holdUntil(page, "ArrowRight", (s) => s.location.includes("Enter: gate"), "walk to gate");
    await holdUntil(page, "Enter", (s) => s.location.startsWith("lookout") && !s.locked, "travel to lookout");
    await holdUntil(page, "ArrowRight", (s) => s.location.includes("Enter: guard"), "walk to fixed encounter");
    const mounted = await holdUntil(page, "Enter", (s) => s.battle && s.buttons.some((b) => b.text === "Attack"),
        "fixed battle awaits the party command");
    assert.equal(mounted.guard, true);
    assert.equal(mounted.goal_blocked, true);
    await capture(page, "04-fixed-battle");
    for (let actions = 0; actions < 16; actions += 1) {
        const frame = await wait(page, (s) => s.buttons.some((b) =>
            ["Attack", "Return to exploration", "Retry battle"].includes(b.text)), "await battle command or result");
        assert.ok(!frame.buttons.some((b) => b.text === "Retry battle"), "Fixed fixture battle must end in victory");
        if (frame.buttons.some((b) => b.text === "Return to exploration")) {
            await capture(page, "05-victory");
            await press(page, "Return to exploration");
            return;
        }
        await press(page, "Attack");
        await press(page, "石像");
    }
    assert.fail("Fixed battle did not resolve in 16 commands");
}

function loseAutosaveReply(page) {
    return page.evaluate(() => {
        const bridge = window.theLastWorldVslSave;
        window.vslContractFault = { commits: 0, dropped: [] };
        window.theLastWorldVslSave = {
            version: bridge.version,
            request(action, slot, expected, replacement, deliver) {
                return bridge.request(action, slot, expected, replacement, (payload) => {
                    const fault = window.vslContractFault;
                    if (slot === "auto" && action === "commit") {
                        fault.commits += 1;
                        if (fault.commits === 1 && JSON.parse(payload).status === "ok") {
                            fault.dropped.push("commit");
                            return;
                        }
                    }
                    if (slot === "auto" && action === "read" && fault.dropped.join() === "commit") {
                        fault.dropped.push("read");
                        return;
                    }
                    deliver(payload);
                });
            },
        };
    });
}

await mkdir(evidence, { recursive: true });
await new Promise((resolve) => server.listen(0, "127.0.0.1", resolve));
const origin = "http://127.0.0.1:" + server.address().port;
try {
    browser = await chromium.launch({
        executablePath: process.env.BROWSER_EXECUTABLE || undefined,
        args: ["--enable-webgl", "--use-angle=swiftshader", "--enable-unsafe-swiftshader",
            "--disable-background-timer-throttling", "--disable-renderer-backgrounding"],
    });
    log("Chromium " + browser.version());
    const context = await browser.newContext({ viewport: { width: 1120, height: 704 } });
    await context.addInitScript(() => { window.vslContractSeed = 17; });
    const release = await go(context, "/release/" + vsl);
    await release.waitForFunction(() => window.theLastWorldVslSave?.version === 1
        && window.theLastWorldSave?.version === 1);
    assert.equal(await release.evaluate(() => typeof window.vslContractObserve), "undefined");
    const releasePack = await inventory("web");
    const fixturePack = await inventory("vsl-web");
    assert.ok(![...releasePack.keys()].some((path) => path.startsWith("tests/vsl/")),
        "The release PCK excludes VSL fixtures and the test observer");
    const manifest = "data/vsl/manifest.json";
    assert.equal(JSON.parse(fixturePack.get(manifest)).content_version, 999001);
    assert.ok(fixturePack.has("tests/vsl/integration/web_observer.gd.remap"));
    if (releasePack.has(manifest)) {
        assert.notEqual(JSON.parse(releasePack.get(manifest)).content_version, 999001);
    } else {
        await expectDiagnostic(release, /\[missing_file\].*data\/vsl\/manifest.json/);
    }
    await release.close();

    const legacy = await go(context, route + "?prototype=006");
    await wait(legacy, (s) => s.legacy_trial && s.legacy_ready, "boot PROTO-006");
    await press(legacy, "SaveMenu");
    for (let generation = 1; generation <= 2; generation += 1) {
        await wait(legacy, (s) => s.buttons?.some((b) => b.text === "Save to manual slot"),
            "legacy manual save menu");
        await enter(legacy);
        await until(() => pair(legacy, "legacy", "manual"),
            ({ primary }) => primary && JSON.parse(primary).generation === generation,
            "legacy manual generation " + generation);
    }
    const legacyManual = await pair(legacy, "legacy", "manual");
    assert.equal((await storage(legacy, "legacy", "auto", empty, legacyManual)).status, "ok");
    const legacyBefore = await pairs(legacy, "legacy");
    assert.deepEqual(await pairs(legacy, "vsl"), [empty, empty]);

    const player = await go(context, route + vsl);
    await wait(player, (s) => s.scene === "res://scenes/vsl/exploration.tscn", "VSL route enters dedicated scene");
    await loseAutosaveReply(player);
    await play(player);
    await player.waitForFunction(() => window.vslContractFault.dropped.includes("commit"));
    const published = await pair(legacy, "vsl", "auto");
    assert.equal(JSON.parse(published.primary).generation, 1);
    const pending = await wait(player, (s) => s.locked && s.state.checkpoint_id === "goal", "committed reward waits for save reply");
    assert.ok(!pending.buttons.some((b) => ["Manual", "LoadManual", "LoadAuto"].includes(b.id)));
    const uncertain = await wait(player, (s) => !s.locked && s.auto.includes("unconfirmed"), "lost save response and readback", 35_000);
    await capture(player, "06-unconfirmed");
    assert.deepEqual(uncertain.state.growth.roster, ["nagi", "ito"]);
    assert.deepEqual(Object.keys(uncertain.state.claimed_reward_ids).sort(), ["fixed:lookout_guard", "lookout_reward"]);
    assert.equal(uncertain.state.growth.inventory.salve, 2);
    assert.equal(uncertain.guard, false);
    assert.equal(uncertain.goal_blocked, false);
    await press(player, "RetryAuto");
    await wait(player, (s) => s.auto.includes("saved · generation 1") && !s.locked, "explicit exact readback confirms autosave");
    assert.deepEqual(await player.evaluate(() => window.vslContractFault), { commits: 1, dropped: ["commit", "read"] });
    assert.deepEqual(await pair(player, "vsl", "auto"), published);
    assert.deepEqual(await pairs(player, "legacy"), legacyBefore);
    log("PASS: real fixed battle, one reward, lost commit/read replies and exact autosave reconciliation");

    await player.reload();
    await press(player, "LoadAuto");
    const restored = await wait(player, (s) => s.status.includes("Load auto: ok") && !s.locked, "reload page and load autosave");
    assert.deepEqual(progress(restored.state), progress(uncertain.state));
    await capture(player, "07-autosave-reload");

    const rival = await go(context, "/alternate/" + vsl);
    await press(rival, "LoadManual");
    await wait(rival, (s) => s.state.checkpoint_id === "start" && !s.locked
        && s.auto.includes("protected"), "new tab loads manual and protects existing auto");
    const original = await pair(rival, "vsl", "manual");
    await press(player, "Manual");
    await press(rival, "Manual");
    await wait(player, (s) => s.status.includes("confirm_overwrite"), "first tab holds manual pair");
    await wait(rival, (s) => s.status.includes("confirm_overwrite"), "second tab holds same manual pair");
    assert.deepEqual(await pair(player, "vsl", "manual"), original);
    await press(player, "Confirm manual overwrite");
    await wait(player, (s) => s.status.includes("saved · generation 2"), "first tab wins CAS");
    const winner = await pair(player, "vsl", "manual");
    await press(rival, "Confirm manual overwrite");
    await wait(rival, (s) => s.status.includes("concurrent_write"), "stale tab sees conflict");
    assert.deepEqual(await pair(rival, "vsl", "manual"), winner);
    assert.equal(winner.backup, original.primary);
    assert.equal(JSON.parse(winner.primary).checkpoint_id, "goal");
    await capture(rival, "08-concurrent-write");
    await rival.close();

    const reopened = await go(context, "/alternate/" + vsl);
    await press(reopened, "LoadManual");
    const loaded = await wait(reopened, (s) => s.status.includes("Load manual: ok") && !s.locked,
        "recreated tab restores winning manual save");
    assert.deepEqual(progress(loaded.state), progress(restored.state));
    await reopened.close();
    log("PASS: same-origin tabs, overwrite confirmation, conflict, pair preservation and recreation");

    await legacy.bringToFront();
    await wait(legacy, (s) => s.buttons?.some((b) => b.text === "Save to manual slot"),
        "legacy manual save menu");
    await enter(legacy);
    await until(() => pair(legacy, "legacy", "manual"),
        ({ primary }) => primary && JSON.parse(primary).generation === 3, "legacy writes after VSL play");
    assert.deepEqual(await pairs(legacy, "vsl"), [winner, published]);
    assert.deepEqual(await pair(legacy, "legacy", "auto"), legacyBefore[1]);
    assert.deepEqual((await legacy.evaluate(() => indexedDB.databases())).map(({ name }) => name)
        .filter((name) => name.startsWith("the-last-world-")).sort(),
        ["the-last-world-save", "the-last-world-vsl-save"]);
    await legacy.close();
    await player.close();

    const defaultMode = await go(context, route);
    await wait(defaultMode, (s) => s.legacy_ready && !s.legacy_trial, "boot without mode uses legacy prototype");
    await defaultMode.close();
    for (const query of ["?mode=vsl&prototype=006", "?mode=vsl&mode=vsl"]) {
        const invalid = await go(context, route + query);
        await expectDiagnostic(invalid, /\[invalid_launch_options\]/);
        assert.notEqual((await invalid.evaluate(observe)).scene, launchScene);
        await invalid.close();
    }
    log("PASS: release isolation, old and new startup, and two-way storage isolation");

    const denied = await browser.newContext({ viewport: { width: 800, height: 600 }, deviceScaleFactor: 2 });
    await denied.addInitScript(() => {
        const open = IDBFactory.prototype.open;
        IDBFactory.prototype.open = function (name, ...args) {
            if (name === "the-last-world-vsl-save") throw new DOMException("Contract test", "SecurityError");
            return open.call(this, name, ...args);
        };
    });
    const limited = await go(denied, route + vsl);
    assert.equal(await limited.evaluate(() => devicePixelRatio), 2);
    await press(limited, "New");
    await wait(limited, (s) => s.auto.includes("save_unavailable") && s.location.startsWith("glade"),
        "IndexedDB denial preserves exploration at 800×600 DPR 2");
    await holdUntil(limited, "Enter", (s) => s.dialogue && s.locked, "dialogue receives input at DPR 2");
    await capture(limited, "09-indexeddb-denied-dpr2");
    const deniedDatabases = await limited.evaluate(() => indexedDB.databases());
    assert.ok(!deniedDatabases.some(({ name }) => name === "the-last-world-vsl-save"),
        "VSL has no database when IndexedDB denies its open request");
    log("PASS: IndexedDB denial, keyboard focus and DPR 2");
} catch (error) {
    log(`FAIL at ${step}: ${error.stack}`);
    for (const [index, page] of openPages.entries()) {
        if (!page.isClosed()) {
            const frame = await page.evaluate(observe).catch(() => ({}));
            await writeFile(join(evidence, `failure-${index}.json`), JSON.stringify(frame, null, 2));
            await capture(page, `failure-${index}`).catch(() => {});
        }
    }
    process.exitCode = 1;
} finally {
    await browser?.close();
    server.close();
    await writeFile(join(evidence, "browser.log"), events.join("\n") + "\n");
}

// Godot 4.8 Web exports use PCK v4 with a plain, end-of-file directory.
async function inventory(directory) {
    const pack = await readFile(join(build, directory, "index.pck"));
    assert.equal(pack.toString("ascii", 0, 4), "GDPC");
    assert.equal(pack.readUInt32LE(4), 4);
    const fileBase = Number(pack.readBigUInt64LE(24));
    let cursor = Number(pack.readBigUInt64LE(32));
    const count = pack.readUInt32LE(cursor);
    cursor += 4;
    const files = new Map();
    for (let i = 0; i < count; i += 1) {
        const length = pack.readUInt32LE(cursor);
        cursor += 4;
        const path = pack.toString("utf8", cursor, cursor + length).replace(/\0+$/, "").replace(/^res:\/\//, "");
        cursor += length;
        const offset = fileBase + Number(pack.readBigUInt64LE(cursor));
        const size = Number(pack.readBigUInt64LE(cursor + 8));
        assert.ok(offset + size <= pack.length, "PCK entry is in bounds");
        cursor += 36; // Offset, size, digest and flags.
        files.set(path, pack.subarray(offset, offset + size));
    }
    return files;
}

async function expectDiagnostic(page, expression) {
    step = "engine diagnostic " + expression;
    await page.waitForFunction(() => document.querySelector("canvas")?.style.display !== "none");
    // The diagnostics may already have arrived while Playwright was loading the shell.
    if (!events.some((line) => line.startsWith("[" + new URL(page.url()).pathname
        + new URL(page.url()).search + "]") && expression.test(line))) {
        await page.waitForEvent("console", { predicate: (msg) => expression.test(msg.text()), timeout: 45_000 });
    }
}
