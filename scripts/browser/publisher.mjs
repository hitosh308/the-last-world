import assert from "node:assert/strict";
import { mkdir, readFile, writeFile } from "node:fs/promises";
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
const sizes = [[1120, 704], [1024, 768], [1920, 1080]];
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

async function wait(page, condition, description) {
    const deadline = performance.now() + 15000;
    let frame;
    do {
        frame = await page.evaluate(observe);
        if (condition(frame)) return frame;
        await delay(16);
    } while (performance.now() < deadline);
    assert.fail(`Timed out: ${description}; ${JSON.stringify(frame.publisher)}`);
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
    const frame = await wait(page, f => f.publisher && !f.publisher.visible
        && f.buttons.some(b => b.text === "はじめから"), "T3 accepts input after the fade");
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

async function matrix(browser, url) {
    for (const [width, height] of sizes) {
        for (const dpr of [1, 2]) {
            const context = await browser.newContext({ viewport: { width, height }, deviceScaleFactor: dpr });
            const page = await context.newPage();
            const cdp = await context.newCDPSession(page);
            await page.goto(url);
            if (hasLogo) {
                await logo(page);
                await wait(page, f => f.publisher?.logo_alpha === 1 && f.publisher.elapsed >= 450,
                    "Logo reaches full opacity");
                const shot = await cdp.send("Page.captureScreenshot", { optimizeForSpeed: true });
                const bytes = Buffer.from(shot.data, "base64");
                await writeFile(join(output, `${width}x${height}-dpr${dpr}-logo.png`), bytes);
                if (image === "fixture") checkFixtureBounds(bytes, width, height, dpr);
                if (image === "official") checkOfficialBounds(bytes, width, height, dpr);
            }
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
            await context.close();
        }
    }
}

async function inputs(browser, url) {
    const context = await browser.newContext({ viewport: { width: 1120, height: 704 }, hasTouch: true });
    const page = await context.newPage();
    await page.goto(url);
    await wait(page, f => f.publisher?.elapsed < 200 && f.publisher.visible, "Early skip input window");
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
    await page.keyboard.press("Escape");
    await page.keyboard.press("Space");
    await page.touchscreen.tap(...point);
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
    console.log("PASS early press, repeat, click/tap skip, burst, held releases, fresh input and reload");
}

async function background(browser, url) {
    const context = await browser.newContext({ viewport: { width: 1120, height: 704 } });
    const page = await context.newPage();
    const other = await context.newPage();
    await page.bringToFront();
    await page.goto(url);
    await logo(page);
    await other.bringToFront();
    assert.equal(await page.evaluate(() => document.visibilityState), "hidden");
    const paused = (await wait(page, f => f.publisher?.paused, "Engine observes hidden tab")).publisher;
    await delay(2600);
    const frozen = (await page.evaluate(observe)).publisher;
    assert.deepEqual(frozen, paused, "No startup progress while hidden");
    await page.bringToFront();
    assert.equal(await page.evaluate(() => document.visibilityState), "visible");
    const end = await title(page);
    assert.ok(end.title_fade >= 2000 && end.elapsed >= end.title_fade + 450, JSON.stringify(end));
    assert.equal(end.skip, -1);
    console.log(`PASS hidden tab resumes the remaining visible interval: ${JSON.stringify(end)}`);
    await context.close();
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
    browser = await chromium.launch({
        executablePath: process.env.BROWSER_EXECUTABLE || undefined,
        headless: process.env.PUBLISHER_HEADED !== "1",
        args: ["--enable-webgl", "--use-angle=swiftshader", "--enable-unsafe-swiftshader"],
    });
    const url = `http://127.0.0.1:${server.address().port}/index.html?mode=vsl`;
    console.log(`Chromium ${browser.version()}, image=${image}`);
    await matrix(browser, url);
    if (hasLogo) {
        await inputs(browser, url);
        await delayedSlots(browser, url);
        if (process.env.PUBLISHER_HEADED === "1") await background(browser, url);
    }
} finally {
    await browser?.close();
    server.close();
}
