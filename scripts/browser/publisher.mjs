import assert from "node:assert/strict";
import { spawn } from "node:child_process";
import { once } from "node:events";
import { mkdir, mkdtemp, readFile, rm, writeFile } from "node:fs/promises";
import { createServer } from "node:http";
import { extname, join } from "node:path";
import { setTimeout as delay } from "node:timers/promises";
import { fileURLToPath } from "node:url";
import { chromium } from "playwright";
import { PNG } from "pngjs";
import { readPck } from "./vsl-contract-pack.mjs";

const build = fileURLToPath(new URL("../../build/", import.meta.url));
const site = process.env.PUBLISHER_WEB_DIR || join(build, "astera-browser-web");
const output = join(build, "publisher-browser", process.env.PUBLISHER_IMAGE || "missing");
const image = process.env.PUBLISHER_IMAGE || "missing";
assert.ok(["fixture", "official", "missing"].includes(image));
const hasLogo = image !== "missing";
const testCase = process.env.PUBLISHER_CASE || "all";
assert.ok(["all", "matrix", "input", "delay", "background"].includes(testCase));
assert.ok(hasLogo || ["all", "matrix"].includes(testCase), "Input, delay and tab checks need a logo");
const sizes = [[1120, 704], [1024, 768], [1920, 1080]];
const viewport = process.env.PUBLISHER_VIEWPORT;
if (viewport) assert.ok(sizes.some(([width, height]) => [1, 2].some(dpr => viewport === `${width}x${height}x${dpr}`)));
const mime = { ".html": "text/html", ".js": "text/javascript", ".wasm": "application/wasm",
    ".pck": "application/octet-stream", ".png": "image/png" };

const server = createServer(async (request, response) => {
    const file = /^\/([\w.-]+)$/.exec(new URL(request.url, "http://localhost").pathname)?.[1];
    try {
        assert.ok(file && mime[extname(file)]);
        const bytes = await readFile(join(site, file));
        response.writeHead(200, { "Content-Type": mime[extname(file)] }).end(bytes);
    } catch {
        response.writeHead(404).end();
    }
});

function observe() {
    window.vslContractObserve?.();
    return JSON.parse(window.vslContractFrame || "{}");
}

async function wait(page, condition, description, sample = undefined) {
    const deadline = performance.now() + 30000;
    let frame;
    do {
        frame = await page.evaluate(observe);
        if (sample && frame?.publisher) sample(frame.publisher);
        if (frame && condition(frame)) return frame;
        await delay(16);
    } while (performance.now() < deadline);
    assert.fail(`Timed out: ${description}; ${JSON.stringify(frame?.publisher)}`);
}

function bounds(png, isLogo) {
    let left = png.width, right = -1, top = png.height, bottom = -1;
    for (let y = 0; y < png.height; y++) {
        for (let x = 0; x < png.width; x++) {
            const pixel = (y * png.width + x) * 4;
            if (!isLogo(png.data[pixel], png.data[pixel + 1], png.data[pixel + 2])) continue;
            left = Math.min(left, x);
            right = Math.max(right, x);
            top = Math.min(top, y);
            bottom = Math.max(bottom, y);
        }
    }
    assert.ok(right >= left && bottom >= top, "Logo pixels are present");
    return [left, right, top, bottom];
}

function checkFixtureBounds(bytes, width, height, dpr) {
    const shot = PNG.sync.read(bytes);
    assert.equal(shot.width, width * dpr);
    assert.equal(shot.height, height * dpr);
    assert.deepEqual([...shot.data.subarray(0, 3)], [24, 37, 57], "Navy background");
    const [left, right, top, bottom] = bounds(shot, (r, g, b) => r === 241 && g === 186 && b === 71);
    const scale = Math.min(shot.width * 0.86 / 330, shot.height * 0.8 / 200);
    assert.ok(Math.abs(right - left + 1 - 330 * scale) <= 3, "Preserves the width and aspect ratio");
    assert.ok(Math.abs(bottom - top + 1 - 200 * scale) <= 3, "Preserves the height and aspect ratio");
    assert.ok(Math.abs(left + right + 1 - shot.width) <= 3, "Centered horizontally");
    assert.ok(Math.abs(top + bottom + 1 - shot.height) <= 3, "Centered vertically");
}

const original = image === "official"
    ? PNG.sync.read(await readFile(new URL("../../assets/publisher/lateed-games-navy.png", import.meta.url)))
    : null;
const white = (r, g, b) => Math.min(r, g, b) >= 160;

