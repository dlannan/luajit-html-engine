// ES5 Promise, Headers, Response, URL, URLSearchParams, and Fetch API for Duktape
(function(global) {
    // 1. Minimal Promise/A+ polyfill (ES5-compatible for Duktape)
    if (typeof global.Promise !== "function") {
        function SimplePromise(executor) {
            this._state = "pending";
            this._value = undefined;
            this._handlers = [];
            var self = this;

            function settle(state, val) {
                if (self._state !== "pending") return;
                if (state === "fulfilled" && val && typeof val.then === "function") {
                    val.then(function(v) { settle("fulfilled", v); }, function(e) { settle("rejected", e); });
                    return;
                }
                self._state = state;
                self._value = val;
                for (var i = 0; i < self._handlers.length; i++) {
                    self._handle(self._handlers[i]);
                }
                self._handlers = [];
            }

            try {
                executor(
                    function(v) { settle("fulfilled", v); },
                    function(e) { settle("rejected", e); }
                );
            } catch (err) {
                settle("rejected", err);
            }
        }

        SimplePromise.prototype._handle = function(h) {
            if (this._state === "pending") {
                this._handlers.push(h);
                return;
            }
            var cb = this._state === "fulfilled" ? h.onFulfilled : h.onRejected;
            if (typeof cb !== "function") {
                (this._state === "fulfilled" ? h.resolve : h.reject)(this._value);
                return;
            }
            try {
                h.resolve(cb(this._value));
            } catch (e) {
                h.reject(e);
            }
        };

        SimplePromise.prototype.then = function(onFulfilled, onRejected) {
            var self = this;
            return new SimplePromise(function(resolve, reject) {
                self._handle({ onFulfilled: onFulfilled, onRejected: onRejected, resolve: resolve, reject: reject });
            });
        };

        SimplePromise.prototype["catch"] = function(onRejected) {
            return this.then(null, onRejected);
        };

        SimplePromise.resolve = function(v) {
            return new SimplePromise(function(res) { res(v); });
        };
        SimplePromise.reject = function(e) {
            return new SimplePromise(function(_, rej) { rej(e); });
        };
        SimplePromise.all = function(list) {
            return new SimplePromise(function(resolve, reject) {
                if (!list || list.length === 0) return resolve([]);
                var out = new Array(list.length);
                var rem = list.length;
                for (var i = 0; i < list.length; i++) {
                    (function(idx) {
                        SimplePromise.resolve(list[idx]).then(function(v) {
                            out[idx] = v;
                            if (--rem === 0) resolve(out);
                        }, reject);
                    })(i);
                }
            });
        };

        global.Promise = SimplePromise;
    }

    // 2. Headers & Response
    function Headers(init) {
        this._map = {};
        if (init && typeof init === "object") {
            for (var k in init) {
                if (init.hasOwnProperty(k)) this._map[k.toLowerCase()] = String(init[k]);
            }
        }
    }
    Headers.prototype.get = function(name) { return this._map[String(name).toLowerCase()] || null; };
    Headers.prototype.set = function(name, val) { this._map[String(name).toLowerCase()] = String(val); };
    Headers.prototype.has = function(name) { return this._map.hasOwnProperty(String(name).toLowerCase()); };

    function Response(body, init) {
        init = init || {};
        this._body = body || "";
        this.status = init.status !== undefined ? init.status : 200;
        this.statusText = init.statusText || "OK";
        this.ok = this.status >= 200 && this.status < 300;
        this.headers = new Headers(init.headers);
        this.url = init.url || "";
    }
    Response.prototype.text = function() { return Promise.resolve(this._body); };
    Response.prototype.json = function() {
        var self = this;
        return new Promise(function(resolve, reject) {
            try { resolve(JSON.parse(self._body)); } catch (e) { reject(e); }
        });
    };

    // 3. URLSearchParams & URL
    function URLSearchParams(init) {
        this._pairs = [];
        if (typeof init === "string") {
            var q = init.charAt(0) === "?" ? init.slice(1) : init;
            if (q.length > 0) {
                var parts = q.split("&");
                for (var i = 0; i < parts.length; i++) {
                    var kv = parts[i].split("=");
                    this._pairs.push([decodeURIComponent(kv[0] || ""), decodeURIComponent(kv[1] || "")]);
                }
            }
        }
    }
    URLSearchParams.prototype.get = function(k) {
        for (var i = 0; i < this._pairs.length; i++) {
            if (this._pairs[i][0] === k) return this._pairs[i][1];
        }
        return null;
    };
    URLSearchParams.prototype.set = function(k, v) {
        for (var i = 0; i < this._pairs.length; i++) {
            if (this._pairs[i][0] === k) { this._pairs[i][1] = String(v); return; }
        }
        this._pairs.push([String(k), String(v)]);
    };
    URLSearchParams.prototype.toString = function() {
        var out = [];
        for (var i = 0; i < this._pairs.length; i++) {
            out.push(encodeURIComponent(this._pairs[i][0]) + "=" + encodeURIComponent(this._pairs[i][1]));
        }
        return out.join("&");
    };

    function URL(urlStr) {
        this.href = String(urlStr || "");
        var m = this.href.match(/^([a-zA-Z][a-zA-Z0-9+.-]*:)\/\/([^\/?#]+)?([^?#]*)(\?[^#]*)?(#.*)?$/);
        this.protocol = m ? m[1] : "";
        this.host     = m && m[2] ? m[2] : "";
        this.pathname = m && m[3] ? m[3] : this.href;
        this.search   = m && m[4] ? m[4] : "";
        this.hash     = m && m[5] ? m[5] : "";
        this.searchParams = new URLSearchParams(this.search);
    }

    // 4. fetch(url, options)
    global.fetch = function(url, options) {
        options = options || {};
        return new Promise(function(resolve, reject) {
            var xhr = new XMLHttpRequest();
            xhr.open(options.method || "GET", url, true);
            if (options.headers) {
                for (var k in options.headers) {
                    if (options.headers.hasOwnProperty(k)) xhr.setRequestHeader(k, options.headers[k]);
                }
            }
            xhr.onreadystatechange = function() {
                if (xhr.readyState === 4) {
                    resolve(new Response(xhr.responseText, {
                        status: xhr.status,
                        statusText: xhr.statusText,
                        headers: xhr._responseHeaders,
                        url: url
                    }));
                }
            };
            xhr.send(options.body || null);
        });
    };

    global.Headers         = Headers;
    global.Response        = Response;
    global.URL             = URL;
    global.URLSearchParams = URLSearchParams;
})(typeof window !== "undefined" ? window : this);
