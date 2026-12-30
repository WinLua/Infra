-- Exercise the watch state machine without network or a DigitalOcean account.
package.path = "./?.lua;" .. package.path
local watch = require("lib.digitalocean_watch")
local shell = require("lib.local")
local ok, json = pcall(require, "dkjson")
if not ok then json = require("luarocks.vendor.dkjson") end

local sku = "gpu-4000adax1-20gb"
local existing = {name="torch-n-test-ada-atl1", id=42}
local errored = {type="create", status="errored"}
local completed = {type="create", status="completed"}
local destroyed = {type="destroy", status="completed"}
local fixture = {
    {slug="gpu-l40sx1-48gb", available=true, regions={"tor1"}, price_hourly=0.50},
    {slug=sku, available=true, regions={"nyc1"}, price_hourly=0.77},
    {slug=sku, available=false, regions={"nyc2"}, price_hourly=0.76},
    {slug=sku, available=true, regions={"tor1"}, price_hourly=0.76},
}

local function fake(actions, workers)
    return {
        get_many=function(_, paths)
            assert(#paths == 2 and paths[1]:match("^/v2/sizes") and paths[2]:match("^/v2/droplets"))
            return {{sizes=fixture}, {droplets=workers}}
        end,
        request=function(_, method, path)
            assert(method == "GET", "A recovery check tried to mutate the account")
            if path == "/v2/droplets/123" then return nil, 404 end
            if path:match("^/v2/droplets/123/actions") then return {actions=actions} end
            assert(path:match("^/v2/droplets%?"))
            return {droplets=workers}
        end,
    }
end

for _, case in ipairs({
    {actions={}, workers={}},
    {actions={errored}, workers={}},
    {actions={completed, destroyed}, workers={}},
    {actions={errored, completed, destroyed}, workers={}},
    {actions={errored, destroyed}, workers={existing}},
    {actions={errored, destroyed}, workers={}, recovers=true},
}) do
    shell.temporary(os.getenv("TMPDIR") or "/tmp", function(dir)
        local receipt = dir .. "/state.json"
        shell.write(receipt, json.encode({id=123, phase="provisioning", size=sku,
            name="torch-n-test-ada-tor1", region="tor1", hourly_usd=0.76}))
        watch.tick(fake(case.actions, case.workers), json, {}, dir)
        assert(shell.exists(receipt) ~= (case.recovers == true))
        assert(shell.exists(dir .. "/failed/123/state.json") == (case.recovers == true))
    end)
end
watch.tick(fake({}, {}), json, {})
watch.tick(fake({}, {existing}), json, {})
table.remove(fixture)
watch.tick(fake({}, {}), json, {})
print("Ada watcher verification passed")
