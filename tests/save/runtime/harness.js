(() => {
    let action;
    let sequence = 0;
    const pending = new Map();

    window.proto006bHarness = {
        ready: false,
        attach(callback) {
            action = callback;
            this.ready = true;
        },
        run(operation, slot, value = 0, toTown = false) {
            return new Promise((resolve) => {
                const id = ++sequence;
                pending.set(id, resolve);
                action(id, operation, slot, value, toTown);
            });
        },
        report(id, json) {
            const resolve = pending.get(id);
            pending.delete(id);
            resolve(JSON.parse(json));
        },
    };
})();
