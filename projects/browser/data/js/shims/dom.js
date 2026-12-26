// Expanded W3C DOM Level 3/4, Location, Window, Form Controls, CSS Selector Engine,
// Events, History, Observers & Canvas2D Shim for Duktape (strict ES5)
var _cache = [];
var _nodeById = {};
var _documentNamedProps = [];

function _camelToKebab(prop) {
    return String(prop).replace(/([A-Z])/g, "-$1").toLowerCase();
}

function _kebabToCamel(str) {
    return String(str).replace(/-([a-z])/g, function(_, c) { return c.toUpperCase(); });
}

function _parseUrlParts(urlStr) {
    var href = String(urlStr || "");
    var m = href.match(/^([a-zA-Z][a-zA-Z0-9+.-]*:)\/\/([^\/?#]*)([^?#]*)(\?[^#]*)?(#.*)?$/);
    if (!m) {
        var qIdx = href.indexOf("?");
        var hIdx = href.indexOf("#");
        var search = "";
        var hash = "";
        var pathname = href;
        if (hIdx !== -1) {
            hash = href.slice(hIdx);
            pathname = href.slice(0, hIdx);
        }
        qIdx = pathname.indexOf("?");
        if (qIdx !== -1) {
            search = pathname.slice(qIdx);
            pathname = pathname.slice(0, qIdx);
        }
        return {
            href: href,
            protocol: href.indexOf("://") !== -1 ? href.slice(0, href.indexOf(":") + 1) : "file:",
            host: "",
            hostname: "",
            port: "",
            pathname: pathname || "/",
            search: search,
            hash: hash,
            origin: "null"
        };
    }
    var protocol = m[1].toLowerCase();
    var host = m[2] || "";
    var hostname = host;
    var port = "";
    var colonIdx = host.lastIndexOf(":");
    if (colonIdx !== -1 && host.indexOf("]") < colonIdx) {
        hostname = host.slice(0, colonIdx);
        port = host.slice(colonIdx + 1);
    }
    var pathname2 = m[3] && m[3].length > 0 ? m[3] : "/";
    var search2 = m[4] || "";
    var hash2 = m[5] || "";
    return {
        href: href,
        protocol: protocol,
        host: host,
        hostname: hostname,
        port: port,
        pathname: pathname2,
        search: search2,
        hash: hash2,
        origin: (protocol && host) ? (protocol + "//" + host) : "null"
    };
}

function _createLocation(initialHref) {
    var parts = _parseUrlParts(initialHref || "");
    var loc = {
        _parts: parts,
        _setUrl: function(url) {
            this._parts = _parseUrlParts(url || "");
        },
        assign: function(u) {
            var next = String(u || "");
            this._setUrl(next);
            if (typeof lj_navigate === "function") lj_navigate(next);
        },
        replace: function(u) {
            var next = String(u || "");
            this._setUrl(next);
            if (typeof lj_navigate === "function") lj_navigate(next);
        },
        reload: function() {
            if (this._parts.href && typeof lj_navigate === "function") lj_navigate(this._parts.href);
        },
        toString: function() {
            return this._parts.href;
        }
    };

    Object.defineProperty(loc, "href", {
        get: function() { return this._parts.href; },
        set: function(v) { this.assign(v); },
        enumerable: true
    });
    Object.defineProperty(loc, "protocol", {
        get: function() { return this._parts.protocol; },
        set: function(v) { this._parts.protocol = String(v || ""); },
        enumerable: true
    });
    Object.defineProperty(loc, "host", {
        get: function() { return this._parts.host; },
        set: function(v) { this._parts.host = String(v || ""); },
        enumerable: true
    });
    Object.defineProperty(loc, "hostname", {
        get: function() { return this._parts.hostname; },
        set: function(v) { this._parts.hostname = String(v || ""); },
        enumerable: true
    });
    Object.defineProperty(loc, "port", {
        get: function() { return this._parts.port; },
        set: function(v) { this._parts.port = String(v || ""); },
        enumerable: true
    });
    Object.defineProperty(loc, "pathname", {
        get: function() { return this._parts.pathname; },
        set: function(v) { this._parts.pathname = String(v || "/"); },
        enumerable: true
    });
    Object.defineProperty(loc, "search", {
        get: function() { return this._parts.search; },
        set: function(v) {
            var s = String(v || "");
            this._parts.search = (s && s.charAt(0) !== "?") ? ("?" + s) : s;
        },
        enumerable: true
    });
    Object.defineProperty(loc, "hash", {
        get: function() { return this._parts.hash; },
        set: function(v) {
            var h = String(v || "");
            this._parts.hash = (h && h.charAt(0) !== "#") ? ("#" + h) : h;
        },
        enumerable: true
    });
    Object.defineProperty(loc, "origin", {
        get: function() { return this._parts.origin; },
        enumerable: true
    });
    return loc;
}

function _createCanvas2DContext(canvasEl) {
    var ctx = {
        fillStyle: "#000000",
        strokeStyle: "#000000",
        lineWidth: 1,
        font: "14px sans-serif",
        _pathX: 0,
        _pathY: 0,
        fillRect: function(x, y, w, h) {
            dt_canvasCmd(canvasEl.luaNodeId, "fillRect", x, y, w, h, String(this.fillStyle), "");
        },
        strokeRect: function(x, y, w, h) {
            dt_canvasCmd(canvasEl.luaNodeId, "strokeRect", x, y, w, h, String(this.strokeStyle), "");
        },
        clearRect: function(x, y, w, h) {
            dt_canvasCmd(canvasEl.luaNodeId, "clearRect", x, y, w, h, "", "");
        },
        beginPath: function() {},
        closePath: function() {},
        save: function() {},
        restore: function() {},
        moveTo: function(x, y) { this._pathX = x; this._pathY = y; },
        lineTo: function(x, y) {
            dt_canvasCmd(canvasEl.luaNodeId, "line", this._pathX, this._pathY, x, y, String(this.strokeStyle), "");
            this._pathX = x; this._pathY = y;
        },
        stroke: function() {},
        fill: function() {},
        fillText: function(text, x, y) {
            dt_canvasCmd(canvasEl.luaNodeId, "fillText", x, y, 0, 0, String(this.fillStyle), String(text));
        },
        measureText: function(text) {
            return { width: String(text || "").length * 8 };
        }
    };
    return ctx;
}

// ----------------------- CSS SELECTOR MATCHER (ES5) -------------------
function _matchesCompound(el, comp) {
    if (!el || el.nodeType !== 1) return false;
    var tag = comp.match(/^[a-zA-Z_*][a-zA-Z0-9_-]*/);
    if (tag && tag[0] !== "*" && el.tagName !== tag[0].toUpperCase()) return false;

    var idMatch = comp.match(/#([a-zA-Z0-9_-]+)/);
    if (idMatch && el.getAttribute("id") !== idMatch[1]) return false;

    var clsRegex = /\.([a-zA-Z0-9_-]+)/g;
    var cm;
    while ((cm = clsRegex.exec(comp)) !== null) {
        if (!el.classList.contains(cm[1])) return false;
    }

    var attrRegex = /\[([a-zA-Z0-9_-]+)(?:([~|^$*]?=)["']?([^"'\]]*)["']?)?\]/g;
    var am;
    while ((am = attrRegex.exec(comp)) !== null) {
        var val = el.getAttribute(am[1]);
        if (val === null || val === undefined) return false;
        var op = am[2], expected = am[3];
        if (op === "="  && val !== expected) return false;
        if (op === "^=" && val.indexOf(expected) !== 0) return false;
        if (op === "$=" && val.slice(-expected.length) !== expected) return false;
        if (op === "*=" && val.indexOf(expected) === -1) return false;
        if (op === "~=" && (" " + val + " ").indexOf(" " + expected + " ") === -1) return false;
    }

    if (comp.indexOf(":first-child") !== -1) {
        if (!el.parentNode || el.parentNode.children[0] !== el) return false;
    }
    if (comp.indexOf(":last-child") !== -1) {
        if (!el.parentNode || el.parentNode.children[el.parentNode.children.length - 1] !== el) return false;
    }
    return true;
}

function _matchesSingleSelector(el, sel) {
    var trimmed = String(sel || "").trim();
    if (!trimmed) return false;
    var tokens = trimmed.replace(/\s*([>+~])\s*/g, " $1 ").split(/\s+/);
    function check(node, idx) {
        if (!node || idx < 0) return false;
        if (!_matchesCompound(node, tokens[idx])) return false;
        if (idx === 0) return true;
        var prev = tokens[idx - 1];
        if (prev === ">") {
            return check(node.parentNode, idx - 2);
        } else if (prev === "+") {
            return check(node.previousElementSibling, idx - 2);
        } else if (prev === "~") {
            var s = node.previousElementSibling;
            while (s) {
                if (check(s, idx - 2)) return true;
                s = s.previousElementSibling;
            }
            return false;
        } else {
            var p = node.parentNode;
            while (p) {
                if (check(p, idx - 1)) return true;
                p = p.parentNode;
            }
            return false;
        }
    }
    return check(el, tokens.length - 1);
}

function _matchesSelectorList(el, selectorList) {
    var parts = String(selectorList || "").split(",");
    for (var i = 0; i < parts.length; i++) {
        if (_matchesSingleSelector(el, parts[i])) return true;
    }
    return false;
}

// ----------------------- NODE -------------------
function Node(luaNodeId) {
    this.luaNodeId = luaNodeId;
    this.children = [];
    this.childNodes = this.children;
    this.parentNode = null;
    this.nodeType = 1;
    this._listeners = {};
    if (luaNodeId !== undefined && luaNodeId !== null) {
        _nodeById[luaNodeId] = this;
    }
}

Node.ELEMENT_NODE                = 1;
Node.TEXT_NODE                   = 3;
Node.COMMENT_NODE                = 8;
Node.DOCUMENT_NODE               = 9;
Node.DOCUMENT_FRAGMENT_NODE      = 11;

Object.defineProperty(Node.prototype, "parentElement", {
    get: function() { return (this.parentNode && this.parentNode.nodeType === 1) ? this.parentNode : null; }
});
Object.defineProperty(Node.prototype, "ownerDocument", {
    get: function() { return typeof document !== "undefined" ? document : null; }
});
Object.defineProperty(Node.prototype, "firstChild", {
    get: function() { return this.children.length > 0 ? this.children[0] : null; }
});
Object.defineProperty(Node.prototype, "lastChild", {
    get: function() { return this.children.length > 0 ? this.children[this.children.length - 1] : null; }
});
Object.defineProperty(Node.prototype, "firstElementChild", {
    get: function() {
        for (var i = 0; i < this.children.length; i++) {
            if (this.children[i].nodeType === 1) return this.children[i];
        }
        return null;
    }
});
Object.defineProperty(Node.prototype, "lastElementChild", {
    get: function() {
        for (var i = this.children.length - 1; i >= 0; i--) {
            if (this.children[i].nodeType === 1) return this.children[i];
        }
        return null;
    }
});
Object.defineProperty(Node.prototype, "nextSibling", {
    get: function() {
        if (!this.parentNode) return null;
        var idx = this.parentNode.children.indexOf(this);
        return (idx >= 0 && idx + 1 < this.parentNode.children.length) ? this.parentNode.children[idx + 1] : null;
    }
});
Object.defineProperty(Node.prototype, "nextElementSibling", {
    get: function() {
        var cur = this.nextSibling;
        while (cur && cur.nodeType !== 1) cur = cur.nextSibling;
        return cur;
    }
});
Object.defineProperty(Node.prototype, "previousSibling", {
    get: function() {
        if (!this.parentNode) return null;
        var idx = this.parentNode.children.indexOf(this);
        return (idx > 0) ? this.parentNode.children[idx - 1] : null;
    }
});
Object.defineProperty(Node.prototype, "previousElementSibling", {
    get: function() {
        var cur = this.previousSibling;
        while (cur && cur.nodeType !== 1) cur = cur.previousSibling;
        return cur;
    }
});

Node.prototype.hasChildNodes = function() {
    return this.children.length > 0;
};

Node.prototype.appendChild = function(child) {
    if (!child) return child;
    if (child.nodeType === 11) {
        var list = child.children.slice();
        for (var i = 0; i < list.length; i++) this.appendChild(list[i]);
        return child;
    }
    if (child.parentNode) child.parentNode.removeChild(child);
    child.parentNode = this;
    this.children.push(child);
    if (typeof dt_appendChild === "function" && this.luaNodeId && child.luaNodeId) {
        dt_appendChild(this.luaNodeId, child.luaNodeId);
    }
    return child;
};

Node.prototype.insertBefore = function(newNode, refNode) {
    if (!newNode) return newNode;
    if (!refNode) return this.appendChild(newNode);
    if (newNode.parentNode) newNode.parentNode.removeChild(newNode);
    var idx = this.children.indexOf(refNode);
    if (idx === -1) return this.appendChild(newNode);
    newNode.parentNode = this;
    this.children.splice(idx, 0, newNode);
    if (typeof dt_insertBefore === "function" && this.luaNodeId && newNode.luaNodeId) {
        dt_insertBefore(this.luaNodeId, newNode.luaNodeId, refNode.luaNodeId);
    }
    return newNode;
};

Node.prototype.replaceChild = function(newNode, oldNode) {
    var idx = this.children.indexOf(oldNode);
    if (idx === -1) return oldNode;
    newNode.parentNode = this;
    oldNode.parentNode = null;
    this.children[idx] = newNode;
    if (typeof dt_replaceChild === "function" && this.luaNodeId && newNode.luaNodeId && oldNode.luaNodeId) {
        dt_replaceChild(this.luaNodeId, newNode.luaNodeId, oldNode.luaNodeId);
    }
    return oldNode;
};

Node.prototype.removeChild = function(child) {
    var idx = this.children.indexOf(child);
    if (idx !== -1) {
        this.children.splice(idx, 1);
        child.parentNode = null;
        if (typeof dt_removeChild === "function" && this.luaNodeId && child.luaNodeId) {
            dt_removeChild(this.luaNodeId, child.luaNodeId);
        }
    }
    return child;
};

Node.prototype.contains = function(node) {
    var cur = node;
    while (cur) {
        if (cur === this) return true;
        cur = cur.parentNode;
    }
    return false;
};

Node.prototype.cloneNode = function(deep) {
    var clone = new Element(this.tagName || "div");
    if (this._attrs) {
        for (var k in this._attrs) {
            if (this._attrs.hasOwnProperty(k)) clone.setAttribute(k, this._attrs[k]);
        }
    }
    if (this._text) clone._text = this._text;
    if (deep) {
        for (var i = 0; i < this.children.length; i++) {
            clone.appendChild(this.children[i].cloneNode(true));
        }
    }
    return clone;
};

Node.prototype.addEventListener = function(type, cb, opts) {
    if (typeof cb !== "function") return;
    var capture = (typeof opts === "object" && opts !== null) ? Boolean(opts.capture) : Boolean(opts);
    if (!this._listeners) this._listeners = {};
    if (!this._listeners[type]) this._listeners[type] = [];
    this._listeners[type].push({ fn: cb, capture: capture });
};

Node.prototype.removeEventListener = function(type, cb, opts) {
    if (!this._listeners || !this._listeners[type]) return;
    var capture = (typeof opts === "object" && opts !== null) ? Boolean(opts.capture) : Boolean(opts);
    var out = [];
    for (var i = 0; i < this._listeners[type].length; i++) {
        var entry = this._listeners[type][i];
        if (entry.fn !== cb || entry.capture !== capture) out.push(entry);
    }
    this._listeners[type] = out;
};

Node.prototype.dispatchEvent = function(event) {
    event.target = this;
    var path = [];
    var cur = this;
    while (cur) {
        path.push(cur);
        cur = cur.parentNode;
    }
    // Capture phase (root -> parent)
    for (var i = path.length - 1; i >= 1; i--) {
        if (event._stopped) break;
        var n = path[i];
        var list = n._listeners && n._listeners[event.type];
        if (list) {
            event.currentTarget = n;
            for (var j = 0; j < list.length; j++) {
                if (list[j].capture) list[j].fn.call(n, event);
            }
        }
    }
    // Target phase
    if (!event._stopped) {
        event.currentTarget = this;
        var propHandler = this["on" + event.type];
        if (typeof propHandler === "function") {
            var res = propHandler.call(this, event);
            if (res === false && event.preventDefault) event.preventDefault();
        }
        var tlist = this._listeners && this._listeners[event.type];
        if (tlist) {
            for (var k = 0; k < tlist.length; k++) {
                tlist[k].fn.call(this, event);
            }
        }
    }
    // Bubble phase
    if (event.bubbles) {
        for (var b = 1; b < path.length; b++) {
            if (event._stopped) break;
            var bn = path[b];
            event.currentTarget = bn;
            var bprop = bn["on" + event.type];
            if (typeof bprop === "function") bprop.call(bn, event);
            var blist = bn._listeners && bn._listeners[event.type];
            if (blist) {
                for (var m = 0; m < blist.length; m++) {
                    if (!blist[m].capture) blist[m].fn.call(bn, event);
                }
            }
        }
    }
    return !event.defaultPrevented;
};

function createNode(name) {
    var luaId = dt_createNode(name);
    var node = new Node(luaId);
    _cache.push(node);
    return node;
}

// ----------------------- ELEMENT -------------------
function _createStyleObject(el) {
    var store = {};
    var styleObj = {
        setProperty: function(prop, val) {
            var k = _camelToKebab(prop);
            store[k] = String(val);
            if (typeof dt_setStyleProp === "function" && el.luaNodeId) {
                dt_setStyleProp(el.luaNodeId, k, String(val));
            }
        },
        getPropertyValue: function(prop) {
            var k = _camelToKebab(prop);
            return store[k] || "";
        },
        removeProperty: function(prop) {
            var k = _camelToKebab(prop);
            var old = store[k] || "";
            delete store[k];
            if (typeof dt_setStyleProp === "function" && el.luaNodeId) {
                dt_setStyleProp(el.luaNodeId, k, "");
            }
            return old;
        },
        get cssText() {
            var out = [];
            for (var k in store) {
                if (store.hasOwnProperty(k)) out.push(k + ": " + store[k]);
            }
            return out.join("; ");
        },
        set cssText(val) {
            store = {};
            var parts = String(val || "").split(";");
            for (var i = 0; i < parts.length; i++) {
                var colon = parts[i].indexOf(":");
                if (colon !== -1) {
                    var pk = parts[i].slice(0, colon).trim();
                    var pv = parts[i].slice(colon + 1).trim();
                    if (pk) styleObj.setProperty(pk, pv);
                }
            }
        }
    };
    var commonProps = [
        "display", "position", "top", "right", "bottom", "left", "zIndex",
        "width", "height", "minWidth", "maxWidth", "minHeight", "maxHeight",
        "margin", "marginTop", "marginRight", "marginBottom", "marginLeft",
        "padding", "paddingTop", "paddingRight", "paddingBottom", "paddingLeft",
        "border", "borderRadius", "borderColor", "color", "background", "backgroundColor",
        "backgroundImage", "fontSize", "fontWeight", "fontFamily", "fontStyle",
        "lineHeight", "textAlign", "textDecoration", "opacity", "visibility",
        "overflow", "overflowX", "overflowY", "boxShadow", "transform", "transition",
        "flex", "flexDirection", "justifyContent", "alignItems", "gap", "cursor",
        "pointerEvents", "whiteSpace"
    ];
    for (var i = 0; i < commonProps.length; i++) {
        (function(camel) {
            Object.defineProperty(styleObj, camel, {
                get: function() { return styleObj.getPropertyValue(camel); },
                set: function(v) { styleObj.setProperty(camel, v); },
                enumerable: true
            });
        })(commonProps[i]);
    }
    return styleObj;
}

function _createDatasetObject(el) {
    var ds = {};
    for (var k in el._attrs) {
        if (el._attrs.hasOwnProperty(k) && k.indexOf("data-") === 0) {
            ds[_kebabToCamel(k.slice(5))] = el._attrs[k];
        }
    }
    return ds;
}

function _initElement(el, tagName, luaId, initialAttrs, initialText) {
    Node.call(el, luaId);
    el.tagName = String(tagName || "div").toUpperCase();
    el.nodeName = el.tagName;
    el.nodeType = (el.tagName === "TEXT") ? 3 : 1;
    el._attrs = {};
    el._text = initialText || "";
    el.onclick = null;
    el.onchange = null;
    el.oninput = null;
    el.onload = null;
    el.onerror = null;
    el.onfocus = null;
    el.onblur = null;
    el.onsubmit = null;
    el.onkeydown = null;
    el.onkeyup = null;
    el.onmousedown = null;
    el.onmouseup = null;
    el.onmousemove = null;

    if (initialAttrs && typeof initialAttrs === "object") {
        for (var ak in initialAttrs) {
            if (initialAttrs.hasOwnProperty(ak)) {
                el._attrs[String(ak).toLowerCase()] = String(initialAttrs[ak]);
            }
        }
    }

    el.style = _createStyleObject(el);
    if (el._attrs.style) {
        el.style.cssText = el._attrs.style;
    }
    el.dataset = _createDatasetObject(el);

    el.classList = {
        _classes: function() {
            var c = el.getAttribute("class") || "";
            return c.trim() ? c.trim().split(/\s+/) : [];
        },
        add: function(cls) {
            var list = this._classes();
            if (list.indexOf(cls) === -1) {
                list.push(cls);
                el._attrs["class"] = list.join(" ");
                if (typeof dt_classListAdd === "function" && el.luaNodeId) dt_classListAdd(el.luaNodeId, cls);
            }
        },
        remove: function(cls) {
            var list = this._classes().filter(function(x) { return x !== cls; });
            el._attrs["class"] = list.join(" ");
            if (typeof dt_classListRemove === "function" && el.luaNodeId) dt_classListRemove(el.luaNodeId, cls);
        },
        toggle: function(cls, force) {
            var has = this.contains(cls);
            var shouldAdd = (force !== undefined) ? Boolean(force) : !has;
            if (shouldAdd && !has) { this.add(cls); return true; }
            if (!shouldAdd && has) { this.remove(cls); return false; }
            return shouldAdd;
        },
        contains: function(cls) {
            return this._classes().indexOf(cls) !== -1;
        }
    };
}

function Element(tagName, existingLuaId, initialAttrs, initialText) {
    var luaId = (existingLuaId !== undefined && existingLuaId !== null)
        ? existingLuaId
        : dt_createElement(tagName);
    _initElement(this, tagName, luaId, initialAttrs, initialText);
    _cache.push(this);
}

Element.prototype = Object.create(Node.prototype);
Element.prototype.constructor = Element;

Object.defineProperty(Element.prototype, "id", {
    get: function() { return this.getAttribute("id") || ""; },
    set: function(v) { this.setAttribute("id", String(v)); }
});
Object.defineProperty(Element.prototype, "className", {
    get: function() { return this.getAttribute("class") || ""; },
    set: function(v) { this.setAttribute("class", String(v)); }
});
Object.defineProperty(Element.prototype, "textContent", {
    get: function() {
        if (this._text) return this._text;
        if (this.children.length > 0) {
            var out = [];
            for (var i = 0; i < this.children.length; i++) {
                out.push(this.children[i].textContent || "");
            }
            return out.join("");
        }
        return (typeof dt_getTextContent === "function" && this.luaNodeId) ? dt_getTextContent(this.luaNodeId) : "";
    },
    set: function(val) {
        this._text = String(val);
        if (typeof dt_setTextContent === "function" && this.luaNodeId) {
            dt_setTextContent(this.luaNodeId, this._text);
        }
    }
});
Object.defineProperty(Element.prototype, "innerText", {
    get: function() { return this.textContent; },
    set: function(v) { this.textContent = v; }
});
Object.defineProperty(Element.prototype, "innerHTML", {
    get: function() { return this._innerHTML !== undefined ? this._innerHTML : this.textContent; },
    set: function(v) { this._innerHTML = String(v); }
});
Object.defineProperty(Element.prototype, "outerHTML", {
    get: function() {
        var t = (this.tagName || "div").toLowerCase();
        return "<" + t + ">" + this.innerHTML + "</" + t + ">";
    }
});

// Form & standard HTML reflected attributes
Object.defineProperty(Element.prototype, "form", {
    get: function() {
        var cur = this.parentNode;
        while (cur) {
            if (cur.tagName === "FORM") return cur;
            cur = cur.parentNode;
        }
        return null;
    }
});
Object.defineProperty(Element.prototype, "elements", {
    get: function() {
        var out = [];
        function walk(n) {
            for (var i = 0; i < n.children.length; i++) {
                var c = n.children[i];
                if (c.tagName === "INPUT" || c.tagName === "SELECT" || c.tagName === "TEXTAREA" || c.tagName === "BUTTON") {
                    out.push(c);
                    var nm = c.getAttribute("name");
                    if (nm && out[nm] === undefined) out[nm] = c;
                }
                walk(c);
            }
        }
        walk(this);
        return out;
    }
});
Object.defineProperty(Element.prototype, "value", {
    get: function() {
        if (this._value !== undefined) return this._value;
        var a = this.getAttribute("value");
        return a !== null ? a : "";
    },
    set: function(v) {
        this._value = String(v);
        this.setAttribute("value", this._value);
    }
});
Object.defineProperty(Element.prototype, "checked", {
    get: function() {
        if (this._checked !== undefined) return this._checked;
        return this.hasAttribute("checked");
    },
    set: function(v) {
        this._checked = Boolean(v);
        if (this._checked) this.setAttribute("checked", "checked");
        else this.removeAttribute("checked");
    }
});
Object.defineProperty(Element.prototype, "disabled", {
    get: function() {
        if (this._disabled !== undefined) return this._disabled;
        return this.hasAttribute("disabled");
    },
    set: function(v) {
        this._disabled = Boolean(v);
        if (this._disabled) this.setAttribute("disabled", "disabled");
        else this.removeAttribute("disabled");
    }
});

var _reflectedStrAttrs = ["type", "name", "href", "src", "alt", "title", "rel", "target", "action", "method", "placeholder", "role"];
for (var _ri = 0; _ri < _reflectedStrAttrs.length; _ri++) {
    (function(attr) {
        Object.defineProperty(Element.prototype, attr, {
            get: function() { return this.getAttribute(attr) || ""; },
            set: function(v) { this.setAttribute(attr, String(v)); }
        });
    })(_reflectedStrAttrs[_ri]);
}

// Geometry getters
Object.defineProperty(Element.prototype, "clientWidth", {
    get: function() {
        if (this.tagName === "HTML" || this.tagName === "BODY") return (typeof window !== "undefined" && window.innerWidth) || 1280;
        return this.getBoundingClientRect().width || 0;
    }
});
Object.defineProperty(Element.prototype, "clientHeight", {
    get: function() {
        if (this.tagName === "HTML" || this.tagName === "BODY") return (typeof window !== "undefined" && window.innerHeight) || 720;
        return this.getBoundingClientRect().height || 0;
    }
});
Object.defineProperty(Element.prototype, "offsetWidth",  { get: function() { return this.clientWidth; } });
Object.defineProperty(Element.prototype, "offsetHeight", { get: function() { return this.clientHeight; } });
Object.defineProperty(Element.prototype, "offsetLeft",   { get: function() { return this.getBoundingClientRect().left || 0; } });
Object.defineProperty(Element.prototype, "offsetTop",    { get: function() { return this.getBoundingClientRect().top || 0; } });
Object.defineProperty(Element.prototype, "scrollWidth",  { get: function() { return this.clientWidth; } });
Object.defineProperty(Element.prototype, "scrollHeight", { get: function() { return this.clientHeight; } });

Element.prototype.setAttribute = function(name, value) {
    var k = String(name).toLowerCase();
    var s = String(value);
    this._attrs[k] = s;
    if (k.indexOf("data-") === 0 && this.dataset) {
        this.dataset[_kebabToCamel(k.slice(5))] = s;
    }
    if (typeof dt_setAttribute === "function" && this.luaNodeId) {
        dt_setAttribute(this.luaNodeId, k, s);
    }
};
Element.prototype.getAttribute = function(name) {
    var k = String(name).toLowerCase();
    if (this._attrs.hasOwnProperty(k)) return this._attrs[k];
    if (typeof dt_getAttribute === "function" && this.luaNodeId) {
        var v = dt_getAttribute(this.luaNodeId, k);
        if (v !== null && v !== undefined && v !== "") return v;
    }
    return null;
};
Element.prototype.removeAttribute = function(name) {
    var k = String(name).toLowerCase();
    delete this._attrs[k];
    if (k.indexOf("data-") === 0 && this.dataset) {
        delete this.dataset[_kebabToCamel(k.slice(5))];
    }
    if (typeof dt_removeAttribute === "function" && this.luaNodeId) {
        dt_removeAttribute(this.luaNodeId, k);
    }
};
Element.prototype.hasAttribute = function(name) {
    var k = String(name).toLowerCase();
    if (this._attrs.hasOwnProperty(k)) return true;
    return (typeof dt_hasAttribute === "function" && this.luaNodeId) ? Boolean(dt_hasAttribute(this.luaNodeId, k)) : false;
};
Element.prototype.matches = function(selector) {
    return _matchesSelectorList(this, selector);
};
Element.prototype.closest = function(selector) {
    var cur = this;
    while (cur && cur.nodeType === 1) {
        if (cur.matches(selector)) return cur;
        cur = cur.parentNode;
    }
    return null;
};
Element.prototype.querySelectorAll = function(selector) {
    var out = [];
    function walk(node) {
        for (var i = 0; i < node.children.length; i++) {
            var c = node.children[i];
            if (c.nodeType === 1 && _matchesSelectorList(c, selector)) out.push(c);
            walk(c);
        }
    }
    walk(this);
    return out;
};
Element.prototype.querySelector = function(selector) {
    var res = this.querySelectorAll(selector);
    return res.length > 0 ? res[0] : null;
};
Element.prototype.getElementsByTagName = function(tag) {
    var upper = String(tag).toUpperCase();
    var out = [];
    function walk(node) {
        for (var i = 0; i < node.children.length; i++) {
            var c = node.children[i];
            if (c.nodeType === 1 && (upper === "*" || c.tagName === upper)) out.push(c);
            walk(c);
        }
    }
    walk(this);
    return out;
};
Element.prototype.getElementsByClassName = function(cls) {
    var out = [];
    function walk(node) {
        for (var i = 0; i < node.children.length; i++) {
            var c = node.children[i];
            if (c.nodeType === 1 && c.classList && c.classList.contains(cls)) out.push(c);
            walk(c);
        }
    }
    walk(this);
    return out;
};
Element.prototype.getElementsByName = function(nm) {
    var out = [];
    function walk(node) {
        for (var i = 0; i < node.children.length; i++) {
            var c = node.children[i];
            if (c.nodeType === 1 && c.getAttribute("name") === nm) out.push(c);
            walk(c);
        }
    }
    walk(this);
    return out;
};
Element.prototype.getBoundingClientRect = function() {
    try {
        if (typeof dt_getBoundingClientRect === "function" && this.luaNodeId) {
            return JSON.parse(dt_getBoundingClientRect(this.luaNodeId));
        }
    } catch (e) {}
    return { x: 0, y: 0, left: 0, top: 0, right: 0, bottom: 0, width: 0, height: 0 };
};
Element.prototype.remove = function() {
    if (this.parentNode) this.parentNode.removeChild(this);
};
Element.prototype.focus = function() {
    if (typeof document !== "undefined") document.activeElement = this;
    this.dispatchEvent(new Event("focus", { bubbles: false }));
};
Element.prototype.blur = function() {
    if (typeof document !== "undefined" && document.activeElement === this) document.activeElement = document.body;
    this.dispatchEvent(new Event("blur", { bubbles: false }));
};
Element.prototype.click = function() {
    this.dispatchEvent(new Event("click", { bubbles: true, cancelable: true }));
};
Element.prototype.submit = function() {
    this.dispatchEvent(new Event("submit", { bubbles: true, cancelable: true }));
};
Element.prototype.reset = function() {
    this.dispatchEvent(new Event("reset", { bubbles: true, cancelable: true }));
};
Element.prototype.getContext = function(type) {
    if (this.tagName === "CANVAS" && type === "2d") {
        if (!this._ctx2d) this._ctx2d = _createCanvas2DContext(this);
        return this._ctx2d;
    }
    return null;
};

// ----------------------- LUA NODE WRAPPER HELPER -------------------
function _wrapLuaNodeDesc(desc) {
    if (!desc || !desc.id) return null;
    if (_nodeById[desc.id]) return _nodeById[desc.id];
    var el = new Element(desc.tag || "div", desc.id, desc.attrs || {}, desc.text || "");
    return el;
}

// ----------------------- DOCUMENT -------------------
function Document() {
    var node = createNode("#document");
    Node.call(this, node.luaNodeId);
    this.nodeType        = 9;
    this.nodeName        = "#document";
    this.compatMode      = "CSS1Compat";
    this.characterSet    = "UTF-8";
    this.charset         = "UTF-8";
    this.readyState      = "complete";
    this.visibilityState = "visible";
    this.hidden          = false;
    this.referrer        = "";
    this.title           = "Untitled";
    this.activeElement   = null;
    this.currentScript   = null;
    this.location        = _createLocation("");
    this._cookie         = "";
}
Document.prototype = Object.create(Node.prototype);
Document.prototype.constructor = Document;

Object.defineProperty(Document.prototype, "cookie", {
    get: function() { return this._cookie; },
    set: function(v) { this._cookie = this._cookie ? (this._cookie + "; " + v) : String(v); }
});
Object.defineProperty(Document.prototype, "URL", {
    get: function() { return this.location ? this.location.href : ""; }
});
Object.defineProperty(Document.prototype, "documentURI", {
    get: function() { return this.location ? this.location.href : ""; }
});
Object.defineProperty(Document.prototype, "domain", {
    get: function() { return this.location ? this.location.hostname : ""; },
    set: function() {}
});
Object.defineProperty(Document.prototype, "defaultView", {
    get: function() { return typeof window !== "undefined" ? window : null; }
});
Object.defineProperty(Document.prototype, "forms", {
    get: function() { return this.getElementsByTagName("form"); }
});
Object.defineProperty(Document.prototype, "images", {
    get: function() { return this.getElementsByTagName("img"); }
});
Object.defineProperty(Document.prototype, "links", {
    get: function() {
        var all = this.getElementsByTagName("a");
        var out = [];
        for (var i = 0; i < all.length; i++) {
            if (all[i].hasAttribute("href")) out.push(all[i]);
        }
        return out;
    }
});
Object.defineProperty(Document.prototype, "scripts", {
    get: function() { return this.getElementsByTagName("script"); }
});
Object.defineProperty(Document.prototype, "styleSheets", {
    get: function() { return []; }
});

Document.prototype.createElement = function(tagName) { return new Element(tagName); };
Document.prototype.createElementNS = function(ns, tagName) { return new Element(tagName); };
Document.prototype.createTextNode = function(text) {
    var tn = new Element("text");
    tn.nodeType = 3;
    tn.textContent = text;
    return tn;
};
Document.prototype.createComment = function(data) {
    var c = new Node(0);
    c.nodeType = 8;
    c.nodeName = "#comment";
    c.data = String(data || "");
    return c;
};
Document.prototype.createDocumentFragment = function() {
    var frag = new Node(0);
    frag.nodeType = 11;
    frag.nodeName = "#document-fragment";
    return frag;
};
Document.prototype.getElementById = function(id) {
    var target = String(id);
    for (var i = 0; i < _cache.length; i++) {
        if (_cache[i] && _cache[i].nodeType === 1 && _cache[i].getAttribute("id") === target) {
            return _cache[i];
        }
    }
    // Live fallback into Lua's parsed HTML DOM
    if (typeof dt_findElementById === "function") {
        try {
            var raw = dt_findElementById(target);
            if (raw) {
                var desc = JSON.parse(raw);
                return _wrapLuaNodeDesc(desc);
            }
        } catch (e) {}
    }
    return null;
};
Document.prototype.getElementsByTagName = function(tag) {
    var upper = String(tag).toUpperCase();
    var out = [];
    for (var i = 0; i < _cache.length; i++) {
        if (_cache[i] && _cache[i].nodeType === 1 && (upper === "*" || _cache[i].tagName === upper)) {
            out.push(_cache[i]);
        }
    }
    return out;
};
Document.prototype.getElementsByClassName = function(cls) {
    var out = [];
    for (var i = 0; i < _cache.length; i++) {
        if (_cache[i] && _cache[i].nodeType === 1 && _cache[i].classList && _cache[i].classList.contains(cls)) {
            out.push(_cache[i]);
        }
    }
    return out;
};
Document.prototype.getElementsByName = function(nm) {
    var out = [];
    for (var i = 0; i < _cache.length; i++) {
        if (_cache[i] && _cache[i].nodeType === 1 && _cache[i].getAttribute("name") === nm) {
            out.push(_cache[i]);
        }
    }
    return out;
};
Document.prototype.querySelectorAll = function(sel) {
    var out = [];
    for (var i = 0; i < _cache.length; i++) {
        if (_cache[i] && _cache[i].nodeType === 1 && _matchesSelectorList(_cache[i], sel)) {
            out.push(_cache[i]);
        }
    }
    if (out.length === 0 && typeof dt_querySelectorAll === "function") {
        try {
            var raw = dt_querySelectorAll(String(sel));
            if (raw) {
                var arr = JSON.parse(raw);
                for (var j = 0; j < arr.length; j++) {
                    var wrapped = _wrapLuaNodeDesc(arr[j]);
                    if (wrapped) out.push(wrapped);
                }
            }
        } catch (e) {}
    }
    return out;
};
Document.prototype.querySelector = function(sel) {
    var list = this.querySelectorAll(sel);
    return list.length > 0 ? list[0] : null;
};
Document.prototype.createEvent = function() {
    return {
        type: null, bubbles: false, cancelable: false,
        initEvent: function(t, b, c) { this.type = t; this.bubbles = b; this.cancelable = c; }
    };
};
Document.prototype.write = function() {};
Document.prototype.writeln = function() {};
Document.prototype.hasFocus = function() { return true; };

// ----------------------- EVENTS & WINDOW -------------------
function Event(type, init) {
    init = init || {};
    this.type = type;
    this.bubbles = Boolean(init.bubbles);
    this.cancelable = Boolean(init.cancelable);
    this.target = null;
    this.currentTarget = null;
    this.defaultPrevented = false;
    this._stopped = false;
    this.timeStamp = new Date().getTime();
}
Event.prototype.preventDefault  = function() { if (this.cancelable) this.defaultPrevented = true; };
Event.prototype.stopPropagation = function() { this._stopped = true; };
Event.prototype.stopImmediatePropagation = function() { this._stopped = true; };

function CustomEvent(type, init) {
    Event.call(this, type, init);
    this.detail = init && init.detail !== undefined ? init.detail : null;
}
CustomEvent.prototype = Object.create(Event.prototype);
CustomEvent.prototype.constructor = CustomEvent;

function _NoopObserver(cb) { this._cb = cb; }
_NoopObserver.prototype.observe = function() {};
_NoopObserver.prototype.unobserve = function() {};
_NoopObserver.prototype.disconnect = function() {};
_NoopObserver.prototype.takeRecords = function() { return []; };

var _B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/=";
function _btoa(str) {
    var s = String(str), out = "", i = 0;
    while (i < s.length) {
        var c1 = s.charCodeAt(i++) & 0xff;
        var c2 = i < s.length ? (s.charCodeAt(i++) & 0xff) : NaN;
        var c3 = i < s.length ? (s.charCodeAt(i++) & 0xff) : NaN;
        var e1 = c1 >> 2;
        var e2 = ((c1 & 3) << 4) | (isNaN(c2) ? 0 : (c2 >> 4));
        var e3 = isNaN(c2) ? 64 : (((c2 & 15) << 2) | (isNaN(c3) ? 0 : (c3 >> 6)));
        var e4 = isNaN(c3) ? 64 : (c3 & 63);
        out += _B64.charAt(e1) + _B64.charAt(e2) + _B64.charAt(e3) + _B64.charAt(e4);
    }
    return out;
}
function _atob(str) {
    var s = String(str).replace(/[\s=]+$/g, ""), out = "", i = 0;
    while (i < s.length) {
        var e1 = _B64.indexOf(s.charAt(i++));
        var e2 = _B64.indexOf(s.charAt(i++));
        var e3 = i < s.length ? _B64.indexOf(s.charAt(i++)) : 64;
        var e4 = i < s.length ? _B64.indexOf(s.charAt(i++)) : 64;
        var c1 = (e1 << 2) | (e2 >> 4);
        var c2 = ((e2 & 15) << 4) | (e3 >> 2);
        var c3 = ((e3 & 3) << 6) | e4;
        out += String.fromCharCode(c1);
        if (e3 !== 64 && e3 !== -1) out += String.fromCharCode(c2);
        if (e4 !== 64 && e4 !== -1) out += String.fromCharCode(c3);
    }
    return out;
}

var document;
var window;
var location;

function defaultDocument() {
    _cache = [];
    _nodeById = {};
    _documentNamedProps = [];
    lj_resetdom();
    document = new Document();
    window = this;
    location = document.location;
    window.window      = window;
    window.self        = window;
    window.top         = window;
    window.parent      = window;
    window.frames      = window;
    window.globalThis  = window;
    window.document    = document;
    window.location    = document.location;
    window.innerWidth  = 1440;
    window.innerHeight = 900;
    window.outerWidth  = 1440;
    window.outerHeight = 900;
    window.devicePixelRatio = 1;
    window.scrollX = 0;
    window.scrollY = 0;
    window.pageXOffset = 0;
    window.pageYOffset = 0;
    window.onerror = null;
    window.onload = null;
    window._listeners = {};

    window.addEventListener = function(type, cb, opts) {
        Node.prototype.addEventListener.call(window, type, cb, opts);
    };
    window.removeEventListener = function(type, cb, opts) {
        Node.prototype.removeEventListener.call(window, type, cb, opts);
    };
    window.dispatchEvent = function(ev) {
        return Node.prototype.dispatchEvent.call(window, ev);
    };

    window.scrollTo = function(x, y) {
        if (typeof x === "object" && x !== null) {
            y = x.top; x = x.left;
        }
        window.scrollX = x || 0;
        window.scrollY = y || 0;
        window.pageXOffset = window.scrollX;
        window.pageYOffset = window.scrollY;
        if (typeof lj_scrollTo === "function") lj_scrollTo(window.scrollX, window.scrollY);
    };
    window.scrollBy = function(dx, dy) {
        window.scrollTo(window.scrollX + (dx || 0), window.scrollY + (dy || 0));
    };

    window.navigator = {
        userAgent: "Mozilla/5.0 (compatible; LuaJIT-HTML-Engine/1.0)",
        appName: "Netscape",
        appVersion: "5.0",
        platform: "LuaJIT",
        language: "en-US",
        languages: ["en-US", "en"],
        vendor: "",
        cookieEnabled: true,
        onLine: true,
        hardwareConcurrency: 4,
        sendBeacon: function() { return true; }
    };

    window.screen = {
        width: 1440,
        height: 900,
        availWidth: 1440,
        availHeight: 860,
        colorDepth: 24,
        pixelDepth: 24,
        orientation: { type: "landscape-primary", angle: 0 }
    };

    window.history = {
        _stack: [],
        get length() { return this._stack.length || 1; },
        pushState: function(state, title, url) {
            this._stack.push({ state: state, title: title, url: url });
            if (url) document.location._setUrl(url);
        },
        replaceState: function(state, title, url) {
            this._stack[Math.max(0, this._stack.length - 1)] = { state: state, title: title, url: url };
            if (url) document.location._setUrl(url);
        },
        back: function() {},
        forward: function() {},
        go: function() {}
    };

    window.Image = function(w, h) {
        var img = new Element("img");
        if (w !== undefined) img.setAttribute("width", w);
        if (h !== undefined) img.setAttribute("height", h);
        return img;
    };
    window.Option = function(text, value) {
        var opt = new Element("option");
        if (text !== undefined) opt.textContent = text;
        if (value !== undefined) opt.setAttribute("value", value);
        return opt;
    };
    window.matchMedia = function(query) {
        return {
            matches: false,
            media: String(query || ""),
            onchange: null,
            addListener: function() {},
            removeListener: function() {},
            addEventListener: function() {},
            removeEventListener: function() {},
            dispatchEvent: function() { return false; }
        };
    };
    window.getSelection = function() {
        return {
            rangeCount: 0,
            toString: function() { return ""; },
            removeAllRanges: function() {},
            addRange: function() {}
        };
    };
    window.CSS = {
        supports: function() { return false; },
        escape: function(s) { return String(s || "").replace(/([^\w-])/g, "\\$1"); }
    };
    window.atob = _atob;
    window.btoa = _btoa;
    window.MutationObserver     = _NoopObserver;
    window.ResizeObserver       = _NoopObserver;
    window.IntersectionObserver = _NoopObserver;

    var html  = document.createElement("html");
    var head  = document.createElement("head");
    var title = document.createElement("title");
    var body  = document.createElement("body");
    head.appendChild(title);
    html.appendChild(head);
    html.appendChild(body);
    document.documentElement = html;
    document.head = head;
    document.body = body;
    document.activeElement = body;
    document.appendChild(html);
    title.textContent = "Untitled";
}

defaultDocument();

// Sync JS DOM + window.location with Lua's parsed HTML document before <script> tags run
window._lj_syncDocument = function(url, vw, vh) {
    // Clear old named form properties on document
    for (var i = 0; i < _documentNamedProps.length; i++) {
        delete document[_documentNamedProps[i]];
    }
    _documentNamedProps = [];

    if (url !== undefined && url !== null) {
        document.location._setUrl(String(url));
    } else if (typeof dt_getDocumentUrl === "function") {
        document.location._setUrl(dt_getDocumentUrl() || "");
    }
    if (vw > 0) { window.innerWidth = vw; window.outerWidth = vw; }
    if (vh > 0) { window.innerHeight = vh; window.outerHeight = vh; }

    if (typeof dt_getDocumentTree !== "function") return;
    var rawTree;
    try {
        rawTree = dt_getDocumentTree();
    } catch (e) {
        return;
    }
    if (!rawTree) return;
    var items;
    try {
        items = JSON.parse(rawTree);
    } catch (e) {
        return;
    }
    if (!items || !items.length) return;

    _cache = [];
    _nodeById = {};
    document.children = [];
    document.childNodes = document.children;

    var htmlEl = null, headEl = null, bodyEl = null, titleEl = null;
    var created = [];
    for (var j = 0; j < items.length; j++) {
        var desc = items[j];
        var el = new Element(desc.tag || "div", desc.id, desc.attrs || {}, desc.text || "");
        created.push({ el: el, parentId: desc.parentId });
        if (el.tagName === "HTML" && !htmlEl) htmlEl = el;
        else if (el.tagName === "HEAD" && !headEl) headEl = el;
        else if (el.tagName === "BODY" && !bodyEl) bodyEl = el;
        else if (el.tagName === "TITLE" && !titleEl) titleEl = el;
    }

    // Link parent/child relationships in JS without mutating Lua DOM
    for (var k = 0; k < created.length; k++) {
        var entry = created[k];
        var parentEl = (entry.parentId !== null && entry.parentId !== undefined) ? _nodeById[entry.parentId] : null;
        if (parentEl) {
            entry.el.parentNode = parentEl;
            parentEl.children.push(entry.el);
        } else {
            entry.el.parentNode = document;
            document.children.push(entry.el);
        }
    }

    // Wire named <form> access on document (e.g. document.f, document.gbqf)
    // and named form control properties on each <form> (e.g. form.q, form.iflsig)
    for (var m = 0; m < created.length; m++) {
        var node = created[m].el;
        if (node.tagName === "FORM") {
            var fname = node.getAttribute("name") || node.getAttribute("id");
            if (fname && document[fname] === undefined) {
                document[fname] = node;
                _documentNamedProps.push(fname);
            }
            var ctrls = node.elements;
            for (var c = 0; c < ctrls.length; c++) {
                var cname = ctrls[c].getAttribute("name") || ctrls[c].getAttribute("id");
                if (cname && node[cname] === undefined) {
                    node[cname] = ctrls[c];
                }
            }
        }
    }

    if (!htmlEl) htmlEl = document.createElement("html");
    if (!headEl) headEl = document.createElement("head");
    if (!bodyEl) bodyEl = document.createElement("body");
    document.documentElement = htmlEl;
    document.head = headEl;
    document.body = bodyEl;
    document.activeElement = bodyEl;
    if (titleEl && titleEl._text) document.title = titleEl._text;
};

window.getComputedStyle = function(elem) {
    return {
        getPropertyValue: function(prop) {
            if (!elem || !elem.luaNodeId) return "";
            if (typeof dt_getComputedStyleProp === "function") {
                return dt_getComputedStyleProp(elem.luaNodeId, _camelToKebab(prop));
            }
            return "";
        }
    };
};

// Lua -> JS interactive event dispatcher hook
window._lj_dispatchFromLua = function(luaNodeId, eventType, clientX, clientY) {
    var target = _nodeById[luaNodeId];
    if (!target) return;
    var ev = new Event(eventType, { bubbles: true, cancelable: true });
    ev.clientX = clientX;
    ev.clientY = clientY;
    target.dispatchEvent(ev);
};

window.Node        = Node;
window.Element     = Element;
window.HTMLElement = Element;
window.Document    = Document;
window.Event       = Event;
window.CustomEvent = CustomEvent;

lj_shimdone(new Date().getTime());
