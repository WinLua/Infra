-- Local TLS regression with the same WinLua and Cqueues-N as the watcher.
package.path = "./?.lua;" .. package.path
local shell = require("lib.local")
local http = require("lib.http")
local cq = require("cqueues")
local socket = require("cqueues.socket")
local condition = require("cqueues.condition")
local wrap = require("http1_socket")
local connection = require("http.h1_connection")
local headers = require("http.headers")

local function certificate(dir, host)
    local base = dir .. "/" .. host
    shell.write(base .. ".cnf", ("[req]\ndistinguished_name=dn\nx509_extensions=ext\nprompt=no\n"
        .. "[dn]\nCN=%s\n[ext]\nsubjectAltName=DNS:%s\n"):format(host, host))
    shell.run(shell.command("openssl", "req", "-x509", "-newkey", "rsa:2048", "-nodes", "-days", "1",
        "-config", base .. ".cnf", "-keyout", base .. ".key", "-out", base .. ".pem")
        .. " >/dev/null 2>&1", "Unable to generate the local TLS test certificate")
    return base .. ".pem", base .. ".key"
end

local function run(dir)
    local cert, key = certificate(dir, "localhost")
    local other = certificate(dir, "other.example")
    local tls = assert(socket.tls_server(cert, key))
    local listener = assert(socket.listen {host="127.0.0.1", port=0})
    assert(listener:listen())
    local _, _, port = listener:localname()
    local queue, barrier, arrived = cq.new(), condition.new(), 0

    local function serve(peer)
        if not peer:starttls(tls, nil, 3) then return end
        local adapted = wrap(peer)
        local close = adapted.shutdown
        function adapted:shutdown(direction)
            -- The fixture handles one request per socket and closes it after responding.
            if direction then return true end
            return close(self)
        end
        local server = connection.new(adapted, "server", 1.1)
        local stream = assert(server:get_next_incoming_stream(3))
        local request = assert(stream:get_headers(3))
        local path = request:get(":path")
        if path:match("^/parallel/") then
            arrived = arrived + 1
            if arrived == 1 then assert(barrier:wait(2)) else barrier:signal(1) end
        end
        if path == "/stalled" then cq.sleep(0.5); return end
        local body = path == "/echo" and assert(stream:get_body_as_string(3))
            or path == "/large" and ("z"):rep(500) or "ok"
        local reply = headers.new()
        reply:append(":status", "200")
        reply:append("connection", "close")
        if path == "/chunked" then
            reply:append("transfer-encoding", "chunked")
        else
            reply:append("content-length", tostring(#body))
        end
        assert(stream:write_headers(reply, false, 3))
        assert(stream:write_chunk(body, true, 3))
    end

    local function client(host, ca_file, timeout)
        return http.new {host=host, address="127.0.0.1", port=port, ca_file=ca_file,
            max_body=256, timeout=timeout or 4}
    end
    local verified = client("localhost", cert)
    local jobs = {
        {client=verified, request={path="/parallel/a"}},
        {client=verified, request={path="/parallel/b"}},
        {client=verified, request={method="POST", path="/echo", body="receipt"}},
        {client=verified, request={path="/chunked"}},
        {client=client("wrong.example", cert), request={path="/"}},
        {client=client("localhost", other), request={path="/"}},
        {client=client("localhost", cert, 0.15), request={path="/stalled"}},
        {client=verified, request={path="/large"}},
    }

    queue:wrap(function()
        for _ = 1, #jobs do
            local peer = assert(listener:accept(5))
            queue:wrap(function()
                shell.with_cleanup(function() serve(peer) end, function() peer:close() end)
            end)
        end
    end)
    queue:wrap(function()
        local result = http.batch(jobs)
        for i, expected in ipairs({"ok", "ok", "receipt", "ok"}) do
            assert(result[i].status == 200 and result[i].body == expected,
                ("TLS case %d failed: %s"):format(i, result[i].error or "unexpected response"))
        end
        for i = 5, 8 do assert(result[i].error and not result[i].status, "Unexpected success in case " .. i) end
        assert(result[8].error:find("response exceeds", 1, true))
    end)
    shell.with_cleanup(function()
        assert(queue:loop(7))
        assert(queue:empty(), "TLS fixture timed out")
    end, function() listener:close(); queue:close() end)
end

shell.temporary(os.getenv("TMPDIR") or "/tmp", run)
print("WinLua concurrent HTTPS, chunked responses, POST, trust, hostname, timeout and limits passed")
