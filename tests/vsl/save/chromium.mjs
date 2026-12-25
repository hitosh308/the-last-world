import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import { join } from "node:path";
import { createServer } from "node:http";
import { createRequire } from "node:module";

const require = createRequire(new URL("../../../scripts/browser/package.json", import.meta.url));
const { chromium } = require("playwright");
const vsl = await readFile(new URL("../../../assets/save/indexed_db_vsl.js", import.meta.url));
const legacy = await readFile(new URL("../../../assets/save/indexed_db.js", import.meta.url));
const probeDirectory = process.env.VSL_SAVE_WEB_DIR;
const probeContent = { "index.html": "text/html", "index.js": "text/javascript",
    "index.audio.worklet.js": "text/javascript", "index.audio.position.worklet.js": "text/javascript",
    "index.png": "image/png", "index.icon.png": "image/png", "index.apple-touch-icon.png": "image/png",
    "index.wasm": "application/wasm", "index.pck": "application/octet-stream" };
const server = createServer(async (request, response) => {
    if (probeDirectory && request.url.startsWith("/probe/")) {
        const file = request.url.slice("/probe/".length);
        try {
            const content = Object.hasOwn(probeContent, file)
                ? await readFile(join(probeDirectory, file)) : null;
            if (content) {
                response.writeHead(200, { "Content-Type": probeContent[file] });
                response.end(content);
                return;
            }
        } catch {
            response.writeHead(404).end();
            return;
        }
    }
    if (/^\/(?:probe\/)?indexed_db(?:_vsl)?\.js$/.test(request.url)) {
        response.writeHead(200, { "Content-Type": "text/javascript" });
        response.end(request.url.endsWith("indexed_db_vsl.js") ? vsl : legacy);
        return;
    }
    response.writeHead(200, { "Content-Type": "text/html" });
    response.end('<!doctype html><script src="/indexed_db_vsl.js"></script><script src="/indexed_db.js"></script>');
});
await new Promise((resolve) => server.listen(0, "127.0.0.1", resolve));
const origin = "http://127.0.0.1:" + server.address().port;
const empty = { primary: null, backup: null };
const first = { primary: '{"generation":1}', backup: null };
const second = { primary: '{"generation":2}', backup: first.primary };
let passed = 0;
let browser;

function check(actual, expected, description) {
    assert.deepEqual(actual, expected, description);
    passed += 1;
    console.log("PASS: " + description);
}

function request(page, slot, expected = null, replacement = null, bridge = "theLastWorldVslSave") {
    return page.evaluate(({ slot, expected, replacement, bridge }) => new Promise((resolve) => {
        window[bridge].request(replacement === null ? "read" : "commit", slot,
            JSON.stringify(expected), JSON.stringify(replacement), (payload) => resolve(JSON.parse(payload)));
    }), { slot, expected, replacement, bridge });
}

