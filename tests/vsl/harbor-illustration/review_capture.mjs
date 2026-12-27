import assert from "node:assert/strict";
import { createRequire } from "node:module";
import { mkdir, writeFile } from "node:fs/promises";
import { resolve } from "node:path";

const require = createRequire(import.meta.url);
const { chromium } = require(process.env.PLAYWRIGHT_MODULE ?? "../../../scripts/browser/node_modules/playwright");
const site = process.env.MAP_TRIAL_URL ?? "http://127.0.0.1:8774";
const baseline = process.env.MAP_R2_URL ?? site;
const output = resolve(process.env.MAP_TRIAL_OUTPUT ?? "build/g1-harbor-art/r2-review");
const browser = await chromium.launch({
	executablePath: process.env.BROWSER_EXECUTABLE ?? "/usr/bin/chromium",
	args: ["--use-angle=swiftshader", "--enable-unsafe-swiftshader", "--disable-dev-shm-usage"],
});

function comparable(state) {
	const { shot, mode, feet, camera, field, drawable, guidance, closed, nearby, stair_walkable, hud_visible } = state;
	const { lever_cell, terminal_cell, rail_visible } = state.candidate;
	return { shot, mode, feet, camera, field, drawable, guidance, closed, nearby, stair_walkable,
		hud_visible, lever_cell, terminal_cell, rail_visible };
}

async function capture({ look, shot = "arrival", width = 1920, height = 1080, dpr = 1, mode = "direct", screenshot }) {
	const page = await browser.newPage({ viewport: { width, height }, deviceScaleFactor: dpr });
	const errors = [];
	page.on("pageerror", error => errors.push(error.message));
	page.on("console", msg => {
		if (msg.type() === "error" && /SCRIPT ERROR|ERROR:|WebGL.*error/i.test(msg.text())) errors.push(msg.text());
	});
	try {
		const params = new URLSearchParams({ probe: "1", freeze: "1", look, shot, mode });
		await page.goto(`${look === "r2" ? baseline : site}/index.html?${params}`);
		await page.waitForFunction(
			() => window.mapProbeJson && JSON.parse(window.mapProbeJson).frames >= 8,
			undefined, { timeout: 45000 });
		const state = await page.evaluate(() => JSON.parse(window.mapProbeJson));
		assert.equal(state.candidate.staged, look === "r3" ? "r003" : "r002");
		assert.equal(state.candidate.look, look);
		assert.equal(state.candidate.assets_registered, look === "r3" || site === baseline ? 202 : 165);
		assert.equal(state.shot, shot);
		assert.equal(state.mode, mode);
		assert.equal(state.hud_visible, true);
		assert.equal(state.stair_walkable, shot !== "closed");
		assert.equal(state.candidate.rail_visible, shot === "closed");
		assert.equal(state.candidate.lower_rail_visible, shot === "closed");
		if (look === "r3") assert.equal(state.candidate.window_lit, ["service", "closed", "quay"].includes(shot));
		assert.equal(state.candidate.actors.every(actor => !actor.flip), true);
		assert.deepEqual(state.drawable, [width * dpr, height * dpr]);
		assert.deepEqual(state.field, [0, (height - width * 9 / 16) * dpr / 2, width * dpr, width * dpr * 9 / 16]);
		assert.deepEqual(state.candidate.lever_cell, [19.5, 3.5]);
		assert.deepEqual(state.candidate.terminal_cell, [21.5, 4.5]);
		if (screenshot) await page.screenshot({ path: resolve(output, screenshot) });
		assert.deepEqual(errors, []);
		return { look, dpr, ...state };
	} finally {
		await page.close();
	}
}

const comparisons = [];
const matrix = [];
try {
	await mkdir(output, { recursive: true });
	const shotOption = process.argv.find(arg => arg.startsWith("--shot="));
	const shots = shotOption ? [shotOption.slice(7)] : ["arrival", "service", "closed", "quay"];
	for (const shot of shots) {
		const [before, after] = await Promise.all(["r2", "r3"].map(look =>
			capture({ look, shot, screenshot: `${shot}-${look}.png` })));
		assert.deepEqual(comparable(before), comparable(after), shot);
		comparisons.push({ shot, before, after });
		console.log(`matched ${shot} ${after.feet} ${after.camera}`);
	}
	if (!process.argv.includes("--photos-only")) {
		await capture({ look: "r3", shot: "service-off", screenshot: "service-off-r3.png" });
		const page = await browser.newPage({ viewport: { width: 1120, height: 704 } });
		try {
			await page.goto(`${site}/index.html?probe=1`);
			const phases = new Set();
			for (let phase = 0; phase < 4; phase++) {
				await page.waitForFunction(expected => window.mapProbeJson &&
					JSON.parse(window.mapProbeJson).candidate.foam_phase === expected, phase, { timeout: 15000 });
				phases.add(phase);
			}
			assert.equal(phases.size, 4);
			console.log("Confirmed all four live water phases");
		} finally {
			await page.close();
		}
		for (const [width, height] of [[1920, 1080], [1120, 704], [1024, 768]]) {
			for (const dpr of [1, 2]) {
				const direct = await capture({ look: "r3", width, height, dpr });
				const legacy = await capture({ look: "r3", width, height, dpr, mode: "legacy" });
				assert.deepEqual(comparable(direct), comparable({ ...legacy, mode: "direct" }));
				matrix.push({ width, height, dpr, direct, legacy });
				console.log(`matched ${width}x${height} DPR ${dpr} both modes`);
			}
		}
	}
	await writeFile(resolve(output, shotOption ? `web-review-${shots[0]}.json` : "web-review.json"), JSON.stringify({ chromium: browser.version(), comparisons, matrix }, null, 2) + "\n");
} finally {
	await browser.close();
}
