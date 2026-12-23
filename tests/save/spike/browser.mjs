import assert from "node:assert/strict";
import { mkdtemp, rm } from "node:fs/promises";
import { createRequire } from "node:module";
import { dirname, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const root = resolve(dirname(fileURLToPath(import.meta.url)), "../../..");
const require = createRequire(resolve(root, "scripts/browser/package.json"));
const { chromium } = require("playwright");
const url = process.env.PROTO_SAVE_URL ?? "http://127.0.0.1:8766/";
const profile = await mkdtemp(resolve(root, "build/proto-006a/chromium-"));

const context = await chromium.launchPersistentContext(profile, {
    executablePath: process.env.BROWSER_EXECUTABLE,
    headless: true,
    args: ["--enable-unsafe-swiftshader"],
}).catch(async (error) => {
    await rm(profile, { recursive: true, force: true });
    throw error;
});

function observe(page) {
    page.on("pageerror", (error) => console.error("Web page error:", error));
    page.on("console", (message) => {
        if (message.type() === "error") console.error("Web console:", message.text());
    });
    return page;
}

async function ready(page) {
    await page.waitForFunction(() => globalThis.proto006Result, undefined, { timeout: 60_000 });
    assert.equal(await page.evaluate(() => globalThis.proto006Result.status), "ready");
    await page.locator("canvas").focus();
}

async function operate(page, key, status) {
    await page.evaluate(() => {
        globalThis.proto006Result = null;
    });
    await page.keyboard.press(key);
    await page.waitForFunction(() => globalThis.proto006Result && globalThis.proto006Result.status !== "saving");
    const result = await page.evaluate(() => globalThis.proto006Result);
    assert.equal(result.status, status, JSON.stringify(result));
    return result;
}

async function readGenerations(page) {
    return page.evaluate(() => new Promise((resolve, reject) => {
        const open = indexedDB.open("/userfs");
        open.onerror = () => reject(open.error);
        open.onsuccess = () => {
            const db = open.result;
            const transaction = db.transaction("FILE_DATA", "readonly");
            const records = {};
            transaction.oncomplete = () => {
                db.close();
                resolve(records);
            };
            transaction.onerror = () => reject(transaction.error);
            const cursor = transaction.objectStore("FILE_DATA").openCursor();
            cursor.onsuccess = () => {
                const entry = cursor.result;
                if (!entry) return;
                if (/\/proto-006\/(manual|auto)(\.bak)?\.json$/.test(entry.key)) {
                    records[entry.key.split("/").at(-1)] = new TextDecoder().decode(entry.value.contents);
                }
                entry.continue();
            };
        };
    }));
}

async function watchStatus(page) {
    await page.evaluate(() => {
        const { report } = globalThis.proto006Storage;
        globalThis.proto006Messages = [];
        globalThis.proto006Storage.report = function (json, message) {
            globalThis.proto006Messages.push(message);
            report.call(this, json, message);
        };
    });
}

async function assertNoSuccess(page) {
    const messages = await page.evaluate(() => globalThis.proto006Messages);
    assert(messages.some((message) => message.startsWith("save_unavailable")));
    assert(!messages.includes("saved"), JSON.stringify(messages));
}

try {
    let page = observe(context.pages()[0] ?? await context.newPage());
    await page.goto(url);
    await ready(page);
    const first = await operate(page, "1", "saved");
    assert.equal(first.generation, 1);
    assert.equal(first.snapshot.quest_stage, "investigating");
    assert.deepEqual(JSON.parse((await readGenerations(page))["manual.json"]), first.snapshot);

    await page.reload();
    await ready(page);
    const reload = await operate(page, "l", "loaded");
    assert.deepEqual(reload.snapshot, first.snapshot);
    console.log("PASS save A → reload → restore full snapshot (generation 1)");

    const second = await operate(page, "2", "saved");
    assert.equal(second.generation, 2);
    assert.equal(second.snapshot.quest_stage, "defeated");
    assert.equal(second.snapshot.growth.members.p_rowan.equipment_slots.weapon, "starter_reed_blade");
    const before = await readGenerations(page);
    assert.deepEqual(JSON.parse(before["manual.json"]), second.snapshot);
    assert.deepEqual(JSON.parse(before["manual.bak.json"]), first.snapshot);
    await page.close();

    page = observe(await context.newPage());
    await page.goto(url);
    await ready(page);
    const reopened = await operate(page, "l", "loaded");
    assert.deepEqual(reopened.snapshot, second.snapshot);
    console.log("PASS save B → close tab → open new tab → restore full snapshot (generation 2)");

    const { snapshot: town } = await operate(page, "t", "loaded");
    const expectedTown = structuredClone(second.snapshot);
    expectedTown.progress.map_id = "ashford";
    expectedTown.spawn_id = "square";
    for (const [id, member] of Object.entries(town.growth.members)) {
        assert(member.hp > expectedTown.growth.members[id].hp);
        assert(member.ap > expectedTown.growth.members[id].ap);
        expectedTown.growth.members[id].hp = member.hp;
        expectedTown.growth.members[id].ap = member.ap;
    }
    assert.deepEqual(town, expectedTown);
    assert.deepEqual(await readGenerations(page), before);
    console.log("PASS town candidate restores the knocked-out member and leaves the original generations");

    const concurrent = observe(await context.newPage());
    await concurrent.goto(url);
    await ready(concurrent);
    assert.equal((await operate(concurrent, "1", "save_unavailable")).reason, "storage_lock_unavailable");
    await concurrent.close();
    await page.bringToFront();
    await page.locator("canvas").focus();
    console.log("PASS a second live tab cannot write over the owner");

    await watchStatus(page);
    await page.evaluate(() => {
        const originalPut = IDBObjectStore.prototype.put;
        IDBObjectStore.prototype.put = function (value, key) {
            if (this.name === "FILE_DATA" && key.endsWith("/proto-006/manual.json")) {
                // An add against the existing key causes a real asynchronous constraint error and abort.
                return this.add(value, key);
            }
            return originalPut.call(this, value, key);
        };
    });
    const failed = await operate(page, "1", "save_unavailable");
    assert.match(failed.reason, /^indexeddb_commit_failed: ConstraintError/);
    await assertNoSuccess(page);
    assert.deepEqual(await readGenerations(page), before);
    await page.reload();
    await ready(page);
    assert.deepEqual((await operate(page, "l", "loaded")).snapshot, second.snapshot);
    console.log("PASS IndexedDB transaction abort leaves both generations and never reports saved");
    await page.close();

    page = observe(await context.newPage());
    await page.addInitScript(() => {
        Object.defineProperty(globalThis, "indexedDB", {
            get() { throw new DOMException("IndexedDB blocked by spike test", "SecurityError"); },
        });
    });
    await page.goto(url);
    await ready(page);
    await watchStatus(page);
    const unavailable = await operate(page, "1", "save_unavailable");
    assert.equal(unavailable.reason, "indexeddb_unavailable");
    await assertNoSuccess(page);
    console.log("PASS IndexedDB blocked at startup never reports saved");
    await page.close();

    page = observe(await context.newPage());
    await page.goto(url);
    await ready(page);
    assert.deepEqual((await operate(page, "l", "loaded")).snapshot, second.snapshot);
    assert.deepEqual(await readGenerations(page), before);
    console.log("PASS same origin, same Chromium persistent profile and context throughout");
} finally {
    await context.close();
    await rm(profile, { recursive: true, force: true });
}
