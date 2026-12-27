import assert from "node:assert/strict";
import { mkdir, readFile, writeFile } from "node:fs/promises";
import { createRequire } from "node:module";
import { resolve } from "node:path";

const require = createRequire(import.meta.url);
const { chromium } = require(process.env.PLAYWRIGHT_MODULE ?? "../../../scripts/browser/node_modules/playwright");
const output = resolve(process.env.MAP_TRIAL_OUTPUT ?? "build/g1-harbor-art/evidence");
const origin = process.env.MAP_TRIAL_URL ?? "http://127.0.0.1:8765";
const sizes = [[1920, 1080], [1120, 704], [1024, 768]];
const results = [];
let browserVersion;
let pckBytes = null;

async function open(width, height, options, check) {
	const browser = await chromium.launch({
		executablePath: process.env.BROWSER_EXECUTABLE ?? "/usr/bin/chromium",
		args: ["--use-angle=swiftshader", "--enable-unsafe-swiftshader", "--disable-dev-shm-usage", "--enable-precise-memory-info"],
	});
	browserVersion = browser.version();
	try {
		const page = await browser.newPage({
			viewport: { width, height },
			deviceScaleFactor: options.dpr ?? 1,
		});
		const errors = [];
		page.on("pageerror", (error) => errors.push(error.message));
		page.on("response", (response) => {
			if (new URL(response.url()).pathname.endsWith("/index.pck")) {
				pckBytes = Number(response.headers()["content-length"]) || null;
			}
		});
		page.on("console", (entry) => {
			if (entry.type() === "error" && /SCRIPT ERROR|ERROR:|WebGL.*error/i.test(entry.text())) {
				errors.push(entry.text());
			}
		});
		await page.addInitScript(() => {
			Object.defineProperty(window, "mapProbe", { get: () => window.mapProbeJson ? JSON.parse(window.mapProbeJson) : undefined });
			const nativeMemory = WebAssembly.Memory;
			const memories = new Set();
			window.trialWasmMemories = memories;
			WebAssembly.Memory = new Proxy(nativeMemory, {
				construct(target, args) {
					const memory = Reflect.construct(target, args);
					memories.add(memory);
					return memory;
				},
			});
			function capture(result, imports) {
				const exports = (result.instance ?? result).exports;
				for (const binding of [exports, ...Object.values(imports ?? {})]) {
					for (const value of Object.values(binding)) {
						if (value instanceof nativeMemory) memories.add(value);
					}
				}
				return result;
			}
			for (const method of ["instantiate", "instantiateStreaming"]) {
				const original = WebAssembly[method];
				WebAssembly[method] = async function(source, imports) {
					return capture(await original.call(this, source, imports), imports);
				};
			}
		});
		const query = options.mode ? `probe=1&freeze=1&mode=${options.mode}` : "probe=1";
		await page.goto(`${origin}/index.html?${query}`, { waitUntil: "load" });
		await page.waitForFunction(() => window.mapProbe?.hud_visible, { }, { timeout: 45_000 });
		await check(page, browser);
		assert.deepEqual(errors, []);
	} finally {
		await browser.close();
	}
}

function probe(page) {
	return page.evaluate(() => window.mapProbe);
}

function wait(page, predicate, value) {
	return page.waitForFunction(predicate, value, { timeout: 6000 });
}

async function walk(page, key, until, value) {
	await page.keyboard.down(key);
	try {
		await wait(page, until, value);
	} finally {
		await page.keyboard.up(key);
	}
}


async function settleInCell(page, axis, target) {
	const axisKeys = axis === 0 ? ["ArrowLeft", "ArrowRight"] : ["ArrowUp", "ArrowDown"];
	for (let attempt = 0; attempt < 4; attempt++) {
		const position = (await probe(page)).feet[axis];
		if (position >= target + 0.04 && position < target + 0.96) return;
		const positive = position < target + 0.04;
		const edge = target + (positive ? 0.18 : 0.82);
		await walk(page, axisKeys[positive ? 1 : 0], ({ axis, edge, positive }) => {
			const value = window.mapProbe.feet[axis];
			return positive ? value >= edge : value <= edge;
		}, { axis, edge, positive });
	}
	throw new Error(`Could not settle in cell ${target} on axis ${axis}: ${(await probe(page)).feet}`);
}

async function browserMemory(browser) {
	const session = await browser.newBrowserCDPSession();
	try {
		const { processInfo } = await session.send("SystemInfo.getProcessInfo");
		const measured = await Promise.all(processInfo.map(async ({ type, id }) => {
			try {
				const status = await readFile(`/proc/${id}/smaps_rollup`, "utf8");
				const match = /^Pss:\s+(\d+) kB$/m.exec(status);
				return { type, pss_bytes: match ? Number(match[1]) * 1024 : null };
			} catch {
				return { type, pss_bytes: null };
			}
		}));
		return measured.every(({ pss_bytes }) => pss_bytes !== null)
			? measured.reduce((sum, entry) => sum + entry.pss_bytes, 0) : null;
	} finally {
		await session.detach();
	}
}

