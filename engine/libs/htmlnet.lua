--------------------------------------------------------------------------------
-- HTTP / HTTPS / File / Data-URI Network & Resource Manager for luajit-html-engine
-- Uses repository networking libraries (lua/net/):
--   socket.http, https (LuaSec), socket.url, ltn12, lua.base64
-- Supports: RFC 3986 URL resolution, HTTP/HTTPS GET/POST/PUT/DELETE,
--           redirect following (301/302/303/307/308), Cookie jar,
--           in-memory cache, MIME type detection, file:// & data: URIs.
--------------------------------------------------------------------------------
local ok_ffi, ffi = pcall(require, "ffi")

-- Ensure lua/net/ (LuaSocket / LuaSec) and platform bin/<os>/ are searchable
-- even when htmlnet is required standalone without dirtools.init().
local function ensure_net_search_paths()
    local function add_path(entry)
        if not package.path:find(entry, 1, true) then
            package.path = package.path .. ";" .. entry
        end
    end
    local function add_cpath(entry)
        if not package.cpath:find(entry, 1, true) then
            package.cpath = package.cpath .. ";" .. entry
        end
    end

    local prefixes = { "./", "" }
    for dir in package.path:gmatch("([^;]+)lua[/\\]%?%.lua") do
        if dir ~= "" and dir ~= "./" then
            table.insert(prefixes, 1, dir)
        end
    end

    local os_name = (ok_ffi and ffi and ffi.os) or "Linux"
    local bin_folder = (os_name == "Windows" and "win64") or (os_name == "OSX" and "macos") or "linux"
    local bin_ext    = (os_name == "Windows" and "dll") or "so"

    for _, pfx in ipairs(prefixes) do
        add_path(pfx .. "lua/net/?.lua")
        add_path(pfx .. "lua/net/?/init.lua")
        add_path(pfx .. "lua/?.lua")
        add_cpath(pfx .. "bin/" .. bin_folder .. "/?." .. bin_ext)
    end
end

ensure_net_search_paths()

local function safe_require(candidates)
    local last_err = nil
    for _, mod_name in ipairs(candidates) do
        local ok, mod = pcall(require, mod_name)
        if ok and type(mod) == "table" then
            return mod, nil
        end
        last_err = tostring(mod)
    end
    return nil, last_err
end

local ltn12,      ltn12_err = safe_require({ "ltn12", "lua.net.ltn12" })
local socket_url, url_err   = safe_require({ "socket.url", "lua.net.socket.url" })
local http_mod,   http_err  = safe_require({ "socket.http", "lua.net.socket.http" })
local https_mod,  https_err = safe_require({ "https", "ssl.https", "lua.net.https" })
local base64                = safe_require({ "base64", "lua.base64" })

local M = {
    base_url      = "",
    cookies       = {},
    cache         = {},
    user_agent    = "LuaJIT-HTML-Engine/2.0 (Sokol; Duktape)",
    max_redirects = 10,
    transports    = {
        http        = (type(http_mod) == "table" and type(http_mod.request) == "function"),
        https       = (type(https_mod) == "table" and type(https_mod.request) == "function"),
        ltn12       = (type(ltn12) == "table" and type(ltn12.sink) == "table"),
        http_error  = http_err,
        https_error = https_err,
        ltn12_error = ltn12_err,
        url_error   = url_err,
    },
}

local MIME_MAP = {
    html = "text/html; charset=utf-8",
    htm  = "text/html; charset=utf-8",
    css  = "text/css; charset=utf-8",
    js   = "application/javascript; charset=utf-8",
    json = "application/json; charset=utf-8",
    xml  = "application/xml",
    svg  = "image/svg+xml",
    png  = "image/png",
    jpg  = "image/jpeg",
    jpeg = "image/jpeg",
    gif  = "image/gif",
    webp = "image/webp",
    ico  = "image/x-icon",
    ttf  = "font/ttf",
    otf  = "font/otf",
    woff = "font/woff",
    txt  = "text/plain; charset=utf-8",
}

--------------------------------------------------------------------------------
-- Detect MIME type from filename or URL path
--------------------------------------------------------------------------------
function M.detect_mime(path)
    if type(path) ~= "string" then return "application/octet-stream" end
    local clean = path:gsub("[?#].*$", "")
    local ext = clean:match("%.([%w]+)$")
    if ext then
        return MIME_MAP[ext:lower()] or "application/octet-stream"
    end
    return "text/html; charset=utf-8"
