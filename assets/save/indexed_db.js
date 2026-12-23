(() => {
    "use strict";

    const database = "the-last-world-save";
    const storeName = "slots";
    const empty = { primary: null, backup: null };

    function unavailable(reason, error) {
        const result = { status: "save_unavailable", reason };
        if (error?.name) result.storage_error = error.name;
        return result;
    }

    function openDatabase() {
        return new Promise((resolve, reject) => {
            const request = indexedDB.open(database, 1);
            let blocked = false;
            request.onblocked = () => {
                blocked = true;
                reject(new DOMException("Save database is blocked", "InvalidStateError"));
            };
            request.onerror = () => reject(request.error);
            request.onupgradeneeded = () => request.result.createObjectStore(storeName);
            request.onsuccess = () => {
                const db = request.result;
                if (blocked) {
                    db.close();
                    return;
                }
                db.onversionchange = () => db.close();
                resolve(db);
            };
        });
    }

    function validPair(pair) {
        return pair !== null && typeof pair === "object"
            && [pair.primary, pair.backup].every((text) => text === null || typeof text === "string");
    }

    function transact(db, slot, expected, replacement) {
        const write = replacement !== null;
        return new Promise((resolve, reject) => {
            const transaction = write
                ? db.transaction(storeName, "readwrite", { durability: "strict" })
                : db.transaction(storeName, "readonly");
            let result;
            let writeError;
            transaction.oncomplete = () => resolve(result);
            transaction.onabort = () => reject(writeError ?? transaction.error ?? new DOMException("", "AbortError"));
            if (write && transaction.durability !== "strict") {
                result = unavailable("indexeddb_durability_unavailable");
                return;
            }

            const store = transaction.objectStore(storeName);
            const read = store.get(slot);
            read.onsuccess = () => {
                const current = read.result === undefined ? empty : read.result;
                if (!validPair(current)) {
                    result = unavailable("indexeddb_record_invalid");
                } else if (!write) {
                    result = { status: "ok", pair: current };
                } else if (current.primary !== expected.primary || current.backup !== expected.backup) {
                    result = unavailable("concurrent_write");
                } else {
                    try {
                        store.put(replacement, slot);
                        result = { status: "ok" };
                    } catch (error) {
                        writeError = error;
                        transaction.abort();
                    }
                }
            };
        });
    }

    async function request(action, slot, expected, replacement, deliver) {
        // This asynchronous boundary also covers immediate open failures.
        const result = await run(action, slot, expected, replacement);
        deliver(JSON.stringify(result));
    }

    async function run(action, slot, expected, replacement) {
        if (!["manual", "auto"].includes(slot) || !["read", "commit"].includes(action)) {
            return unavailable("invalid_web_request");
        }
        const write = action === "commit";
        let db;
        try {
            db = await openDatabase();
        } catch (error) {
            return unavailable("indexeddb_unavailable", error);
        }
        try {
            return await transact(db, slot, JSON.parse(expected), write ? JSON.parse(replacement) : null);
        } catch (error) {
            return unavailable(write ? "indexeddb_commit_failed" : "indexeddb_read_failed", error);
        } finally {
            db.close();
        }
    }

    window.theLastWorldSave = { version: 1, request };
})();
