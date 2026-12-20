// Expanded XMLHttpRequest Shim wired to LuaJIT htmlnet.lua
(function(global) {
    function FakeXHR() {
        this.readyState = 0;
        this.status = 0;
        this.statusText = "";
        this.responseText = "";
        this.response = "";
        this.responseType = "";
        this._headers = {};
        this._responseHeaders = {};
        this.onreadystatechange = null;
        this.onload = null;
        this.onerror = null;
        this._method = "GET";
        this._url = "";
        this._body = null;
    }

    FakeXHR.prototype.open = function(method, url, async) {
        this._method = (method || "GET").toUpperCase();
        this._url = url;
        this.readyState = 1;
        if (this.onreadystatechange) this.onreadystatechange();
    };

    FakeXHR.prototype.setRequestHeader = function(header, value) {
        this._headers[String(header).toLowerCase()] = String(value);
    };

    FakeXHR.prototype.getResponseHeader = function(header) {
        return this._responseHeaders[String(header).toLowerCase()] || null;
    };

    FakeXHR.prototype.getAllResponseHeaders = function() {
        var result = "";
        for (var key in this._responseHeaders) {
            if (this._responseHeaders.hasOwnProperty(key)) {
                result += key + ": " + this._responseHeaders[key] + "\r\n";
            }
        }
        return result;
    };

    FakeXHR.prototype.send = function(data) {
        var self = this;
        self._body = data !== undefined && data !== null ? String(data) : null;
        self.readyState = 2;
        if (self.onreadystatechange) self.onreadystatechange();

        self._requestId = lj_loadurl(self, function(respText, status, statusText, hdrJson) {
            self.readyState = 4;
            self.status = typeof status === "number" ? status : 200;
            self.statusText = statusText || (self.status === 200 ? "OK" : "Error");
            self.responseText = respText || "";
            self.response = self.responseText;
            if (hdrJson) {
                try { self._responseHeaders = JSON.parse(hdrJson); } catch (e) {}
            }
            if (self.onreadystatechange) self.onreadystatechange();
            if (self.status >= 200 && self.status < 400) {
                if (self.onload) self.onload();
            } else {
                if (self.onerror) self.onerror(new Error("HTTP " + self.status));
            }
        });
    };

    global.XMLHttpRequest = FakeXHR;
})(typeof window !== "undefined" ? window : this);