end

--------------------------------------------------------------------------------
-- URL-decode percent-encoded strings (%20 -> space)
--------------------------------------------------------------------------------
function M.percent_decode(str)
    if type(str) ~= "string" then return "" end
    return (str:gsub("%%(%x%x)", function(h)
        return string.char(tonumber(h, 16))
    end))
end

--------------------------------------------------------------------------------
-- Parse URL into { scheme, host, port, path, query, fragment }
--------------------------------------------------------------------------------
function M.parse_url(url_str)
    if type(url_str) ~= "string" then return {} end
    if socket_url and socket_url.parse then
        local ok, parsed = pcall(socket_url.parse, url_str)
        if ok and type(parsed) == "table" then return parsed end
    end
    local out = {}
    local rest = url_str
    local scheme, after_scheme = rest:match("^([%a][%w+.-]*):(.*)$")
    if scheme then
        out.scheme = scheme:lower()
        rest = after_scheme
    end
    local before_frag, frag = rest:match("^(.-)#(.*)$")
    if frag then
        out.fragment = frag
        rest = before_frag
    end
    local before_q, query = rest:match("^(.-)%?(.*)$")
    if query then
        out.query = query
        rest = before_q
    end
    if rest:sub(1, 2) == "//" then
        local auth, path = rest:sub(3):match("^([^/]*)(/.*)$")
        if not auth then
            auth = rest:sub(3)
            path = "/"
        end
        local host, port = auth:match("^([^:]+):(%d+)$")
        out.host = host or auth
        out.port = port
        out.path = path
    else
        out.path = rest
    end
    return out
end

--------------------------------------------------------------------------------
-- Resolve a relative or absolute URL against a base URL
--------------------------------------------------------------------------------
function M.resolve_url(base, rel)
    if not rel or rel == "" then return base or "" end
    if base and rel == base then return rel end
    -- Windows drive path (e.g., C:\foo\bar.html or F:/dev/...)
    if rel:match("^%a:[/\\]") then return rel end
    -- Already absolute scheme (http:, https:, file:, data:)
    if rel:match("^[%a][%w+.-]*:") then return rel end
    if not base or base == "" then return rel end
    -- Protocol-relative URL: //cdn.example.com/app.js
    if rel:sub(1, 2) == "//" then
        local base_scheme = base:match("^([%a][%w+.-]*):") or "https"
        return base_scheme .. ":" .. rel
    end
    if socket_url and socket_url.absolute and base:match("^https?://") then
        local ok, abs = pcall(socket_url.absolute, base, rel)
        if ok and abs then return abs end
    end
    if rel:sub(1, 1) == "/" then
        local origin = base:match("^(https?://[^/]+)")
        if origin then return origin .. rel end
        return rel:sub(2)
    end
    local origin, base_path = base:match("^(https?://[^/]+)(.*)$")
    if origin then
        local dir = (base_path or "/"):match("^(.*/)") or "/"
        local combined = dir .. rel
        local parts = {}
        for seg in combined:gmatch("[^/]+") do
            if seg == ".." then
                if #parts > 0 then table.remove(parts) end
            elseif seg ~= "." then
                table.insert(parts, seg)
            end
        end
        return origin .. "/" .. table.concat(parts, "/")
    end
    local dir = base:match("^(.*[/\\])") or ""
    local combined = dir .. rel
    local parts = {}
    for seg in combined:gmatch("[^/\\]+") do
        if seg == ".." then
            if #parts > 0 then table.remove(parts) end
        elseif seg ~= "." then
            table.insert(parts, seg)
        end
    end
    return table.concat(parts, "/")
end

--------------------------------------------------------------------------------
-- Decode data:[<mediatype>][;base64],<data> URIs
--------------------------------------------------------------------------------
function M.decode_data_uri(uri)
    local meta, payload = uri:match("^data:([^,]*),(.*)$")
    if not meta then return nil, "Invalid data URI" end
    local is_b64 = meta:find(";base64", 1, true) ~= nil
    local mime = meta:gsub(";base64", "")
    if mime == "" then mime = "text/plain;charset=US-ASCII" end
    local body = payload
    if is_b64 and base64 and base64.decode then
        body = base64.decode(payload)
    else
        body = M.percent_decode(payload)
    end
    return {
        status  = 200,
        body    = body,
        headers = { ["content-type"] = mime },
        url     = uri,
    }
end

