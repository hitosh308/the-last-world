import assert from "node:assert/strict";
import { mkdir, readFile } from "node:fs/promises";
import { createServer } from "node:http";
import { createRequire } from "node:module";
import { extname, join, resolve } from "node:path";
import { setTimeout as delay } from "node:timers/promises";

const [site, output] = process.argv.slice(2).map(path => resolve(path));
assert.ok(site && output, "Pass the fixture Web directory and evidence directory.");
const require = createRequire(new URL("../../../scripts/browser/package.json", import.meta.url));
const { chromium } = require("playwright");
const { PNG } = require("pngjs");
const mime = {
    ".html": "text/html", ".js": "text/javascript", ".wasm": "application/wasm",
    ".pck": "application/octet-stream", ".png": "image/png",
};
const server = createServer(async (request, response) => {
    const path = new URL(request.url, "http://localhost").pathname;
    const name = path === "/" ? "index.html" : /^\/([\w.-]+)$/.exec(path)?.[1];
    try {
        assert.ok(name && mime[extname(name)]);
        const bytes = await readFile(join(site, name));
        response.writeHead(200, {
            "Content-Type": mime[extname(name)],
            "Cross-Origin-Opener-Policy": "same-origin",
            "Cross-Origin-Embedder-Policy": "require-corp",
        }).end(bytes);
    } catch {
        response.writeHead(404).end();
    }
});
await new Promise(resolve => server.listen(0, "127.0.0.1", resolve));
await mkdir(output, { recursive: true });
const origin = "http://127.0.0.1:" + server.address().port;
async function until(check, message, timeout = 30000) {
    const end = performance.now() + timeout;
    while (performance.now() < end) {
        const ready = await check();
        if (ready) return ready;
        await delay(75);
    }
    assert.fail(message);
}

function visibleGround(png) {
    let visible = 0;
    let sampled = 0;
    for (let y = Math.floor(png.height * 0.25); y < png.height * 0.60; y += 8) {
        for (let x = Math.floor(png.width * 0.22); x < png.width * 0.69; x += 8) {
            const index = (y * png.width + x) * 4;
            if (Math.max(png.data[index], png.data[index + 1], png.data[index + 2]) > 65) visible++;
            sampled++;
        }
    }
    return visible / sampled;
}

async function checkViewport(browser, width, height, dpr) {
    const context = await browser.newContext({ viewport: { width, height }, deviceScaleFactor: dpr });
    const page = await context.newPage();
    const errors = [];
    page.on("pageerror", error => errors.push(error.message));
    page.on("console", message => {
        if (message.type() === "error") errors.push(message.text());
    });
    const label = `${width}x${height}-dpr${dpr}`;
    let latest;
    const observe = async () => {
        latest = await page.evaluate(() => {
            window.observeHudComparison?.();
            return JSON.parse(window.hudComparison || "{}");
        });
        return latest;
    };
    const wait = (predicate, why) => until(async () => {
        const frame = await observe();
        return predicate(frame) && frame;
    }, `${label}: ${why}`);
    const capture = async name => {
        const options = { path: join(output, `laboratory-hud-${label}-${name}.png`) };
        if (name === "r3" || name === "tile") {
            await until(async () => visibleGround(PNG.sync.read(await page.screenshot())) >= 0.6,
                `${label}: ${name} must paint the ground in the central play area`);
        }
        await page.screenshot(options);
    };
    const press = key => page.keyboard.press(key);
    const checkLayout = frame => {
        assert.deepEqual(frame.view.map(Math.round), [width, height]);
        assert.ok(frame.panelFits && !frame.overlap && frame.legendFits && frame.legendSingleLine, JSON.stringify(frame));
        assert.equal(frame.legendCount, 4);
    };
    try {
        await page.bringToFront();
        await page.goto(origin);
        const initial = await wait(frame => frame.status === "ready" && frame.illustrated && frame.legendFits,
            "load the released R3 harbor and minimap");
        const canvas = await page.locator("canvas").evaluate(node => [node.width, node.height, devicePixelRatio]);
        assert.deepEqual(canvas, [width * dpr, height * dpr, dpr]);
        checkLayout(initial);
        assert.ok(initial.markers.some(([kind, , , guide]) => kind === "exit" && guide));
        await capture("r3");
        await press("t");
        const tile = await wait(frame => frame.status === "ready" && !frame.illustrated, "switch to the real tiled renderer");
        checkLayout(tile);
        for (const key of ["scope", "location", "markers", "cells", "instruction", "panel"]) {
            assert.deepEqual(tile[key], initial[key], `Renderer does not affect ${key}`);
        }
        await capture("tile");
        await press("b");
        const dark = await wait(frame => frame.backgroundHidden, "hide the background");
        checkLayout(dark);
        assert.deepEqual(dark.markers, initial.markers);
        assert.equal(dark.cells, initial.cells);
        await capture("dark");
        await press("b");

        await press("h");
        const hidden = await wait(frame => !frame.disclosed, "hide the undiscovered exit");
        assert.ok(!hidden.markers.some(([kind]) => kind === "exit") && hidden.instruction === "");
        assert.equal(hidden.summary, initial.summary);
        const [x, y] = hidden.panel;
        await page.mouse.click(x + 50, y + 35);
        assert.deepEqual((await observe()).location, hidden.location);
        await press("h");
        await press("3");
        const closed = await wait(frame => frame.mode === 3 && frame.status === "ready", "commit the closed entrance");
        assert.ok(closed.markers.some(([kind, , state, guide]) => kind === "exit" && state === "closed" && !guide));
        assert.equal(closed.instruction, "");
        assert.notEqual(closed.scope.entryToken, hidden.scope.entryToken);
        await capture("closed");
        await press("1");
        const reopened = await wait(frame => frame.mode === 1 && frame.status === "ready", "re-open the route");
        assert.ok(reopened.markers.some(([kind, , , guide]) => kind === "exit" && guide));
        assert.ok(!reopened.markers.some(([kind]) => kind === "blocked"));
        await press("l");
        const restored = await wait(frame => frame.status === "unavailable", "restore the original lab checkpoint");
        assert.notEqual(restored.scope.entryToken, reopened.scope.entryToken);
        assert.equal(restored.scope.mapId, "astera_lab");
        assert.deepEqual(restored.markers, []);
        assert.equal(restored.summary, "研究室を調べる");
        assert.deepEqual(errors, []);
        console.log(`PASS ${label}: R3/tile/dark, disclosure, closure, re-entry, load, and display-only map`);
    } catch (error) {
        if (latest) console.log(label, latest);
        if (errors.length) console.error(errors);
        await capture("failure").catch(() => {});
        throw error;
    } finally {
        await context.close();
    }
}

let browser;
try {
    browser = await chromium.launch({
        executablePath: process.env.BROWSER_EXECUTABLE || undefined,
        args: ["--enable-unsafe-swiftshader", "--no-sandbox"],
    });
    const selection = process.env.HUD_VIEWPORT;
    let covered = 0;
    for (const [width, height] of [[1120, 704], [1024, 768], [1920, 1080]]) {
        for (const dpr of [1, 2]) {
            if (!selection || `${width}x${height}x${dpr}` === selection) {
                await checkViewport(browser, width, height, dpr);
                covered++;
            }
        }
    }
    assert.ok(covered, "HUD_VIEWPORT matches a supported test condition");
} finally {
    await browser?.close();
    server.close();
}
