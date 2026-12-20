// Web Storage API (localStorage & sessionStorage) backed by LuaJIT bridge
(function(global) {
    function createStorage(kind) {
        var keysCache = [];
        return {
            getItem: function(key) {
                return dt_storageGet(kind, String(key));
            },
            setItem: function(key, value) {
                var k = String(key);
                if (keysCache.indexOf(k) === -1) keysCache.push(k);
                dt_storageSet(kind, k, String(value));
            },
            removeItem: function(key) {
                var k = String(key);
                var idx = keysCache.indexOf(k);
                if (idx !== -1) keysCache.splice(idx, 1);
                dt_storageRemove(kind, k);
            },
            clear: function() {
                keysCache = [];
                dt_storageClear(kind);
            },
            key: function(index) {
                return keysCache[index] !== undefined ? keysCache[index] : null;
            },
            get length() {
                return keysCache.length;
            }
        };
    }

    global.localStorage   = createStorage("local");
    global.sessionStorage = createStorage("session");
})(typeof window !== "undefined" ? window : this);
