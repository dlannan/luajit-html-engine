// Timers, requestAnimationFrame, and performance.now() for Duktape
(function(global) {
    var _timers = {};
    var _nextTimerId = 1;
    var _rafQueue = {};
    var _nextRafId = 1;
    var _startEpoch = new Date().getTime();

    function now() {
        return new Date().getTime();
    }

    function updateTimer(id) {
        var t = _timers[id];
        if (!t) return;
        try {
            t.fn();
        } catch (e) {
            print_error("Timer error: " + e);
        }
        if (t.repeat) {
            t.time = now() + t.delay;
            lj_reptimer(String(id), t.time);
        } else {
            delete _timers[id];
            lj_deltimer(id);
        }
    }

    function runTimers() {
        var current = now();
        for (var id in _timers) {
            if (_timers.hasOwnProperty(id)) {
                var t = _timers[id];
                if (t && t.time <= current) {
                    updateTimer(id);
                }
            }
        }
    }

    function runRAF() {
        var current = _rafQueue;
        _rafQueue = {};
        var ts = now() - _startEpoch;
        for (var id in current) {
            if (current.hasOwnProperty(id) && typeof current[id] === "function") {
                try { current[id](ts); } catch (e) { print_error("rAF error: " + e); }
            }
        }
    }

    global.setTimeout = function(fn, delay) {
        var id = _nextTimerId++;
        var d = Math.max(0, Number(delay) || 0);
        _timers[id] = { fn: fn, time: now() + d, delay: d, repeat: false };
        lj_newtimer(id, _timers[id].time, d, false);
        return id;
    };

    global.setInterval = function(fn, delay) {
        var id = _nextTimerId++;
        var d = Math.max(1, Number(delay) || 1);
        _timers[id] = { fn: fn, time: now() + d, delay: d, repeat: true };
        lj_newtimer(id, _timers[id].time, d, true);
        return id;
    };

    global.clearTimeout = function(id) {
        delete _timers[id];
        lj_deltimer(id);
    };
    global.clearInterval = global.clearTimeout;

    global.requestAnimationFrame = function(cb) {
        var id = _nextRafId++;
        _rafQueue[id] = cb;
        return id;
    };
    global.cancelAnimationFrame = function(id) {
        delete _rafQueue[id];
    };

    global.performance = {
        now: function() { return now() - _startEpoch; }
    };

    global.updateTimer = updateTimer;
    global.runTimers   = runTimers;
    global._lj_runRAF  = runRAF;
})(typeof window !== "undefined" ? window : this);