--------------------------------------------------------------------------------
-- Cookie Jar helpers (Set-Cookie storage & Cookie header assembly)
--------------------------------------------------------------------------------
function M.set_cookie(host, cookie_str)
    if type(cookie_str) ~= "string" then return end
    host = host or "localhost"
    M.cookies[host] = M.cookies[host] or {}
    local pair = cookie_str:match("^%s*([^;]+)")
    if pair then
        local k, v = pair:match("^([^=]+)=(.*)$")
        if k then
            M.cookies[host][k:match("^%s*(.-)%s*$")] = v
        end
    end
end

function M.get_cookie_header(host)
    host = host or "localhost"
    local jar = M.cookies[host]
    if not jar then return nil end
    local pairs_list = {}
    for k, v in pairs(jar) do
        table.insert(pairs_list, k .. "=" .. v)
    end
    if #pairs_list == 0 then return nil end
    return table.concat(pairs_list, "; ")
end

--------------------------------------------------------------------------------
-- Optional system curl fallback when native LuaSec SSL DLL/SO is unavailable
-- (e.g., Windows without OpenSSL 1.1 DLLs on PATH, or Linux/macOS without ssl.so)
--------------------------------------------------------------------------------
local function is_safe_shell_value(val)
    if type(val) ~= "string" or #val == 0 then return false end
    if val:find('["`$;&|<>\r\n\0]') then return false end
    return true
end

local function curl_fallback_request(current_url, method, req_headers, req_body)
    if not current_url:match("^https?://") or not is_safe_shell_value(current_url) then
        return nil, "Invalid or unsafe URL for curl fallback"
    end
    local safe_method = method:match("^[A-Z]+$") or "GET"
    local args = { 'curl', '-sS', '-i', '-X', safe_method }
    if req_headers then
        for k, v in pairs(req_headers) do
            local hdr = tostring(k) .. ": " .. tostring(v)
            if is_safe_shell_value(hdr) then
                table.insert(args, '-H')
                table.insert(args, '"' .. hdr .. '"')
            end
        end
    end
    if req_body and #req_body > 0 and is_safe_shell_value(req_body) then
        table.insert(args, '--data-raw')
        table.insert(args, '"' .. req_body .. '"')
    end
    table.insert(args, '"' .. current_url .. '"')

    local cmd = table.concat(args, " ")
    local fh = io.popen(cmd, "r")
    if not fh then return nil, "Failed to spawn curl fallback" end
    local raw = fh:read("*a") or ""
    fh:close()
    if #raw == 0 then return nil, "Empty response from curl fallback" end

    local hdr_block, body = raw:match("^(.-)\r?\n\r?\n(.*)$")
    if not hdr_block then
        return nil, "Malformed HTTP response from curl fallback"
    end

    local status_line = hdr_block:match("^([^\r\n]+)") or ""
    local code = tonumber(status_line:match("HTTP/%S+%s+(%d+)")) or 0
    local resp_headers = {}
    for line in hdr_block:gmatch("[^\r\n]+") do
        local hk, hv = line:match("^([^:]+):%s*(.*)$")
        if hk then
            resp_headers[hk:lower()] = hv
        end
    end
    return true, code, resp_headers, status_line, body
end