function checkOfficialBounds(bytes, width, height, dpr) {
    const shot = PNG.sync.read(bytes);
    assert.equal(shot.width, width * dpr);
    assert.equal(shot.height, height * dpr);
    assert.deepEqual([...shot.data.subarray(0, 3)], [24, 37, 57], "Navy background");
    const scale = Math.min(shot.width * 0.86 / original.width, shot.height * 0.8 / original.height);
    const offset = [(shot.width - original.width * scale) / 2, (shot.height - original.height * scale) / 2];
    const expected = bounds(original, white).map((pixel, edge) => pixel * scale + offset[edge < 2 ? 0 : 1]);
    const actual = bounds(shot, white);
    assert.ok(actual.every((pixel, edge) => Math.abs(pixel - expected[edge]) <= 4),
        `Logo position and proportions: ${actual} vs ${expected}`);
}

async function title(page) {
    const timing = process.env.PUBLISHER_TIMING === "1";
    const samples = [];
    const frame = await wait(page, f => f.publisher && !f.publisher.visible
        && f.buttons.some(b => b.text === "はじめから"), "T3 accepts input after the fade",
    timing ? publisher => samples.push({ wall: performance.now(), elapsed: publisher.elapsed,
        fade: publisher.title_fade, visible: publisher.visible }) : undefined);
    if (timing) {
        // Existing observation polls only; do not alter the engine or its timing assertions.
        const started = samples.filter(s => s.elapsed >= 0);
        const before = started.filter(s => s.fade < 0);
        const after = started.filter(s => s.fade >= 0);
        const maxGap = started.reduce((max, s, i) =>
            i ? Math.max(max, s.wall - started[i - 1].wall) : max, 0);
        console.log("TITLE_TIMING " + JSON.stringify({
            sampleCount: started.length,
            firstElapsed: started[0]?.elapsed ?? null,
            preFadeLastElapsed: before.at(-1)?.elapsed ?? null,
            firstFadeObservedElapsed: after[0]?.elapsed ?? null,
            titleFade: frame.publisher.title_fade,
            fadeStartOvershoot: frame.publisher.title_fade - 2000,
            titleReadyElapsed: frame.publisher.elapsed,
            postFadeReadyResidual: frame.publisher.elapsed - frame.publisher.title_fade - 450,
            maxPollGapMs: Math.round(maxGap),
        }));
    }
    assert.equal(frame.location, "", "The title has not started a run");
    assert.equal(frame.audio_available, false);
    assert.equal(frame.music_playing, false);
    return frame.publisher;
}

async function logo(page) {
    const frame = await wait(page, f => f.publisher?.visible && f.publisher.elapsed < 1650,
        "Startup shows the publisher surface");
    assert.equal(frame.publisher.logo, hasLogo);
    assert.equal(frame.buttons.length, 0, "Title is unavailable during startup");
    return frame.publisher;
}

const failures = [];

async function verify(label, run) {
    try {
        await run();
    } catch (error) {
        failures.push(label);
        console.error(`FAIL ${label}: ${error.stack}`);
    } finally {
        if (browser) await Promise.all(browser.contexts().map(context => context.close()));
    }
}

async function matrix(browser, url) {
    for (const [width, height] of sizes) {
        for (const dpr of [1, 2]) {
            if (viewport && viewport !== `${width}x${height}x${dpr}`) continue;
            const context = await browser.newContext({ viewport: { width, height }, deviceScaleFactor: dpr });
            await verify(`${width}x${height} DPR ${dpr}`, async () => {
                const page = await context.newPage();
                const cdp = await context.newCDPSession(page);
                await page.bringToFront();
                if (hasLogo) {
                    await page.addInitScript(() => {
                        window.vslPublisherCapture = new URL(location.href).searchParams.has("publisherCapture");
                    });
                    await page.goto(url + "&publisherCapture=1");
                    assert.equal(await page.evaluate(() => devicePixelRatio), dpr);
                    await wait(page, f => f.publisher?.logo_alpha === 1 && f.publisher.visible,
                        "The screenshot build holds the fully visible logo frame");
                    const buffer = await page.locator("canvas").evaluate(canvas => [canvas.width, canvas.height]);
                    assert.deepEqual(buffer, [width * dpr, height * dpr], "Godot canvas backing resolution");
                    const shot = await cdp.send("Page.captureScreenshot", {
                        clip: { x: 0, y: 0, width, height, scale: dpr },
                        captureBeyondViewport: false,
                        optimizeForSpeed: true,
                    });
                    const bytes = Buffer.from(shot.data, "base64");
                    await writeFile(join(output, `${width}x${height}-dpr${dpr}-logo.png`), bytes);
                    if (image === "fixture") checkFixtureBounds(bytes, width, height, dpr);
                    if (image === "official") checkOfficialBounds(bytes, width, height, dpr);
                }
                await page.goto(url);
                assert.equal(await page.evaluate(() => devicePixelRatio), dpr);
                const end = await title(page);
                if (hasLogo) {
                    assert.ok(end.title_fade >= 2000 && end.title_fade < 2350, JSON.stringify(end));
                    assert.ok(end.elapsed >= end.title_fade + 450, JSON.stringify(end));
                } else {
                    assert.equal(end.logo, false);
                    assert.equal(end.title_fade, -1, "Missing logo uses the existing title entry directly");
                }
                if (width === 1120 && dpr === 1) {
                    await page.screenshot({ path: join(output, "1120x704-dpr1-title.png") });
                }
                console.log(`PASS ${width}x${height} DPR ${dpr}: ${JSON.stringify(end)}`);
            });
        }
    }
}

