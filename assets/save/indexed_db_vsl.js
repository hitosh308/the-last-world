(() => {
    "use strict";

    const database = "the-last-world-vsl-save";
    const storeName = "vsl_slots";
    const empty = { primary: null, backup: null };
    const maxBytes = 1024 * 1024;

    const unavailable = (reason) => ({ status: "save_unavailable", reason });

    function openDatabase() {
        return new Promise((resolve, reject) => {
            const opening = window.indexedDB.open(database, 1);
            let blocked = false;
            opening.onblocked = () => {
                blocked = true;
                reject(unavailable("indexeddb_blocked"));
            };
            opening.onerror = () => reject(unavailable("indexeddb_open_failed"));
            opening.onupgradeneeded = () => {
                if (blocked) {
                    opening.transaction.abort();
                } else {
                    opening.result.createObjectStore(storeName);
                }
            };
            opening.onsuccess = () => {
                const db = opening.result;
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
        return pair !== null && typeof pair === "object" && Object.keys(pair).length === 2
            && [pair.primary, pair.backup].every((text) => text === null || typeof text === "string");
    }

    function errorResult(error, fallback) {
        return unavailable(error?.name === "QuotaExceededError" ? "indexeddb_quota_exceeded" : fallback);
    }

    function transact(db, key, expected, replacement) {
        const write = replacement !== null;
        return new Promise((resolve) => {
            let transaction;
            try {
                transaction = write
                    ? db.transaction(storeName, "readwrite", { durability: "strict" })
                    : db.transaction(storeName, "readonly");
            } catch (error) {
                const reason = write && error instanceof TypeError
                    ? "indexeddb_durability_unavailable" : "indexeddb_transaction_failed";
                resolve(errorResult(error, reason));
                return;
            }

            let result;
            let requestError;
            transaction.oncomplete = () => resolve(result);
            transaction.onabort = () => resolve(result?.status === "save_unavailable"
                ? result : errorResult(requestError ?? transaction.error, "indexeddb_transaction_aborted"));

            if (write && transaction.durability !== "strict") {
                result = unavailable("indexeddb_durability_unavailable");
                transaction.abort();
                return;
            }

            const store = transaction.objectStore(storeName);
            const read = store.get(key);
            read.onsuccess = () => {
                const current = read.result === undefined ? empty : read.result;
                if (!validPair(current)) {
                    result = { status: "corrupt", reason: "indexeddb_record_invalid" };
                } else if (!write) {
                    result = { status: "ok", pair: current };
                } else if (current.primary !== expected.primary || current.backup !== expected.backup) {
                    result = { status: "concurrent_write" };
                } else {
                    try {
                        const put = store.put(replacement, key);
                        put.onerror = () => { requestError = put.error; };
                        result = { status: "ok" };
                    } catch (error) {
                        requestError = error;
                        transaction.abort();
                    }
                }
            };
        });
    }

    async function run(action, slot, expectedJson, replacementJson) {
        if (!["manual", "auto"].includes(slot) || !["read", "commit"].includes(action)) {
            return unavailable("invalid_web_request");
        }
        let expected = null;
        let replacement = null;
        if (action === "commit") {
            try {
                expected = JSON.parse(expectedJson);
                replacement = JSON.parse(replacementJson);
            } catch {
                return unavailable("invalid_web_pair");
            }
            if (!validPair(expected) || !validPair(replacement) || replacement.primary === null) {
                return unavailable("invalid_web_pair");
            }
            const encoder = new TextEncoder();
            if ([replacement.primary, replacement.backup].some(
                (text) => text !== null && (text.length > maxBytes || encoder.encode(text).length > maxBytes))) {
                return unavailable("file_too_large");
            }
        }

        let db;
        try {
            db = await openDatabase();
        } catch (error) {
            return error?.status === "save_unavailable" ? error : unavailable("indexeddb_open_failed");
        }
        try {
            return await transact(db, "vsl:" + slot, expected, replacement);
        } catch (error) {
            return errorResult(error, "indexeddb_transaction_failed");
        } finally {
            db.close();
        }
    }

    async function request(action, slot, expectedJson, replacementJson, deliver) {
        const result = await run(action, slot, expectedJson, replacementJson);
        deliver(JSON.stringify(result));
    }

    window.theLastWorldVslSave = Object.freeze({ version: 1, request });
})();
