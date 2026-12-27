import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import { createServer } from "node:http";
import { createRequire } from "node:module";
import { extname, join } from "node:path";
import { setTimeout as delay } from "node:timers/promises";

const require = createRequire(new URL("../../../scripts/browser/package.json", import.meta.url));
const { chromium } = require("playwright");
const site = process.argv[2];
const types = {
    ".html": "text/html", ".js": "text/javascript", ".wasm": "application/wasm",
    ".pck": "application/octet-stream", ".png": "image/png",
};
const server = createServer(async (request, response) => {
    const file = request.url === "/" ? "index.html" : request.url.slice(1);
    if (!/^index[\w.-]*$/.test(file) || !Object.hasOwn(types, extname(file))) {
        response.writeHead(404).end();
        return;
    }
    try {
        const data = await readFile(join(site, file));
        response.writeHead(200, { "Content-Type": types[extname(file)] }).end(data);
    } catch {
        response.writeHead(404).end();
    }
});
await new Promise((resolve) => server.listen(0, "127.0.0.1", resolve));
const url = "http://127.0.0.1:" + server.address().port;
async function verifyGesture(browser, gesture) {
    const page = await browser.newPage();
    const cdp = await page.context().newCDPSession(page);
    async function inspect(expression) {
        const reply = await cdp.send("Runtime.evaluate", {
            expression, userGesture: false, awaitPromise: true, returnByValue: true,
        });
        assert.equal(reply.exceptionDetails, undefined, expression);
        return reply.result.value;
    }
    async function waitFor(expression) {
        const deadline = Date.now() + 20_000;
        while (Date.now() < deadline) {
            if (await inspect(expression)) return;
            await delay(50);
        }
        const state = await inspect(`({
            probe: window.vslAudioProbe, audio: window.audioContexts.map((context) => context.state),
            userActivation: navigator.userActivation.hasBeenActive,
            focus: document.activeElement?.outerHTML?.slice(0, 100),
        })`);
        assert.fail(`Timed out waiting for ${expression}: ${JSON.stringify({ state, errors })}`);
    }
    const errors = [];
    page.on("pageerror", (error) => errors.push(error.message));
    page.on("console", (message) => {
        if (/\bSCRIPT ERROR:/.test(message.text())
            || (message.type() === "error" && !/Failed to load resource/.test(message.text()))) {
            errors.push(message.text());
        }
    });
    await page.addInitScript(() => {
        window.audioContexts = [];
        window.AudioContext = class extends window.AudioContext {
            constructor(...args) {
                super(...args);
                window.audioContexts.push(this);
            }
        };
        window.syntheticMousePresses = 0;
        window.addEventListener("mousedown", (event) => {
            if (!event.isTrusted) window.syntheticMousePresses += 1;
        });
    });
    await page.goto(url);
    await waitFor("!!window.vslAudioProbe && window.audioContexts.length > 0");
    const before = await inspect("window.vslAudioProbe");
    assert.equal(before.locked, true);
    assert.deepEqual(before.results, ["QUEUED", "STALE", "QUEUED", "QUEUED", "QUEUED", "LOCKED"]);
    assert.deepEqual(before.voices, {});
    assert.equal(await inspect("navigator.userActivation.hasBeenActive"), false);
    assert.equal(await inspect("window.audioContexts[0].state"), "suspended");

    await inspect(`(() => {
        const canvas = document.querySelector("canvas");
        canvas.dispatchEvent(new MouseEvent("mousedown", { bubbles: true, buttons: 1 }));
        canvas.dispatchEvent(new MouseEvent("mouseup", { bubbles: true }));
        return new Promise((resolve) => requestAnimationFrame(() => requestAnimationFrame(resolve)));
    })()`);
    assert.equal(await inspect("window.syntheticMousePresses"), 1);
    await waitFor("window.vslAudioProbe.pressed === 1");
    assert.equal(await inspect("window.vslAudioProbe.locked"), true);
    assert.equal(await inspect("window.audioContexts[0].state"), "suspended");

    await gesture(page);
    await waitFor(`!window.vslAudioProbe.locked
        && window.vslAudioProbe.voices.current > 0.05 && window.vslAudioProbe.voices.wind > 0.05
        && window.audioContexts[0].state === "running"`);
    const after = await inspect("window.vslAudioProbe");
    assert.deepEqual(Object.keys(after.voices).sort(), ["current", "wind"]);
    assert.deepEqual(errors, []);
    await page.close();
}

let browser;
try {
    browser = await chromium.launch({
        executablePath: process.env.BROWSER_EXECUTABLE,
        args: ["--autoplay-policy=document-user-activation-required", "--enable-unsafe-swiftshader"],
    });
    await verifyGesture(browser, (page) => page.locator("canvas").click());
    await verifyGesture(browser, (page) => page.keyboard.press("Space"));
    console.log("VSL Audio Web: trusted click and keypress resume only current BGM and ambience");
} finally {
    try {
        await browser?.close();
    } finally {
        await new Promise((resolve) => server.close(resolve));
    }
}
