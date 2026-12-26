// Timers, requestAnimationFrame, queueMicrotask, and Performance API for Duktape (ES5)
(function(global) {
    var _timers = {};
    var _nextTimerId = 1;
    var _rafQueue = {};
    var _nextRafId = 1;
    var _startEpoch = new Date().getTime();
    var _perfEntries = [];

    function now() {
        return new Date().getTime();
    }

    function updateTimer(id) {
        var t = _timers[id];
        if (!t) return;
        try {
            if (typeof t.fn === "function") {
                t.fn.apply(global, t.args || []);
            } else if (typeof t.fn === "string") {
                (0, eval)(t.fn);
            }
        } catch (e) {
            if (typeof print_error === "function") print_error("Timer error: " + e);
        }
        if (t.repeat) {
            t.time = now() + t.delay;
            if (typeof lj_reptimer === "function") lj_reptimer(String(id), t.time);
        } else {
            delete _timers[id];
            if (typeof lj_deltimer === "function") lj_deltimer(id);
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
                try { current[id](ts); } catch (e) {
                    if (typeof print_error === "function") print_error("rAF error: " + e);
                }
            }
        }
    }

    global.setTimeout = function(fn, delay) {
        var id = _nextTimerId++;
        var d = Math.max(0, Number(delay) || 0);
        var args = Array.prototype.slice.call(arguments, 2);
        _timers[id] = { fn: fn, args: args, time: now() + d, delay: d, repeat: false };
        if (typeof lj_newtimer === "function") lj_newtimer(id, _timers[id].time, d, false);
        return id;
    };

    global.setInterval = function(fn, delay) {
        var id = _nextTimerId++;
        var d = Math.max(1, Number(delay) || 1);
        var args = Array.prototype.slice.call(arguments, 2);
        _timers[id] = { fn: fn, args: args, time: now() + d, delay: d, repeat: true };
        if (typeof lj_newtimer === "function") lj_newtimer(id, _timers[id].time, d, true);
        return id;
    };

    global.clearTimeout = function(id) {
        delete _timers[id];
        if (typeof lj_deltimer === "function") lj_deltimer(id);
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

    global.queueMicrotask = function(cb) {
        if (typeof cb === "function") {
            global.setTimeout(cb, 0);
        }
    };

    var navTiming = {
        navigationStart: _startEpoch,
        unloadEventStart: 0,
        unloadEventEnd: 0,
        redirectStart: 0,
        redirectEnd: 0,
        fetchStart: _startEpoch,
        domainLookupStart: _startEpoch,
        domainLookupEnd: _startEpoch,
        connectStart: _startEpoch,
        connectEnd: _startEpoch,
        secureConnectionStart: 0,
        requestStart: _startEpoch,
        responseStart: _startEpoch,
        responseEnd: _startEpoch,
        domLoading: _startEpoch,
        domInteractive: _startEpoch,
        domContentLoadedEventStart: _startEpoch,
        domContentLoadedEventEnd: _startEpoch,
        domComplete: _startEpoch,
        loadEventStart: _startEpoch,
        loadEventEnd: _startEpoch
    };

    global.performance = {
        timeOrigin: _startEpoch,
        timing: navTiming,
        navigation: { type: 0, redirectCount: 0 },
        now: function() { return now() - _startEpoch; },
        mark: function(name) {
            _perfEntries.push({ name: String(name), entryType: "mark", startTime: now() - _startEpoch, duration: 0 });
        },
        measure: function(name) {
            _perfEntries.push({ name: String(name), entryType: "measure", startTime: now() - _startEpoch, duration: 0 });
        },
        clearMarks: function(name) {
            if (!name) { _perfEntries = _perfEntries.filter(function(e) { return e.entryType !== "mark"; }); }
        },
        clearMeasures: function(name) {
            if (!name) { _perfEntries = _perfEntries.filter(function(e) { return e.entryType !== "measure"; }); }
        },
        getEntries: function() { return _perfEntries.slice(); },
        getEntriesByType: function(t) {
            var out = [];
            for (var i = 0; i < _perfEntries.length; i++) {
                if (_perfEntries[i].entryType === t) out.push(_perfEntries[i]);
            }
            return out;
        },
        getEntriesByName: function(n) {
            var out = [];
            for (var i = 0; i < _perfEntries.length; i++) {
                if (_perfEntries[i].name === n) out.push(_perfEntries[i]);
            }
            return out;
        }
    };

    global.updateTimer = updateTimer;
    global.runTimers   = runTimers;
    global._lj_runRAF  = runRAF;
})(typeof window !== "undefined" ? window : this);
