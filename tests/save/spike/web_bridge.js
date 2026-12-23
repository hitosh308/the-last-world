// Loaded inside the pinned Godot template's Emscripten module, only for the isolated export.
const proto006InitFS = GodotFS.init;
let proto006OwnsStorage = false;
GodotFS.init = async (paths) => {
    // Acquire ownership before hydrating IDBFS so another tab cannot open a stale writable view.
    if (!navigator.locks) return;
    try {
        proto006OwnsStorage = await new Promise((resolve, reject) => {
            navigator.locks.request("proto-006a-save-spike", { ifAvailable: true }, (lock) => {
                resolve(Boolean(lock));
                // The browser releases the lock when this document goes away.
                if (lock) return new Promise(() => {});
            }).catch(reject);
        });
    } catch {
        return;
    }
    if (proto006OwnsStorage) await proto006InitFS(paths);
};

// The engine normally schedules an unacknowledged sync. In this copy only, publish
// explicitly so failed transactions cannot be retried after reporting a failure.
GodotFS.sync = () => Promise.resolve();

globalThis.proto006Storage = {
    reason() {
        if (!proto006OwnsStorage) return "storage_lock_unavailable";
        if (!GodotFS.is_persistent()) return "indexeddb_unavailable";
        return "";
    },

    commit(directory, slot, done) {
        const reason = this.reason();
        if (reason) return done(reason);
        if (!/^\/userfs\/(?:[^/]+\/)*proto-006$/.test(directory) || !["manual", "auto"].includes(slot)) {
            return done("invalid_storage_path");
        }

        const ancestors = [];
        let parent = "/userfs";
        for (const component of directory.slice(parent.length + 1).split("/")) {
            parent += "/" + component;
            ancestors.push(parent);
        }
        const primary = directory + "/" + slot + ".json";
        const backup = directory + "/" + slot + ".bak.json";
        const files = [...ancestors, primary];
        const hasBackup = FS.analyzePath(backup).exists;
        if (hasBackup) files.push(backup);

        const entries = [];
        for (const path of files) {
            let failure;
            IDBFS.loadLocalEntry(path, (error, entry) => {
                failure = error;
                if (!error) entries.push([path, entry]);
            });
            if (failure) return done("file_read_failed: " + failure);
        }

        // Keep the usual IDBFS layout (the stock loader hydrates it). A single transaction
        // covers both generations. Let request errors abort the whole transaction by default.
        IDBFS.getDB("/userfs", (error, db) => {
            if (error) return done("indexeddb_open_failed: " + error);
            let transaction;
            try {
                transaction = db.transaction(IDBFS.DB_STORE_NAME, "readwrite", { durability: "strict" });
                let requestError;
                transaction.onerror = (event) => { requestError = event.target.error; };
                transaction.onabort = () => done("indexeddb_commit_failed: " + (transaction.error || requestError));
                transaction.oncomplete = () => done("");
                const store = transaction.objectStore(IDBFS.DB_STORE_NAME);
                for (const [path, entry] of entries) store.put(entry, path);
                if (!hasBackup) store.delete(backup);
            } catch (error) {
                if (transaction) {
                    transaction.onabort = () => done("indexeddb_commit_failed: " + error);
                    transaction.abort();
                } else {
                    done("indexeddb_commit_failed: " + error);
                }
            }
        });
    },

    report(json, message) {
        globalThis.proto006Result = { ...JSON.parse(json), message };
    },
};
