local http = require("lib.http")
local ok, json = pcall(require, "dkjson")
if not ok then json = require("luarocks.vendor.dkjson") end
local M = {json=json}
local origin = "https://api.digitalocean.com"
local Api = {}
Api.__index = Api

local function decode(response)
    if response.error then error("DigitalOcean transport failed: " .. response.error, 0) end
    if response.status < 200 or response.status >= 300 then return nil, response.status end
    if response.body == "" then return {}, response.status end
    local value, pos, err = json.decode(response.body)
    assert(not err and type(value) == "table" and response.body:sub(pos):match("^%s*$"),
        "Invalid DigitalOcean JSON response")
    return value, response.status
end

local function job(api, method, path, payload)
    if path:sub(1, #origin) == origin then path = path:sub(#origin+1) end
    assert(path:match("^/v2/[^%s%c]+$"), "Unexpected DigitalOcean API path")
    local headers = {authorization="Bearer " .. api.token, accept="application/json"}
    if payload then headers["content-type"] = "application/json" end
    return {client=api.client, request={method=method, path=path, headers=headers,
        body=payload and json.encode(payload)}}
end

function M.new(ca_file)
    local token = os.getenv("DIGITALOCEAN_TOKEN")
    assert(token and token:match("^[%w_-]+$"), "Set DIGITALOCEAN_TOKEN from your secret manager")
    return setmetatable({token=token, client=http.new {host="api.digitalocean.com", ca_file=ca_file}}, Api)
end

function Api:request(method, path, payload)
    assert(method == "GET" or method == "POST", "Expected DigitalOcean GET or POST")
    return decode(http.batch {job(self, method, path, payload)}[1])
end

function Api:get_many(paths)
    local jobs = {}
    for i, path in ipairs(paths) do jobs[i] = job(self, "GET", path) end
    local results = http.batch(jobs)
    for i, result in ipairs(results) do
        local response, status = decode(result)
        assert(response, ("DigitalOcean GET %s returned HTTP %d"):format(paths[i], status))
        results[i] = response
    end
    return results
end

function Api:public_ipv4(ca_file)
    local response = http.batch {{
        client=http.new {host="api.ipify.org", ca_file=ca_file, max_body=64}, request={path="/"},
    }}[1]
    local address = response.status == 200 and response.body:match("^%s*(%d+%.%d+%.%d+%.%d+)%s*$")
    assert(address, "Could not verify the controller's public IPv4 address")
    return address
end

return M