async function inputs(browser, url) {
    const context = await browser.newContext({ viewport: { width: 1120, height: 704 }, hasTouch: true });
    const page = await context.newPage();
    await page.bringToFront();
    await page.goto(url);
    await wait(page, f => f.publisher?.elapsed >= 0 && f.publisher.elapsed < 200 && f.publisher.visible, "Early skip input window");
    await page.keyboard.down("Enter");
    await wait(page, f => f.publisher?.elapsed > 450 && f.publisher.visible, "Logo hold");
    await page.keyboard.down("Enter"); // Chromium emits a repeated keydown.
    assert.equal((await page.evaluate(observe)).publisher.skip, -1);
    const splash = await logo(page);
    const point = [1120 * splash.new_game_point[0], 704 * splash.new_game_point[1]];
    await page.mouse.move(...point);
    await page.mouse.down();
    const skipped = await wait(page, f => f.publisher?.skip >= 350, "Click requests a skip");
    assert.ok(skipped.publisher.skip < 1650);
    const end = await title(page);
    assert.equal(end.skip, skipped.publisher.skip, "Repeated input cannot restart the skip fade");
    assert.ok(end.title_fade >= end.skip + 150 && end.title_fade < end.skip + 300, JSON.stringify(end));
    await page.keyboard.down("Enter");
    await page.keyboard.up("Enter");
    await page.mouse.up();
    const frame = await page.evaluate(observe);
    assert.equal(frame.location, "");
    assert.ok(frame.buttons.some(b => b.text === "はじめから"));
    await page.keyboard.press("Enter");
    await wait(page, f => f.location === "astera_lab", "Fresh Enter starts the game once");
    await page.reload();
    await logo(page);
    await wait(page, f => f.publisher?.elapsed >= 400, "Tap skip window after reload");
    await page.touchscreen.tap(...point);
    await wait(page, f => f.publisher?.skip >= 350, "Tap requests a skip");
    await title(page);
    await context.close();
    console.log("PASS early press, repeat, click/tap skip, held releases, fresh input and reload");
}

