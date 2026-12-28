-- Run from the Infra repository root with Lua 5.5.
local config = require("lib.config")
local path = os.tmpname()
local function write(s)
    local f = assert(io.open(path, "wb"))
    assert(f:write(s))
    assert(f:close())
end
local valid = [[return {
    name="torch-n-lab", provider="digitalocean", region="tor1",
    vpc_cidr="10.124.0.0/20", operator_ipv4="192.0.2.12",
    server={name="torch-n-builder", image="ubuntu-24-04-x64",
        size="s-1vcpu-1gb", ssh_key_name="operator", packages={"cmake","ninja-build"}}
}]]
local function replace(source, before, after)
    local first, last = assert(source:find(before, 1, true))
    return source:sub(1, first-1) .. after .. source:sub(last+1)
end
local function test()
    write(valid)
    local cfg = config.load(path)
    local f = config.variables(cfg, "foundation")
    assert(f.name == "torch-n-lab" and f.region == "tor1" and f.operator_ipv4 == "192.0.2.12")
    local net = {region="tor1", vpc_uuid="12345678-1234-1234-1234-123456789abc",
        tag="torch-n-lab-managed", firewall_id="12345678-1234-1234-1234-123456789def"}
    local s = config.variables(cfg, "server", net)
    assert(s.name == "torch-n-builder" and s.additional_packages[2] == "ninja-build")
    assert(s.network.vpc_uuid == net.vpc_uuid)
    net.region = "nyc3"
    assert(not pcall(config.variables, cfg, "server", net))
    assert(not pcall(config.variables, cfg, "unknown"))
    for index, bad in ipairs({
        replace(valid, 'provider="digitalocean"', 'provider="other"'),
        replace(valid, 'operator_ipv4="192.0.2.12"', 'operator_ipv4="0.0.0.0/0"'),
        replace(valid, 'vpc_cidr="10.124.0.0/20"', 'vpc_cidr="10.124.0.0/99"'),
        replace(valid, '"cmake","ninja-build"', '"--bad"'),
        replace(valid, 'name="torch-n-builder"', 'name="bad;command"'),
        replace(valid, 'provider="digitalocean"', 'unknown=true')
    }) do
        write(bad)
        assert(not pcall(config.load, path), "invalid configuration accepted: " .. index)
    end
    write('return {name = os.execute("false")}')
    assert(not pcall(config.load, path), "executable configuration accepted")
end
local ok, err = xpcall(test, debug.traceback)
os.remove(path)
assert(ok, err)
print("Configuration checks passed")
