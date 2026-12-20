// Expanded W3C DOM Level 3/4, CSS Selector Engine, Events, History & Canvas2D Shim for Duktape
var _cache = [];
var _nodeById = {};

function _camelToKebab(prop) {
    return String(prop).replace(/([A-Z])/g, "-$1").toLowerCase();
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
        moveTo: function(x, y) { this._pathX = x; this._pathY = y; },
        lineTo: function(x, y) {
            dt_canvasCmd(canvasEl.luaNodeId, "line", this._pathX, this._pathY, x, y, String(this.strokeStyle), "");
            this._pathX = x; this._pathY = y;
        },
        stroke: function() {},
        fill: function() {},
        fillText: function(text, x, y) {
            dt_canvasCmd(canvasEl.luaNodeId, "fillText", x, y, 0, 0, String(this.fillStyle), String(text));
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
    var tokens = sel.trim().replace(/\s*([>+~])\s*/g, " $1 ").split(/\s+/);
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
    var parts = String(selectorList).split(",");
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
    _nodeById[luaNodeId] = this;
}

Object.defineProperty(Node.prototype, "firstChild", {
    get: function() { return this.children.length > 0 ? this.children[0] : null; }
});
Object.defineProperty(Node.prototype, "lastChild", {
    get: function() { return this.children.length > 0 ? this.children[this.children.length - 1] : null; }
});
Object.defineProperty(Node.prototype, "nextSibling", {
    get: function() {
        if (!this.parentNode) return null;
        var idx = this.parentNode.children.indexOf(this);
        return (idx >= 0 && idx + 1 < this.parentNode.children.length) ? this.parentNode.children[idx + 1] : null;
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

Node.prototype.appendChild = function(child) {
    if (child.parentNode) child.parentNode.removeChild(child);
    child.parentNode = this;
    this.children.push(child);
    dt_appendChild(this.luaNodeId, child.luaNodeId);
    return child;
};

Node.prototype.insertBefore = function(newNode, refNode) {
    if (!refNode) return this.appendChild(newNode);
    if (newNode.parentNode) newNode.parentNode.removeChild(newNode);
    var idx = this.children.indexOf(refNode);
    if (idx === -1) return this.appendChild(newNode);
    newNode.parentNode = this;
    this.children.splice(idx, 0, newNode);
    dt_insertBefore(this.luaNodeId, newNode.luaNodeId, refNode.luaNodeId);
    return newNode;
};

Node.prototype.replaceChild = function(newNode, oldNode) {
    var idx = this.children.indexOf(oldNode);
    if (idx === -1) return oldNode;
    newNode.parentNode = this;
    oldNode.parentNode = null;
    this.children[idx] = newNode;
    dt_replaceChild(this.luaNodeId, newNode.luaNodeId, oldNode.luaNodeId);
    return oldNode;
};

Node.prototype.removeChild = function(child) {
    var idx = this.children.indexOf(child);
    if (idx !== -1) {
        this.children.splice(idx, 1);
        child.parentNode = null;
        dt_removeChild(this.luaNodeId, child.luaNodeId);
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

Node.prototype.addEventListener = function(type, cb, capture) {
    if (!this._listeners) this._listeners = {};
    if (!this._listeners[type]) this._listeners[type] = [];
    this._listeners[type].push({ fn: cb, capture: Boolean(capture) });
};

Node.prototype.removeEventListener = function(type, cb, capture) {
    if (!this._listeners || !this._listeners[type]) return;
    var out = [];
    for (var i = 0; i < this._listeners[type].length; i++) {
        var entry = this._listeners[type][i];
        if (entry.fn !== cb || entry.capture !== Boolean(capture)) out.push(entry);
    }
    this._listeners[type] = out;
};

Node.prototype.dispatchEvent = function(event) {
    event.target = this;
    var path = [];
    var cur = this;
    while (cur) { path.unshift(cur); cur = cur.parentNode; }

    // Capturing phase
    for (var i = 0; i < path.length - 1; i++) {
        if (event._stopped) break;
        event.currentTarget = path[i];
        var list = path[i]._listeners && path[i]._listeners[event.type];
        if (list) {
            for (var j = 0; j < list.length; j++) {
                if (list[j].capture) list[j].fn.call(path[i], event);
            }
        }
    }

    // Target phase
    if (!event._stopped) {
        event.currentTarget = this;
        var handler = this["on" + event.type];
        if (typeof handler === "function") handler.call(this, event);
        var tlist = this._listeners && this._listeners[event.type];
        if (tlist) {
            for (var k = 0; k < tlist.length; k++) {
                tlist[k].fn.call(this, event);
            }
        }
    }

    // Bubbling phase
    if (event.bubbles && !event._stopped) {
        for (var b = path.length - 2; b >= 0; b--) {
            if (event._stopped) break;
            event.currentTarget = path[b];
            var blist = path[b]._listeners && path[b]._listeners[event.type];
            if (blist) {
                for (var m = 0; m < blist.length; m++) {
                    if (!blist[m].capture) blist[m].fn.call(path[b], event);
                }
            }
        }
    }
    return !event.defaultPrevented;
};

function createNode(nodeName) {
    var luaNodeId = dt_createNode(nodeName);
    var n = new Node(luaNodeId);
    n.nodeName = nodeName;
    return n;
}

// ----------------------- ELEMENT -------------------
function Element(tagName) {
    if (!tagName) tagName = "unknown";
    var luaId = dt_createElement(tagName);
    Node.call(this, luaId);
    this.tagName  = tagName.toUpperCase();
    this.nodeName = this.tagName;
    this.nodeType = (tagName.toLowerCase() === "text") ? 3 : 1;
    this._innerHTML = "";
    this._attrs = {};
    this._styleMap = {};
    var self = this;

    // Fixed innerHTML getter (previously returned undefined `this._textContent`!)
    Object.defineProperty(this, "innerHTML", {
        get: function() {
            this._innerHTML = dt_getTextContent(this.luaNodeId);
            return this._innerHTML;
        },
        set: function(value) {
            this._innerHTML = String(value);
            dt_setTextContent(this.luaNodeId, this._innerHTML);
        },
        enumerable: true, configurable: true
    });

    Object.defineProperty(this, "textContent", {
        get: function() { return dt_getTextContent(this.luaNodeId); },
        set: function(value) {
            this._innerHTML = String(value);
            dt_setTextContent(this.luaNodeId, this._innerHTML);
        },
        enumerable: true, configurable: true
    });

    Object.defineProperty(this, "id", {
        get: function() { return this.getAttribute("id") || ""; },
        set: function(v) { this.setAttribute("id", String(v)); },
        enumerable: true, configurable: true
    });

    Object.defineProperty(this, "className", {
        get: function() { return this.getAttribute("class") || ""; },
        set: function(v) {
            this.setAttribute("class", String(v));
            this.classList.classes = String(v).trim() ? String(v).trim().split(/\s+/) : [];
        },
        enumerable: true, configurable: true
    });

    this.classList = {
        classes: [],
        add: function(cls) {
            if (self.classList.classes.indexOf(cls) === -1) {
                self.classList.classes.push(cls);
                dt_classListAdd(self.luaNodeId, cls);
            }
        },
        remove: function(cls) {
            var idx = self.classList.classes.indexOf(cls);
            if (idx !== -1) self.classList.classes.splice(idx, 1);
            dt_classListRemove(self.luaNodeId, cls);
        },
        contains: function(cls) {
            return self.classList.classes.indexOf(cls) !== -1;
        },
        toggle: function(cls, force) {
            if (force === true) { this.add(cls); return true; }
            if (force === false) { this.remove(cls); return false; }
            if (this.contains(cls)) { this.remove(cls); return false; }
            this.add(cls); return true;
        },
        replace: function(oldCls, newCls) {
            if (!this.contains(oldCls)) return false;
            this.remove(oldCls);
            this.add(newCls);
            return true;
        }
    };

    // Style object synced with LuaJIT DOM
    this.style = {
        setProperty: function(prop, value) {
            var k = _camelToKebab(prop);
            self._styleMap[k] = String(value);
            dt_setStyleProp(self.luaNodeId, k, String(value));
        },
        getPropertyValue: function(prop) {
            return self._styleMap[_camelToKebab(prop)] || "";
        },
        removeProperty: function(prop) {
            var k = _camelToKebab(prop);
            var old = self._styleMap[k] || "";
            delete self._styleMap[k];
            dt_setStyleProp(self.luaNodeId, k, "");
            return old;
        }
    };

    var styleProps = [
        "display", "color", "backgroundColor", "background", "width", "height",
        "margin", "padding", "border", "borderRadius", "fontSize", "fontWeight",
        "opacity", "visibility", "position", "top", "left", "right", "bottom",
        "zIndex", "flexDirection", "justifyContent", "alignItems", "gap"
    ];
    for (var s = 0; s < styleProps.length; s++) {
        (function(p) {
            Object.defineProperty(self.style, p, {
                get: function() { return self.style.getPropertyValue(p); },
                set: function(v) { self.style.setProperty(p, v); },
                enumerable: true, configurable: true
            });
        })(styleProps[s]);
    }

    if (this.tagName === "A" || this.tagName === "LINK" || this.tagName === "AREA") {
        this.href = "";
    }
    _cache.push(this);
}

Element.prototype = Object.create(Node.prototype);
Element.prototype.constructor = Element;

Element.prototype.setAttribute = function(name, value) {
    var k = String(name).toLowerCase();
    this._attrs[k] = String(value);
    if (k === "class") {
        this.classList.classes = String(value).trim() ? String(value).trim().split(/\s+/) : [];
    }
    dt_setAttribute(this.luaNodeId, k, String(value));
};
Element.prototype.getAttribute = function(name) {
    var k = String(name).toLowerCase();
    if (this._attrs.hasOwnProperty(k)) return this._attrs[k];
    return dt_getAttribute(this.luaNodeId, k);
};
Element.prototype.removeAttribute = function(name) {
    var k = String(name).toLowerCase();
    delete this._attrs[k];
    dt_removeAttribute(this.luaNodeId, k);
};
Element.prototype.hasAttribute = function(name) {
    var k = String(name).toLowerCase();
    return this._attrs.hasOwnProperty(k) || Boolean(dt_hasAttribute(this.luaNodeId, k));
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
Element.prototype.getBoundingClientRect = function() {
    try {
        return JSON.parse(dt_getBoundingClientRect(this.luaNodeId));
    } catch (e) {
        return { x: 0, y: 0, left: 0, top: 0, right: 0, bottom: 0, width: 0, height: 0 };
    }
};
Element.prototype.remove = function() {
    if (this.parentNode) this.parentNode.removeChild(this);
};
Element.prototype.getContext = function(type) {
    if (this.tagName === "CANVAS" && type === "2d") {
        if (!this._ctx2d) this._ctx2d = _createCanvas2DContext(this);
        return this._ctx2d;
    }
    return null;
};

// ----------------------- DOCUMENT -------------------
function Document() {
    var node = createNode("#document");
    Node.call(this, node.luaNodeId);
    this.nodeType   = 9;
    this.nodeName   = "#document";
    this.readyState = "complete";
    this.location   = { href: "", assign: function(u) { lj_navigate(u); } };
    this._cookie    = "";
}
Document.prototype = Object.create(Node.prototype);
Document.prototype.constructor = Document;

Object.defineProperty(Document.prototype, "cookie", {
    get: function() { return this._cookie; },
    set: function(v) { this._cookie = this._cookie ? (this._cookie + "; " + v) : String(v); }
});

Document.prototype.createElement = function(tagName) { return new Element(tagName); };
Document.prototype.createTextNode = function(text) {
    var tn = new Element("text");
    tn.textContent = text;
    return tn;
};
Document.prototype.getElementById = function(id) {
    for (var i = 0; i < _cache.length; i++) {
        if (_cache[i].getAttribute("id") === id) return _cache[i];
    }
    return null;
};
Document.prototype.getElementsByTagName = function(tag) {
    var upper = String(tag).toUpperCase();
    var out = [];
    for (var i = 0; i < _cache.length; i++) {
        if (upper === "*" || _cache[i].tagName === upper) out.push(_cache[i]);
    }
    return out;
};
Document.prototype.getElementsByClassName = function(cls) {
    var out = [];
    for (var i = 0; i < _cache.length; i++) {
        if (_cache[i].classList && _cache[i].classList.contains(cls)) out.push(_cache[i]);
    }
    return out;
};
Document.prototype.querySelectorAll = function(sel) {
    var out = [];
    for (var i = 0; i < _cache.length; i++) {
        if (_cache[i].nodeType === 1 && _matchesSelectorList(_cache[i], sel)) out.push(_cache[i]);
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
}
Event.prototype.preventDefault  = function() { if (this.cancelable) this.defaultPrevented = true; };
Event.prototype.stopPropagation = function() { this._stopped = true; };

function CustomEvent(type, init) {
    Event.call(this, type, init);
    this.detail = init && init.detail !== undefined ? init.detail : null;
}
CustomEvent.prototype = Object.create(Event.prototype);
CustomEvent.prototype.constructor = CustomEvent;

var document;
var window;

function defaultDocument() {
    _cache = [];
    _nodeById = {};
    lj_resetdom();
    document = new Document();
    window = this;
    window.document = document;
    window.location = document.location;
    window.innerWidth  = 1440;
    window.innerHeight = 900;
    window.scrollX = 0;
    window.scrollY = 0;
    window.scrollTo = function(x, y) {
        window.scrollX = x || 0;
        window.scrollY = y || 0;
        lj_scrollTo(window.scrollX, window.scrollY);
    };
    window.history = {
        _stack: [],
        pushState: function(state, title, url) { this._stack.push({ state: state, title: title, url: url }); },
        replaceState: function(state, title, url) { this._stack[Math.max(0, this._stack.length - 1)] = { state: state, title: title, url: url }; },
        back: function() {},
        forward: function() {}
    };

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
    document.appendChild(html);
    title.textContent = "Untitled";
}

defaultDocument();

window.getComputedStyle = function(elem) {
    return {
        getPropertyValue: function(prop) {
            if (!elem || !elem.luaNodeId) return "";
            return dt_getComputedStyleProp(elem.luaNodeId, _camelToKebab(prop));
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
window.Event       = Event;
window.CustomEvent = CustomEvent;

lj_shimdone(new Date().getTime());
