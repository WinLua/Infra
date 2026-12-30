-- Bounded HTTP/1.1 batches over the cqueues-n TLS socket and lua-http.
local shell = require("lib.local")
local cq = require("cqueues")
local socket = require("cqueues.socket")
local wrap = require("http1_socket")
local connection = require("http.h1_connection")
local headers = require("http.headers")
local M = {}

local function ipv4(address)
    local a, b, c, d = address:match("^(%d+)%.(%d+)%.(%d+)%.(%d+)$")
    return a and tonumber(a) <= 255 and tonumber(b) <= 255
        and tonumber(c) <= 255 and tonumber(d) <= 255
end

local function resolve(host)
    if ipv4(host) then return host end
    local darwin = shell.capture("uname -s"):match("^Darwin")
    local command = darwin and shell.command("dscacheutil", "-q", "host", "-a", "name", host)
        or shell.command("getent", "ahostsv4", host)
    local answer = shell.capture(command, "DNS lookup failed for " .. host)
    local address = darwin and answer:match("ip_address:%s+(%d+%.%d+%.%d+%.%d+)")
        or answer:match("^(%d+%.%d+%.%d+%.%d+)%s")
    assert(address and ipv4(address), "No IPv4 address found for " .. host)
    return address
end

local function bounded_socket(raw, limit)
    local adapted = wrap(raw)
    local fill, read = adapted.fill, adapted.xread
    function adapted:fill(count, timeout)
        assert(count <= math.max(8192, limit + 2), "HTTP read exceeds the response limit")
        return fill(self, count, timeout)
    end
    function adapted:xread(format, mode, timeout)
        if type(format) == "number" and format < 0 then
            format = math.max(format, -math.min(65536, limit + 1))
        end
        return read(self, format, mode, timeout)
    end
    return adapted
end

local function exchange(client, spec)
    local method = spec.method or "GET"
    assert(method:match("^[A-Z]+$") and spec.path:match("^/[^%c%s]*$")
        and not spec.path:match("^//"), "Expected an HTTP method and origin-relative path")
    local deadline = cq.monotime() + client.timeout
    local function remaining() return math.max(0, deadline - cq.monotime()) end
    local raw = assert(socket.connect {host=client.address, port=client.port})
    return shell.with_cleanup(function()
        assert(raw:connect(remaining()))
        assert(raw:setnodelay(true))
        assert(raw:starttls(client.tls, client.host, remaining()))
        local http = connection.new(bounded_socket(raw, client.max_body), "client", 1.1)
        local stream = assert(http:new_stream())
        stream.use_zlib = false
        local request = headers.new()
        request:append(":method", method)
        request:append(":scheme", "https")
        request:append(":authority", client.authority)
        request:append(":path", spec.path)
        request:append("connection", "close")
        for name, value in pairs(spec.headers or {}) do
            assert(name:match("^[a-z][a-z0-9%-]*$") and not value:find("%c")
                and name ~= "connection" and name ~= "content-length"
                and name ~= "transfer-encoding" and name ~= "host", "Invalid request header")
            request:append(name, value)
        end
        if spec.body then request:append("content-length", tostring(#spec.body)) end
        assert(stream:write_headers(request, spec.body == nil, remaining()))
        if spec.body then assert(stream:write_chunk(spec.body, true, remaining())) end

        local response, status
        repeat
            response = assert(stream:get_headers(remaining()))
            status = assert(tonumber(response:get(":status") or ""), "Missing HTTP status")
            assert(status ~= 101, "HTTP protocol upgrades are unsupported")
        until status >= 200
        local length = tonumber(response:get("content-length") or "")
        assert(not length or length <= client.max_body, "HTTP response exceeds the configured limit")
        local body, size = {}, 0
        while true do
            local chunk, why, code = stream:get_next_chunk(remaining())
            if not chunk then
                assert(not why and not code, why or code)
                break
            end
            size = size + #chunk
            assert(size <= client.max_body, "HTTP response exceeds the configured limit")
            body[#body+1] = chunk
        end
        return {status=status, body=table.concat(body)}
    end, function() raw:close() end)
end

function M.new(options)
    assert(socket.tls_enabled and require("cq_native").backend, "Cqueues-N with TLS support is required")
    local host, port = options.host, options.port or 443
    assert(host:match("^[%w][%w.-]*$") and math.type(port) == "integer"
        and port >= 1 and port <= 65535, "Invalid HTTPS endpoint")
    local address = options.address or resolve(host)
    assert(ipv4(address), "Expected an IPv4 address")
    return {host=host, address=address, port=port, authority=port == 443 and host or host .. ":" .. port,
        tls=assert(socket.tls_client(options.ca_file)), timeout=options.timeout or 25,
        max_body=options.max_body or 4 * 1024 * 1024}
end

-- Each job gets a result or an error at its original index. Mutating requests
-- require an explicit caller decision about ordering and are never retried here.
function M.batch(jobs)
    local queue, results, cursor = cq.new(), {}, 1
    for _ = 1, math.min(#jobs, 8) do
        queue:wrap(function()
            while cursor <= #jobs do
                local index = cursor
                cursor = cursor + 1
                local job = jobs[index]
                local ok, result = pcall(exchange, job.client, job.request)
                results[index] = ok and result or {error=tostring(result)}
            end
        end)
    end
    return shell.with_cleanup(function()
        assert(queue:loop())
        return results
    end, function() queue:close() end)
end

return M