async function measure(page, browser, width, height, mode, dpr = 1) {
	await page.waitForFunction(() => window.mapProbe.elapsed >= 5.5 && window.mapProbe.frames >= 5,
		{}, { timeout: 30_000 });
	const data = await probe(page);
	assert.ok(data.frames >= 5, "Timed sample collected at least five frames");
	const actual = [width * dpr, height * dpr];
	assert.deepEqual(data.drawable, actual);
	assert.deepEqual(data.field, [0, (actual[1] - actual[0] * 9 / 16) / 2, actual[0], actual[0] * 9 / 16]);
	assert.equal(data.mode, mode);
	const memory = await page.evaluate(() => ({
		wasm_bytes: [...window.trialWasmMemories]
			.reduce((sum, memory) => sum + memory.buffer.byteLength, 0) || null,
		js_heap_bytes: performance.memory?.usedJSHeapSize ?? null,
		canvas: [document.querySelector("canvas").width, document.querySelector("canvas").height],
	}));
	assert.deepEqual(memory.canvas, actual);
	const pss = await browserMemory(browser);
	const name = `web-${width}x${height}${dpr === 1 ? "" : "-dpr2"}-${mode}`;
	await page.screenshot({ path: resolve(output, `${name}.png`), animations: "disabled" });
	await page.locator("canvas").focus();
	await walk(page, "ArrowDown", () => window.mapProbe.feet[1] >= 8.4);
	await wait(page, () => window.mapProbe.camera[1] > 3);
	await page.keyboard.press("r");
	await wait(page, () => window.mapProbe.feet[1] === 7.5);
	results.push({ name, ...data, ...memory, browser_pss_bytes: pss, pck_bytes: pckBytes });
	console.log(name, data.frame_median_ms, data.frame_p95_ms, data.texture_monitor_bytes, memory.wasm_bytes, pss);
}

