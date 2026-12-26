import assert from "node:assert/strict";
import { mkdir, readFile, writeFile } from "node:fs/promises";
import { createServer } from "node:http";
import { createRequire } from "node:module";
import { extname, join } from "node:path";

const require = createRequire(process.env.PLAYWRIGHT_PACKAGE
    || new URL("../../../../scripts/browser/package.json", import.meta.url));
const { chromium } = require("playwright");
const [build, output, selected] = process.argv.slice(2);
assert.ok(build && output, "Pass the fixture Web directory and the evidence destination.");
await mkdir(output, { recursive: true });

const mime = { ".html": "text/html", ".js": "text/javascript", ".png": "image/png",
    ".wasm": "application/wasm", ".pck": "application/octet-stream" };
const server = createServer(async (req, res) => {
    const pathname = new URL(req.url, "http://localhost").pathname;
    const file = /^\/([\w.-]*)$/.exec(pathname)?.[1] || "index.html";
    try {
        const bytes = await readFile(join(build, file));
        res.writeHead(200, { "Content-Type": mime[extname(file)] }).end(bytes);
    } catch {
        res.writeHead(404).end();
    }
});
await new Promise(done => server.listen(0, "127.0.0.1", done));

const browser = await chromium.launch({ executablePath: process.env.BROWSER_EXECUTABLE || undefined,
    args: ["--enable-unsafe-swiftshader", "--no-sandbox"] });
const geometry = page => page.evaluate(() => window.asteraFormation);
const commands = ["attack", "art", "guard", "item", "swap", "escape"].map(id => "Command_" + id);
const lastX = box => box[0] + box[2];
const lastY = box => box[1] + box[3];
const near = (a, b) => assert.ok(Math.abs(a - b) <= 1, `${a} != ${b}`);
const matrix = [1, 2].flatMap(dpr => [[1920, 1080, dpr], [1120, 704, dpr], [1024, 768, dpr]]);
const report = [];

function inspect(state, width, height, party, enemies) {
    const { stage, rail, slots, units, buttons, captions } = state;
    near(state.view[2], width);
    near(state.view[3], height);
    assert.ok(lastY(stage) < rail[1]);
    assert.equal(Object.keys(units).length, party + enemies);
    assert.equal(slots.length, 4);
    const gap = slots[1].box[0] - lastX(slots[0].box);
    const quarter = (rail[2] - gap * 3) / 4;
    for (const [i, slot] of slots.entries()) {
        near(slot.box[2], quarter);
        assert.equal(!!slot.status.name, i < party);
        assert.ok(lastY(slot.box) <= height + 1 && slot.box[1] >= lastY(rail));
    }
    const order = commands.map(id => buttons[id].box);
    for (let i = 0; i < 3; i++) {
        const [left, right] = order.slice(i * 2, i * 2 + 2);
        near(left[0], order[0][0]);
        near(right[0], order[1][0]);
        near(left[1], right[1]);
        assert.ok(lastX(left) < right[0] && lastY(right) <= lastY(rail) + 1);
        if (i) assert.ok(lastY(order[i * 2 - 2]) < left[1]);
    }
    for (const id of state.enemies) {
        const caption = captions[id];
        assert.ok(caption.hp && caption.text.endsWith(caption.hp));
        assert.ok(caption.text_width + 8 <= caption.width + 1, `clipped HP: ${JSON.stringify(caption)}`);
    }
    for (const [id, box] of Object.entries(units)) {
        assert.ok(box[0] >= stage[0] && lastX(box) <= lastX(stage) + 1);
        assert.ok(box[1] >= stage[1] && lastY(box) + 24 <= lastY(stage), id);
    }
    const sorted = Object.values(units).sort((a, b) => a[0] - b[0]);
    const gapBetween = Math.min(...sorted.slice(1).map((box, i) => box[0] - lastX(sorted[i])));
    assert.ok(gapBetween > 0, `Overlapping combatant lanes: ${gapBetween}`);
    return { quarter, gapBetween };
}

async function click(page, box) {
    await page.mouse.click(box[0] + box[2] * 0.5, box[1] + box[3] * 0.6);
}

try {
    for (const [width, height, dpr] of matrix) {
        const dimensions = `${width}x${height}x${dpr}`;
        if (selected && dimensions !== selected) continue;
        const context = await browser.newContext({ viewport: { width, height }, deviceScaleFactor: dpr });
        for (let party = 1; party <= 4; party++) {
            for (let enemies = 1; enemies <= 4; enemies++) {
                const page = await context.newPage();
                const errors = [];
                page.on("pageerror", error => errors.push(String(error)));
                page.on("console", msg => {
                    if (/SCRIPT ERROR|Parse Error|Aborted|Missing Astera battle art/.test(msg.text())) errors.push(msg.text());
                });
                const base = `http://127.0.0.1:${server.address().port}`;
                await page.goto(`${base}/?count=${party}&enemies=${enemies}&hold_cast`);
                await page.bringToFront();
                await page.waitForFunction(({ party, enemies }) => {
                    const s = window.asteraFormation;
                    return s?.focus === "Command_attack" && s.slots.every(x => x.box[2] > 0)
                        && Object.keys(s.units).length === party + enemies;
                }, { party, enemies }, { timeout: 30000 }).catch(err => {
                    throw new Error(`${dimensions} ${party}v${enemies}: ${errors.join(" / ")}`, { cause: err });
                });
                const state = await geometry(page);
                const info = inspect(state, width, height, party, enemies);
                const label = `${width}x${height}-dpr${dpr}-${party}p-${enemies}e`;
                if (party === enemies || width === 1920 && dpr === 1 && enemies === 1) {
                    await page.screenshot({ path: join(output, `${label}.png`) });
                }
                if (party === 4 && enemies === 4) {
                    await click(page, state.buttons.Command_art.box);
                    await page.waitForFunction(() => Object.values(window.asteraFormation.buttons)
                        .some(button => button.text.startsWith("ルクス照準・工具斬り")));
                    const option = Object.values((await geometry(page)).buttons)
                        .find(button => button.text.startsWith("ルクス照準・工具斬り"));
                    await click(page, option.box);
                    const target = state.enemies.at(-1);
                    await page.waitForFunction(target => window.asteraFormation.buttons["Target_" + target], target);
                    await page.screenshot({ path: join(output, `${label}-target.png`) });
                    await click(page, state.units[target]);
                    await page.waitForFunction(() => window.asteraFormation.cast_held);
                    const cast = await geometry(page);
                    assert.equal(cast.cast_option, "art/astera_aimed_cut");
                    assert.deepEqual(cast.cast_targets, [target]);
                    await page.screenshot({ path: join(output, `${label}-arts.png`) });
                }
                assert.deepEqual(errors, []);
                report.push({ label, party, enemies, width, height, dpr, ...info, captions: state.captions });
                console.log("PASS", label, info);
                await page.close();
            }
        }
        await context.close();
    }
    assert.equal(report.length, selected ? 16 : 96);
    await writeFile(join(output, "positions.json"), JSON.stringify(report, null, 2) + "\n");
} finally {
    await browser.close();
    server.close();
}
