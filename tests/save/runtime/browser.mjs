import assert from "node:assert/strict";
import { mkdtemp, rm } from "node:fs/promises";
import { createRequire } from "node:module";
import { dirname, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const root = resolve(dirname(fileURLToPath(import.meta.url)), "../../..");
const require = createRequire(resolve(root, "scripts/browser/package.json"));
const { chromium } = require("playwright");
const url = process.env.PROTO_SAVE_URL ?? "http://127.0.0.1:8767/";
const profile = await mkdtemp(resolve(root, "build/proto-006b/chromium-"));
let context;

async function ready(page) {
    await page.waitForFunction(() => globalThis.proto006bHarness?.ready, undefined, { timeout: 60_000 });
}

async function visit(page) {
    page.on("pageerror", (error) => console.error("Web page error:", error));
    await page.goto(url);
    await ready(page);
    return page;
}

async function operate(page, action, slot, value = 0, toTown = false) {
    return page.evaluate(([action, slot, value, toTown]) => {
        let timer;
        const deadline = new Promise((_, reject) => {
            timer = setTimeout(() => reject(new Error("Save service did not reply")), 15_000);
        });
        const result = globalThis.proto006bHarness.run(action, slot, value, toTown);
        return Promise.race([result, deadline]).finally(() => clearTimeout(timer));
    }, [action, slot, value, toTown]);
}

function status(result, expected) {
    assert.equal(result.status, expected, JSON.stringify(result));
    return result;
}

function saved(result, generation) {
    status(result, "saved");
    assert.equal(result.generation, generation);
    return result.snapshot;
}

async function record(page, slot, replacement) {
    return page.evaluate(({ slot, replacement }) => new Promise((resolve, reject) => {
        const open = indexedDB.open("the-last-world-save", 1);
        open.onerror = () => reject(open.error);
        open.onsuccess = () => {
            const db = open.result;
            const transaction = db.transaction("slots", replacement ? "readwrite" : "readonly");
            const store = transaction.objectStore("slots");
            const request = replacement ? store.put(replacement, slot) : store.get(slot);
            transaction.oncomplete = () => {
                db.close();
                resolve(request.result);
            };
            transaction.onabort = () => {
                db.close();
                reject(transaction.error);
            };
        };
    }), { slot, replacement });
}

async function deferReadReply(page) {
    await page.evaluate(() => {
        const bridge = globalThis.theLastWorldSave;
        const original = bridge.request;
        globalThis.releaseSaveRead = null;
        bridge.request = function (action, slot, expected, replacement, deliver) {
            if (action !== "read" || slot !== "manual") {
                return original(action, slot, expected, replacement, deliver);
            }
            original(action, slot, expected, replacement, (result) => {
                globalThis.releaseSaveRead = () => {
                    bridge.request = original;
                    globalThis.releaseSaveRead = null;
                    deliver(result);
                };
            });
        };
    });
}

try {
    context = await chromium.launchPersistentContext(profile, {
        executablePath: process.env.BROWSER_EXECUTABLE,
        headless: true,
        args: ["--enable-unsafe-swiftshader"],
    });

    let page = await visit(context.pages()[0] ?? await context.newPage());
    status(await operate(page, "load", "manual"), "empty");
    status(await operate(page, "save", "other", 1), "invalid_slot");
    await page.evaluate(() => {
        const original = IDBDatabase.prototype.transaction;
        globalThis.commitCompleted = false;
        IDBDatabase.prototype.transaction = function (...args) {
            const transaction = original.apply(this, args);
            if (this.name === "the-last-world-save" && transaction.mode === "readwrite") {
                transaction.addEventListener("complete", () => {
                    globalThis.commitCompleted = transaction.durability === "strict";
                });
            }
            return transaction;
        };
        const harness = globalThis.proto006bHarness;
        const report = harness.report;
        globalThis.savedAfterCommit = false;
        harness.report = function (id, json) {
            if (JSON.parse(json).status === "saved") {
                globalThis.savedAfterCommit = globalThis.commitCompleted;
            }
            report(id, json);
        };
    });
    const first = saved(await operate(page, "save", "manual", 1), 1);
    const original = await record(page, "manual");
    assert.deepEqual(JSON.parse(original.primary), first);
    assert.equal(original.backup, null);
    assert.equal(await page.evaluate(() => globalThis.savedAfterCommit), true);
    console.log("PASS saved follows the strict IndexedDB transaction complete event");

    const autoSnapshot = saved(await operate(page, "save", "auto", 2), 1);
    const auto = await record(page, "auto");
    assert.deepEqual(JSON.parse(auto.primary), autoSnapshot);
    assert.deepEqual(await record(page, "manual"), original);

    await page.reload();
    await ready(page);
    assert.deepEqual(status(await operate(page, "load", "manual"), "ok").snapshot, first);
    assert.deepEqual(status(await operate(page, "load", "auto"), "ok").snapshot, autoSnapshot);
    console.log("PASS manual and auto restore full, independent snapshots after reload");

    const second = saved(await operate(page, "save", "manual", 2), 2);
    const before = await record(page, "manual");
    assert.deepEqual(JSON.parse(before.primary), second);
    assert.equal(before.backup, original.primary);
    await page.close();
    page = await visit(await context.newPage());
    assert.deepEqual(status(await operate(page, "load", "manual"), "ok").snapshot, second);
    console.log("PASS full generation 2 snapshot restores after closing and recreating the tab");

    const town = status(await operate(page, "load", "manual", 91, true), "ok");
    const expectedTown = structuredClone(second);
    expectedTown.progress.map_id = "ashford";
    expectedTown.spawn_id = "square";
    expectedTown.encounter_number = 91;
    for (const [id, member] of Object.entries(town.snapshot.growth.members)) {
        assert(member.hp > expectedTown.growth.members[id].hp);
        assert(member.ap > expectedTown.growth.members[id].ap);
        expectedTown.growth.members[id].hp = member.hp;
        expectedTown.growth.members[id].ap = member.ap;
    }
    assert.deepEqual(town.snapshot, expectedTown);
    assert.equal(town.boss_defeated, true);
    assert.equal(town.await_movement_release, true);
    assert(town.encounter_grace > 0);
    assert.deepEqual(await record(page, "manual"), before);
    assert.deepEqual(await record(page, "auto"), auto);
    console.log("PASS town restores a detached, healed candidate and leaves both slots byte-identical");

    await page.evaluate(() => {
        const put = IDBObjectStore.prototype.put;
        IDBObjectStore.prototype.put = function (value, key) {
            if (this.transaction.db.name === "the-last-world-save" && key === "manual") {
                // Adding the occupied key causes a real ConstraintError and abort.
                return this.add(value, key);
            }
            return put.call(this, value, key);
        };
    });
    const failure = status(await operate(page, "save", "manual", 1), "save_unavailable");
    assert.equal(failure.reason, "indexeddb_commit_failed");
    assert.equal(failure.storage_error, "ConstraintError");
    assert.deepEqual(await record(page, "manual"), before);
    assert.deepEqual(status(await operate(page, "load", "manual"), "ok").snapshot, second);
    await page.reload();
    await ready(page);
    assert.deepEqual(await record(page, "manual"), before);
    assert.deepEqual(status(await operate(page, "load", "manual"), "ok").snapshot, second);
    console.log("PASS real IndexedDB abort preserves both generations in the same tab and after reload");

    const other = await visit(await context.newPage());
    await Promise.all([deferReadReply(page), deferReadReply(other)]);
    // Both saves see generation 2 before the transaction compare-and-swap.
    const writes = [operate(page, "save", "manual", 1), operate(other, "save", "manual", 2)];
    const pages = [page, other];
    await Promise.all(pages.map((tab) => tab.waitForFunction(() => globalThis.releaseSaveRead !== null)));
    await Promise.all(pages.map((tab) => tab.evaluate(() => globalThis.releaseSaveRead())));
    const results = await Promise.all(writes);
    const winner = results.findIndex((result) => result.status === "saved");
    assert.notEqual(winner, -1);
    const winningSnapshot = saved(results[winner], 3);
    const loser = pages[1 - winner];
    const conflict = status(results[1 - winner], "save_unavailable");
    assert.equal(conflict.reason, "concurrent_write");
    const third = await record(page, "manual");
    assert.deepEqual(JSON.parse(third.primary), winningSnapshot);
    assert.equal(third.backup, before.primary);
    assert.deepEqual(await record(page, "auto"), auto);
    const retried = saved(await operate(loser, "save", "manual", 1), 4);
    const fourth = await record(page, "manual");
    assert.deepEqual(JSON.parse(fourth.primary), retried);
    assert.equal(fourth.backup, third.primary);
    console.log("PASS concurrent same-slot writes give one generation 3; explicit retry gives generation 4");

    const [manualWrite, autoWrite] = await Promise.all([
        operate(page, "save", "manual", 2),
        operate(other, "save", "auto", 1),
    ]);
    const fifth = await record(page, "manual");
    const rotatedAuto = await record(page, "auto");
    assert.deepEqual(JSON.parse(fifth.primary), saved(manualWrite, 5));
    assert.equal(fifth.backup, fourth.primary);
    assert.deepEqual(JSON.parse(rotatedAuto.primary), saved(autoWrite, 2));
    assert.equal(rotatedAuto.backup, auto.primary);
    console.log("PASS simultaneous writes to different slots both commit and rotate their own backup");

    const damaged = { ...fifth, primary: "{broken" };
    await record(page, "manual", damaged);
    const recovered = status(await operate(other, "load", "manual"), "recovered");
    assert.equal(recovered.recovery_reason, "json");
    assert.deepEqual(recovered.snapshot, retried);
    assert.deepEqual(await record(page, "manual"), damaged);
    saved(await operate(other, "save", "manual", 2), 5);
    assert.equal((await record(page, "manual")).backup, damaged.backup);
    const future = { ...fifth, backup: '{"format_version":2}' };
    await record(page, "manual", future);
    assert.equal(status(await operate(other, "load", "manual"), "unsupported_version").version, 2);
    status(await operate(other, "save", "manual", 1), "unsupported_version");
    assert.deepEqual(await record(page, "manual"), future);
    console.log("PASS recovery retains the valid backup and an unknown version prevents overwrite");

    await other.evaluate(() => {
        const open = indexedDB.open;
        indexedDB.open = function (name, ...args) {
            if (name === "the-last-world-save") throw new DOMException("Storage blocked", "SecurityError");
            return open.call(this, name, ...args);
        };
    });
    const blocked = status(await operate(other, "save", "manual", 1), "save_unavailable");
    assert.equal(blocked.reason, "indexeddb_unavailable");
    assert.equal(blocked.storage_error, "SecurityError");
    assert.deepEqual(await record(page, "manual"), future);
    await other.evaluate(() => delete globalThis.theLastWorldSave);
    const missing = status(await operate(other, "load", "manual"), "save_unavailable");
    assert.equal(missing.reason, "missing_web_bridge");
    console.log("PASS storage denial and missing bridge fail without overwriting durable data");
    console.log("PASS one Chromium persistent profile and origin throughout");
} finally {
    await context?.close();
    await rm(profile, { recursive: true, force: true });
}