async function play(page) {
	await page.locator("canvas").click({ position: { x: 450, y: 430 } });
	const candidate = (await probe(page)).candidate;
	if (candidate.staged) {
		const expected = candidate.look === "r3" ? [101, 202] : [165];
		assert.ok(expected.includes(candidate.assets_registered));
		assert.equal(candidate.actors.length, 4);
		assert.ok(candidate.actors.every((actor) => !actor.flip));
		assert.deepEqual(candidate.lever_cell, [19.5, 3.5]);
		assert.deepEqual(candidate.terminal_cell, [21.5, 4.5]);
		await wait(page, () => {
			const [, lux, crew] = window.mapProbe.candidate.actors;
			const seen = window.trialAnimationSeen ??= { lux: new Set(), crew: new Set() };
			seen.lux.add(lux.phase);
			seen.crew.add(crew.row);
			return seen.lux.size === 4 && seen.crew.size === 4;
		});
	}
	const water = { x: 940, y: 310, width: 120, height: 110 };
	const firstWater = await page.screenshot({ clip: water });
	await page.waitForTimeout(350);
	assert.ok(!firstWater.equals(await page.screenshot({ clip: water })));
	await walk(page, "ArrowDown", () => window.mapProbe.feet[1] >= 9.25);
	if (candidate.staged) {
		await wait(page, () => window.mapProbe.candidate.actors[0].row === 0);
	}
	await wait(page, () => window.mapProbe.camera[1] >= 16);
	await walk(page, "ArrowUp", () => window.mapProbe.feet[1] <= 4.9);
	if (candidate.staged) {
		await wait(page, () => window.mapProbe.candidate.actors[0].row === 3);
	}
	await settleInCell(page, 1, 4);
	await walk(page, "ArrowRight", () => window.mapProbe.feet[0] >= 19.15);
	if (candidate.staged) {
		await wait(page, () => window.mapProbe.candidate.actors[0].row === 2);
	}
	await wait(page, () => window.mapProbe.nearby === "white_lever");
	await page.keyboard.press("e");
	await wait(page, () => window.mapProbe.guidance);
	if (candidate.look === "r3") {
		assert.equal((await probe(page)).candidate.window_lit, true);
		await page.keyboard.press("e");
		await wait(page, () => !window.mapProbe.guidance && !window.mapProbe.candidate.window_lit);
		await page.keyboard.press("e");
		await wait(page, () => window.mapProbe.guidance && window.mapProbe.candidate.window_lit);
	}
	await walk(page, "ArrowRight", () => window.mapProbe.feet[0] >= 21.1);
	await wait(page, () => window.mapProbe.nearby === "keeper_terminal");
	await page.keyboard.press("Enter");
	await wait(page, () => window.mapProbe.closed && !window.mapProbe.stair_walkable);
	if (candidate.staged) assert.equal((await probe(page)).candidate.rail_visible, true);
	if (["r2", "r3"].includes(candidate.look)) assert.equal((await probe(page)).candidate.lower_rail_visible, true);
	await page.screenshot({ path: resolve(output, "web-1120x704-terminal.png") });

	await walk(page, "ArrowLeft", () => window.mapProbe.feet[0] < 17.8);
	if (candidate.staged) {
		await wait(page, () => window.mapProbe.candidate.actors[0].row === 1);
	}
	await page.keyboard.down("ArrowDown");
	try {
		await wait(page, () => window.mapProbe.feet[1] > 4.95);
		await page.waitForTimeout(350);
		assert.ok((await probe(page)).feet[1] < 5.0);
	} finally {
		await page.keyboard.up("ArrowDown");
	}
	await page.screenshot({ path: resolve(output, "web-1120x704-stairs-closed.png") });
	const stopped = await probe(page);
	await page.keyboard.press("F2");
	await wait(page, () => window.mapProbe.mode === "legacy");
	const switched = await probe(page);
	assert.deepEqual(switched.feet, stopped.feet);
	assert.equal(switched.closed, true);
	assert.equal(switched.stair_walkable, false);
	if (candidate.staged) assert.equal(switched.candidate.rail_visible, true);
	await page.keyboard.press("F2");
	await wait(page, () => window.mapProbe.mode === "direct");
	await walk(page, "ArrowRight", () => window.mapProbe.feet[0] >= 21.3);
	await page.keyboard.press("e");
	await wait(page, () => !window.mapProbe.closed && window.mapProbe.stair_walkable);
	if (candidate.staged) assert.equal((await probe(page)).candidate.rail_visible, false);
	if (["r2", "r3"].includes(candidate.look)) assert.equal((await probe(page)).candidate.lower_rail_visible, false);
	await walk(page, "ArrowLeft", () => window.mapProbe.feet[0] < 17.8);
	await walk(page, "ArrowDown", () => window.mapProbe.feet[1] > 9.35);
	await walk(page, "ArrowRight", () => window.mapProbe.feet[0] >= 19.3);
	await walk(page, "ArrowDown", () => window.mapProbe.feet[1] > 9.95);
	assert.equal((await probe(page)).behind_crates, true);
	await page.screenshot({ path: resolve(output, "web-1120x704-behind-crates.png") });
	await walk(page, "ArrowLeft", () => window.mapProbe.feet[0] <= 18.75);
	await walk(page, "ArrowDown", () => window.mapProbe.feet[1] > 11.1);
	await walk(page, "ArrowRight", () => window.mapProbe.feet[0] >= 19.35);
	assert.equal((await probe(page)).behind_crates, false);
	await page.screenshot({ path: resolve(output, "web-1120x704-in-front-of-crates.png") });
	await walk(page, "ArrowDown", () => window.mapProbe.feet[1] >= 15.95);
	assert.ok((await probe(page)).feet[1] < 16.0);
	await page.screenshot({ path: resolve(output, "web-1120x704-quay.png") });

	await page.setViewportSize({ width: 1024, height: 768 });
	await wait(page, () => window.mapProbe?.drawable[0] === 1024 && window.mapProbe.field[3] === 576);
	await page.keyboard.press("F2");
	await wait(page, () => window.mapProbe.mode === "legacy");
	await page.locator("canvas").click({ position: { x: 950, y: 644 } });
	await wait(page, () => window.mapProbe.feet[0] === 17.5 && !window.mapProbe.guidance);
	await page.keyboard.press("F2");
	await wait(page, () => window.mapProbe.mode === "direct");
	await walk(page, "ArrowUp", () => window.mapProbe.feet[1] <= 4.9);
	await settleInCell(page, 1, 4);
	await walk(page, "ArrowRight", () => window.mapProbe.feet[0] >= 20.12);
	await settleInCell(page, 0, 20);
	await walk(page, "ArrowUp", () => window.mapProbe.feet[1] <= 1.75);
	await wait(page, () => window.mapProbe.behind_tower);
	await page.screenshot({ path: resolve(output, "web-1024x768-behind-tower.png") });
	await walk(page, "ArrowDown", () => window.mapProbe.feet[1] >= 3.15);
	await settleInCell(page, 1, 3);
	await wait(page, () => !window.mapProbe.behind_tower);
	await page.screenshot({ path: resolve(output, "web-1024x768-in-front-of-tower.png") });
	if (["r2", "r3"].includes(candidate.look)) {
		await page.keyboard.down("ArrowLeft");
		try {
			await wait(page, () => window.mapProbe.feet[0] < 20.08);
			await page.waitForTimeout(330);
			assert.ok((await probe(page)).feet[0] >= 20.0, "The existing equipment edge stops the player");
		} finally {
			await page.keyboard.up("ArrowLeft");
		}
	}
	console.log("Web input: camera, lever, terminal, stair stop/reopen, tower and crate depth, water motion, quay, resize, HUD reset, F2 passed");
}

await mkdir(output, { recursive: true });
if (process.argv.includes("--play")) {
	await open(1120, 704, {}, play);
} else {
	for (const dpr of [1, 2]) {
		for (const [width, height] of sizes) {
			for (const mode of ["direct", "legacy"]) {
				await open(width, height, { mode, dpr }, (page, browser) => measure(page, browser, width, height, mode, dpr));
			}
		}
	}
	await writeFile(resolve(output, "web-metrics.json"), JSON.stringify({ browserVersion, results }, null, 2));
}
