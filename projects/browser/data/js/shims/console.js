// ES5-safe Console API Shim for Duktape -> LuaJIT bridge
(function(global) {
    var _timers = {};

    function formatArgs(args) {
        var out = [];
        for (var i = 0; i < args.length; i++) {
            var v = args[i];
            if (typeof v === "object" && v !== null) {
                try { out.push(JSON.stringify(v)); } catch (e) { out.push(String(v)); }
            } else {
                out.push(String(v));
            }
        }
        return out.join(" ");
    }

    global.console = {
        log: function()   { print(formatArgs(arguments)); },
        info: function()  { print("[INFO] " + formatArgs(arguments)); },
        debug: function() { print("[DEBUG] " + formatArgs(arguments)); },
        warn: function()  { print_warn(formatArgs(arguments)); },
        error: function() { print_error(formatArgs(arguments)); },
        assert: function(cond) {
            if (!cond) {
                var rest = Array.prototype.slice.call(arguments, 1);
                print_error("Assertion failed: " + formatArgs(rest));
            }
        },
        time: function(label) {
            _timers[label || "default"] = new Date().getTime();
        },
        timeEnd: function(label) {
            var k = label || "default";
            if (_timers[k] !== undefined) {
                var dt = new Date().getTime() - _timers[k];
                delete _timers[k];
                print(k + ": " + dt + "ms");
            }
        },
        table: function(data) {
            print(formatArgs([data]));
        }
    };
})(typeof window !== "undefined" ? window : this);