try {
    browser = await chromium.launch({ executablePath: process.env.BROWSER_EXECUTABLE || "/usr/bin/chromium" });
    const context = await browser.newContext();
    const tabA = await context.newPage();
    const tabB = await context.newPage();
    await Promise.all([tabA.goto(origin), tabB.goto(origin + "/different/path/")]);
    check(await tabA.evaluate(() => window.theLastWorldVslSave.version), 1, "Fixed bridge API version");
    check(await tabA.evaluate(() => indexedDB.databases()), [], "Storage opens on demand");
    const old = { primary: "old trial", backup: "old backup" };
    check(await request(tabA, "manual", empty, old, "theLastWorldSave"), { status: "ok" }, "Seed real PROTO-006 storage");
    check(await request(tabA, "auto"), { status: "ok", pair: empty }, "Empty VSL IndexedDB slot");
    check((await request(tabA, "vsl:manual")).reason, "invalid_web_request", "Reject raw database key");
    check((await request(tabA, "../manual")).reason, "invalid_web_request", "Reject an arbitrary path");
    check((await request(tabA, "manual", {}, first)).reason, "invalid_web_pair", "Require both raw CAS fields");
    check((await request(tabA, "manual", empty, { ...first, primary: "あ".repeat(350_000) })).reason,
        "file_too_large", "Enforce 1 MiB of UTF-8 bytes on a new generation");

    // Observe actual transaction completion. The callback must be after that event.
    const order = await tabA.evaluate(({ first, empty }) => new Promise((resolve) => {
        const events = [];
        const original = IDBDatabase.prototype.transaction;
        IDBDatabase.prototype.transaction = function (...args) {
            const tx = original.apply(this, args);
            if (tx.mode === "readwrite") {
                events.push(tx.durability);
                tx.addEventListener("complete", () => events.push("complete"));
            }
            return tx;
        };
        window.theLastWorldVslSave.request("commit", "manual", JSON.stringify(empty), JSON.stringify(first), (payload) => {
            IDBDatabase.prototype.transaction = original;
            events.push(JSON.parse(payload).status);
            resolve(events);
        });
    }), { first, empty });
    check(order, ["strict", "complete", "ok"], "Real strict transaction oncomplete precedes bridge success");
    check(await request(tabB, "manual"), { status: "ok", pair: first }, "Same-origin tabs share the slot across URL paths");
    check(await request(tabB, "auto"), { status: "ok", pair: empty }, "Manual and auto use separate IndexedDB keys");
    check(await request(tabB, "auto", empty, first), { status: "ok" }, "Write independent auto generation");

    const alternate = { ...second, primary: '{"generation":2,"alternate":true}' };
    const outcomes = await Promise.all([request(tabA, "manual", first, second), request(tabB, "manual", first, alternate)]);
    check(outcomes.map(({ status }) => status).sort(), ["concurrent_write", "ok"], "Two real tabs race and exactly one CAS wins");
    const winner = outcomes[0].status === "ok" ? second : alternate;
    check(await request(tabA, "manual"), { status: "ok", pair: winner }, "CAS loser does not overwrite either winning generation");
    const casWithStaleBackup = { primary: winner.primary, backup: null };
    check(await request(tabB, "manual", casWithStaleBackup, second), { status: "concurrent_write" },
        "CAS includes backup even when primary matches");
    await tabA.reload();
    check(await request(tabA, "manual"), { status: "ok", pair: winner }, "Read persisted pair after page reload");

    const dbRows = await tabA.evaluate(async () => {
        const databases = (await indexedDB.databases()).sort((a, b) => a.name.localeCompare(b.name));
        const list = await new Promise((resolve, reject) => {
            const opening = indexedDB.open("the-last-world-vsl-save", 1);
            opening.onerror = () => reject(opening.error);
            opening.onsuccess = () => {
                const db = opening.result;
                const tx = db.transaction("vsl_slots", "readonly");
                const keys = tx.objectStore("vsl_slots").getAllKeys();
                tx.oncomplete = () => {
                    db.close();
                    resolve(keys.result);
                };
            };
        });
        return { databases, list };
    });
    check(dbRows.databases.map(({ name, version }) => [name, version]),
        [["the-last-world-save", 1], ["the-last-world-vsl-save", 1]], "VSL and PROTO-006 use isolated v1 databases");
    check(dbRows.list, ["vsl:auto", "vsl:manual"], "Only the two fixed VSL records are present");
    check(await request(tabA, "manual", null, null, "theLastWorldSave"), { status: "ok", pair: old }, "VSL writes leave PROTO-006 intact");

    // Inject abort after a real put has been queued. IndexedDB must roll it back.
    await tabB.evaluate(() => {
        const original = IDBObjectStore.prototype.put;
        IDBObjectStore.prototype.put = function (...args) {
            const put = original.apply(this, args);
            this.transaction.abort();
            return put;
        };
    });
    check((await request(tabB, "manual", winner, second)).reason, "indexeddb_transaction_aborted",
        "Injected abort of a real IndexedDB write reports failure");
    check(await request(tabA, "manual"), { status: "ok", pair: winner }, "IndexedDB abort preserves the winning pair");
    await tabB.reload();

    // Use a fresh storage partition so IndexedDB has no cached write allowance.
    const limited = await browser.newContext();
    const quotaTab = await limited.newPage();
    await quotaTab.goto(origin);
    const cdp = await limited.newCDPSession(quotaTab);
    await cdp.send("Storage.overrideQuotaForOrigin", { origin, quotaSize: 4096 });
    const large = { primary: "a".repeat(512 * 1024), backup: null };
    check((await request(quotaTab, "manual", empty, large)).reason, "indexeddb_quota_exceeded",
        "Real Chromium quota rejects the transaction");
    check(await request(quotaTab, "manual"), { status: "ok", pair: empty }, "Quota failure leaves no partial pair");
    await limited.close();

    await tabB.evaluate(() => {
        const original = IDBDatabase.prototype.transaction;
        IDBDatabase.prototype.transaction = function (...args) {
            return original.call(this, args[0], args[1], { durability: "relaxed" });
        };
    });
    check((await request(tabB, "manual", winner, second)).reason, "indexeddb_durability_unavailable",
        "Injected missing strict durability refuses even a supported write");
    await tabB.reload();
    await tabB.evaluate(() => {
        IDBFactory.prototype.open = () => { throw new DOMException("disabled", "SecurityError"); };
    });
    check((await request(tabB, "manual")).reason, "indexeddb_open_failed", "Injected open exception is reported");
    await tabB.reload();
    await tabB.evaluate(() => {
        IDBFactory.prototype.open = () => {
            const opening = {};
            queueMicrotask(() => opening.onblocked());
            return opening;
        };
    });
    check((await request(tabB, "manual")).reason, "indexeddb_blocked", "Injected blocked open returns a distinct result");
    check(await request(tabA, "manual"), { status: "ok", pair: winner }, "Bridge failures leave the winning pair intact");
    await tabA.evaluate(() => new Promise((resolve, reject) => {
        const opening = indexedDB.open("the-last-world-vsl-save", 1);
        opening.onerror = () => reject(opening.error);
        opening.onsuccess = () => {
            const db = opening.result;
            const tx = db.transaction("vsl_slots", "readwrite");
            tx.objectStore("vsl_slots").put({ primary: 42, backup: null }, "vsl:auto");
            tx.oncomplete = () => {
                db.close();
                resolve();
            };
        };
    }));
    check(await request(tabA, "auto"), { status: "corrupt", reason: "indexeddb_record_invalid" },
        "A malformed real IndexedDB record is distinct from an I/O failure");
    check((await request(tabA, "auto", empty, first)).status, "corrupt",
        "Commit cannot overwrite a malformed IndexedDB record as if it were empty");
    const storagePassed = passed;
    console.log("VSL CHROMIUM INDEXEDDB: " + storagePassed + " passed");
    if (probeDirectory) {
        const wasmContext = await browser.newContext();
        const page = await wasmContext.newPage();
        page.on("pageerror", (error) => console.error(error));
        page.on("console", (message) => {
            if (message.type() === "error") console.error(message.text());
        });
        await page.goto(origin + "/probe/index.html");
        await page.waitForFunction(() => typeof window.vslSaveProbe === "string", undefined, { timeout: 15_000 });
        const result = await page.evaluate(() => JSON.parse(window.vslSaveProbe));
        for (const key of ["fixture", "initialize", "missing_bridge", "empty", "first_commit",
            "lost_callback", "readback", "roundtrip", "independent_auto"]) {
            check(result[key], true, "Real Godot Web adapter: " + key);
        }
        console.log("VSL GODOT WEB: " + (passed - storagePassed) + " passed");
    }
} finally {
    await browser?.close();
    await new Promise((resolve) => server.close(resolve));
}