async function background(url) {
    // Playwright's focus emulation can keep inactive tabs marked visible.
    const profile = await mkdtemp(join(build, "publisher-chromium-"));
    const child = spawn(process.env.BROWSER_EXECUTABLE || chromium.executablePath(), [
        "--no-sandbox", "--no-first-run", "--no-default-browser-check", "--remote-debugging-port=0",
        "--enable-webgl", "--use-angle=swiftshader", "--enable-unsafe-swiftshader",
        "--window-size=1120,800", `--user-data-dir=${profile}`, "about:blank",
    ], { stdio: "ignore" });
    const closed = once(child, "exit");
    let socket;
    try {
        const deadline = performance.now() + 10000;
        let endpoint;
        while (!endpoint && performance.now() < deadline) {
            endpoint = await readFile(join(profile, "DevToolsActivePort"), "utf8").catch(() => null);
            if (!endpoint) await delay(50);
        }
        assert.ok(endpoint, "A headed Chromium instance is available for the visibility check");
        const [port, path] = endpoint.trim().split("\n");
        socket = new WebSocket(`ws://127.0.0.1:${port}${path}`);
        await once(socket, "open");
        const pending = new Map();
        let id = 0;
        socket.addEventListener("message", ({ data }) => {
            const reply = JSON.parse(data);
            const handle = pending.get(reply.id);
            if (!handle) return;
            pending.delete(reply.id);
            if (reply.error) handle.reject(new Error(reply.error.message));
            else handle.resolve(reply.result);
        });
        socket.addEventListener("close", () => {
            for (const handle of pending.values()) handle.reject(new Error("Chromium disconnected"));
        });
        const send = (method, params = {}, sessionId) => new Promise((resolve, reject) => {
            pending.set(++id, { resolve, reject });
            socket.send(JSON.stringify({ id, method, params, sessionId }));
        });
        const tabs = await send("Target.getTargets");
        const game = tabs.targetInfos.find(tab => tab.type === "page" && tab.url === "about:blank").targetId;
        const { targetId: other } = await send("Target.createTarget", { url: "about:blank", newWindow: false });
        const { sessionId } = await send("Target.attachToTarget", { targetId: game, flatten: true });
        const page = {
            async evaluate(fn) {
                const reply = await send("Runtime.evaluate",
                    { expression: `(${fn.toString()})()`, returnByValue: true }, sessionId);
                return reply.result.value;
            },
        };
        await send("Target.activateTarget", { targetId: game });
        await send("Page.navigate", { url }, sessionId);
        await logo(page);
        await send("Target.activateTarget", { targetId: other });
        const paused = (await wait(page, f => f.publisher?.paused, "Engine observes hidden tab")).publisher;
        assert.equal(await page.evaluate(() => document.visibilityState), "hidden");
        await delay(2600);
        assert.deepEqual((await page.evaluate(observe)).publisher, paused, "No startup progress while hidden");
        await send("Target.activateTarget", { targetId: game });
        assert.equal(await page.evaluate(() => document.visibilityState), "visible");
        const end = await title(page);
        assert.ok(end.title_fade >= 2000 && end.elapsed >= end.title_fade + 450, JSON.stringify(end));
        assert.equal(end.skip, -1);
        console.log(`PASS hidden tab resumes the remaining visible interval: ${JSON.stringify(end)}`);
    } finally {
        socket?.close();
        child.kill();
        await closed;
        await rm(profile, { recursive: true, force: true });
    }
}

async function delayedSlots(browser, url) {
    const context = await browser.newContext();
    const page = await context.newPage();
    await page.route("**/indexed_db_vsl.js", async route => {
        const response = await route.fetch();
        const source = await response.text();
        await route.fulfill({ response, body: source + `
            const original = window.theLastWorldVslSave;
            window.publisherReleaseSlots = null;
            const slotGate = new Promise(resolve => window.publisherReleaseSlots = resolve);
            window.theLastWorldVslSave = {
                version: original.version,
                async request(...args) {
                    await slotGate;
                    await original.request(...args);
                },
            };
        ` });
    });
    await page.bringToFront();
    await page.goto(url);
    await wait(page, f => f.publisher?.logo && !f.publisher.visible
        && f.status === "保存枠を確認中…" && !f.buttons.some(b => b.text === "はじめから"),
    "The title shows existing slot-loading feedback even while storage is pending");
    await page.evaluate(() => window.publisherReleaseSlots());
    await title(page);
    await context.close();
    console.log("PASS delayed storage hands off to existing title loading state");
}

await mkdir(output, { recursive: true });
const pack = await readPck(join(process.env.PUBLISHER_RELEASE_DIR || site, "index.pck"));
const importPath = "assets/publisher/lateed-games-navy.png.import";
assert.equal(pack.has(importPath), hasLogo);
if (hasLogo) {
    const texture = pack.get(importPath).toString().match(/^path="res:\/\/([^"]+)"$/m)?.[1];
    assert.ok(texture && pack.get(texture)?.length, "Logo texture is bundled in the PCK");
    console.log(`PASS PCK logo import and ${pack.get(texture).length} byte texture`);
}
await new Promise(resolve => server.listen(0, "127.0.0.1", resolve));
let browser;
try {
    if (testCase !== "background") {
        browser = await chromium.launch({
            executablePath: process.env.BROWSER_EXECUTABLE || undefined,
            args: ["--enable-webgl", "--use-angle=swiftshader", "--enable-unsafe-swiftshader"],
        });
        console.log(`Chromium ${browser.version()}, image=${image}`);
    }
    const url = `http://127.0.0.1:${server.address().port}/index.html?mode=vsl`;
    if (testCase === "all" || testCase === "matrix") await matrix(browser, url);
    if (hasLogo) {
        if (testCase === "all" || testCase === "input") await verify("input and reload", () => inputs(browser, url));
        if (testCase === "all" || testCase === "delay") await verify("delayed title", () => delayedSlots(browser, url));
        if (testCase === "background" || (testCase === "all" && process.env.PUBLISHER_HEADED === "1")) {
            await verify("hidden tab", () => background(url));
        }
    }
    assert.deepEqual(failures, [], "Publisher verification failures");
} finally {
    await browser?.close();
    server.close();
}