--------------------------------------------------------------------------------
-- Main unified request API
-- opts = { url, method="GET", headers={}, body=nil, use_cache=true, base_url=nil }
-- Returns { status, status_text, headers, body, url, ok, error }
--------------------------------------------------------------------------------
function M.request(opts)
    if type(opts) == "string" then opts = { url = opts } end
    local method    = (opts.method or "GET"):upper()
    local base      = (opts.base_url ~= nil) and opts.base_url or M.base_url
    local url       = M.resolve_url(base, opts.url)
    local use_cache = (opts.use_cache ~= false) and (method == "GET")

    if use_cache and M.cache[url] then
        return M.cache[url]
    end

    -- 1. Handle data: URI
    if url:sub(1, 5) == "data:" then
        local res, err = M.decode_data_uri(url)
        if res then
            res.ok = true
            res.status_text = "OK"
            return res
        end
        return { status = 400, ok = false, body = "", headers = {}, url = url, error = err }
    end

    -- 2. Handle local file:// or workspace relative paths
    if not url:match("^https?://") then
        local fpath = url:gsub("^file:///?", ""):gsub("[?#].*$", "")
        local fh, ferr = io.open(fpath, "rb")
        if not fh and fpath:sub(1, 1) == "/" then
            fh, ferr = io.open(fpath:sub(2), "rb")
        end
        if fh then
            local content = fh:read("*a")
            fh:close()
            local resp = {
                status      = 200,
                status_text = "OK",
                ok          = true,
                body        = content or "",
                headers     = { ["content-type"] = M.detect_mime(fpath) },
                url         = url,
            }
            if use_cache then M.cache[url] = resp end
            return resp
        end
        return {
            status      = 404,
            status_text = "Not Found",
            ok          = false,
            body        = "",
            headers     = {},
            url         = url,
            error       = ferr or ("Cannot open file: " .. tostring(fpath)),
        }
    end

    -- 3. Handle HTTP / HTTPS via repository LuaSocket / LuaSec modules
    local current_url = url
    local req_body = opts.body
    for hop = 1, M.max_redirects do
        local is_https = current_url:sub(1, 8):lower() == "https://"
        local transport = is_https and https_mod or http_mod
        local has_native = (type(transport) == "table" and type(transport.request) == "function")
                           and (type(ltn12) == "table" and type(ltn12.sink) == "table")

        local parsed = M.parse_url(current_url)
        local req_headers = {
            ["User-Agent"] = M.user_agent,
            ["Accept"]     = "*/*",
        }
        if opts.headers then
            for k, v in pairs(opts.headers) do req_headers[k] = v end
        end
        local cookie_hdr = M.get_cookie_header(parsed.host)
        if cookie_hdr and not req_headers["Cookie"] then
            req_headers["Cookie"] = cookie_hdr
        end
        if req_body and #req_body > 0 then
            req_headers["Content-Length"] = tostring(#req_body)
        end

        local ok_req, code, resp_headers, status_line, body_str
        if has_native then
            local resp_chunks = {}
            local req_tbl = {
                url      = current_url,
                method   = method,
                headers  = req_headers,
                source   = req_body and ltn12.source.string(req_body) or nil,
                sink     = ltn12.sink.table(resp_chunks),
            }
            if not is_https then
                req_tbl.redirect = false
            end
            local call_ok, r1, r2, r3, r4 = pcall(transport.request, req_tbl)
            if not call_ok then
                return {
                    status = 0, ok = false, body = "", headers = {}, url = current_url,
                    error = "Transport request error: " .. tostring(r1),
                }
            end
            ok_req, code, resp_headers, status_line = r1, r2, r3, r4
            body_str = table.concat(resp_chunks)
        else
            local fb_ok, fb_code, fb_hdrs, fb_status, fb_body =
                curl_fallback_request(current_url, method, req_headers, req_body)
            if fb_ok then
                ok_req, code, resp_headers, status_line, body_str =
                    fb_ok, fb_code, fb_hdrs, fb_status, fb_body
            else
                local load_reason = is_https and https_err or http_err or ltn12_err
                return {
                    status = 503, ok = false, body = "", headers = {}, url = current_url,
                    error = "HTTP/HTTPS transport unavailable (" .. tostring(load_reason or fb_code) .. ")",
                }
            end
        end

        if not ok_req then
            return {
                status = 0, ok = false, body = "", headers = {}, url = current_url,
                error = tostring(code),
            }
        end

        local norm_headers = {}
        if type(resp_headers) == "table" then
            for k, v in pairs(resp_headers) do
                local lk = tostring(k):lower()
                norm_headers[lk] = v
                if lk == "set-cookie" then
                    M.set_cookie(parsed.host, v)
                end
            end
        end

        local status_num = tonumber(code) or 0
        if (status_num == 301 or status_num == 302 or status_num == 303 or status_num == 307 or status_num == 308) and norm_headers["location"] then
            current_url = M.resolve_url(current_url, norm_headers["location"])
            if status_num == 303 then method = "GET"; req_body = nil end
        else
            local resp = {
                status      = status_num,
                status_text = tostring(status_line or ""),
                ok          = (status_num >= 200 and status_num < 300),
                body        = body_str or "",
                headers     = norm_headers,
                url         = current_url,
            }
            if use_cache and resp.ok then
                M.cache[url] = resp
            end
            return resp
        end
    end

    return { status = 310, ok = false, body = "", headers = {}, url = current_url, error = "Too many redirects" }
end

function M.get(url, headers)
    return M.request({ url = url, method = "GET", headers = headers })
end

function M.post(url, body, headers)
    return M.request({ url = url, method = "POST", body = body, headers = headers })
end

function M.clear_cache()
    M.cache = {}
end

return M
