-- Validate the data-only configuration used by the existing OpenTofu stacks.
local data = require("lib.data")
local M = {}

local function object(value, keys, label)
    assert(type(value) == "table", label .. " must be a table")
    for key in pairs(value) do
        assert(keys[key], label .. " has unknown field " .. tostring(key))
    end
    return value
end

local function string_field(value, label, pattern, max)
    assert(type(value) == "string" and #value > 0 and #value <= max
        and value:match(pattern), label .. " is invalid")
    return value
end

local function ipv4(value)
    if type(value) ~= "string" then return false end
    local a, b, c, d = value:match("^(%d+)%.(%d+)%.(%d+)%.(%d+)$")
    if not a then return false end
    for _, octet in ipairs({a, b, c, d}) do
        if #octet > 3 or tonumber(octet) > 255
            or (#octet > 1 and octet:sub(1, 1) == "0") then return false end
    end
    return true
end

local function packages(value)
    if value == nil then return {} end
    assert(type(value) == "table", "server.packages must be an array")
    local count, seen, result = 0, {}, {}
    for key in pairs(value) do
        assert(math.type(key) == "integer" and key >= 1 and key <= #value,
            "server.packages must be a contiguous array")
        count = count + 1
    end
    assert(count == #value, "server.packages must be a contiguous array")
    for i = 1, count do
        local pkg = string_field(value[i], "server.packages entry", "^[a-z0-9][a-z0-9+.-]*$", 128)
        assert(not seen[pkg], "duplicate package " .. pkg)
        seen[pkg], result[i] = true, pkg
    end
    return result
end

function M.load(path)
    local cfg = object(data.load(path), {
        name=true, provider=true, region=true, vpc_cidr=true, operator_ipv4=true, server=true, project_name=true
    }, "configuration")
    assert(cfg.provider == nil or cfg.provider == "digitalocean", "provider must be digitalocean")
    local name = string_field(cfg.name, "name", "^[a-z][a-z0-9-]*$", 36)
    assert(#name >= 3, "name must contain at least 3 characters")
    local region = string_field(cfg.region, "region", "^[a-z][a-z0-9]*$", 32)
    assert(ipv4(cfg.operator_ipv4), "operator_ipv4 must be a single IPv4 address")
    local address, prefix
    if type(cfg.vpc_cidr) == "string" then
        address, prefix = cfg.vpc_cidr:match("^([^/]+)/(%d+)$")
    end
    assert(ipv4(address) and prefix and tonumber(prefix) <= 32
        and tostring(tonumber(prefix)) == prefix, "vpc_cidr must be an IPv4 CIDR")
    local server = object(cfg.server, {
        name=true, image=true, size=true, ssh_key_name=true, packages=true
    }, "server")
    local normalized = {
        name = name,
        provider = "digitalocean",
        region = region,
        vpc_cidr = cfg.vpc_cidr,
        operator_ipv4 = cfg.operator_ipv4,
        project_name = cfg.project_name and string_field(cfg.project_name, "project_name", "^[%w][%w ._-]*$", 100),
        server = {
            name = string_field(server.name, "server.name", "^[a-z][a-z0-9-]*$", 63),
            image = string_field(server.image, "server.image", "^[a-z0-9][a-z0-9.-]*$", 128),
            size = string_field(server.size, "server.size", "^[a-z0-9][a-z0-9-]*$", 128),
            ssh_key_name = string_field(server.ssh_key_name, "server.ssh_key_name", "^[%w][%w_.-]*$", 128),
            packages = packages(server.packages)
        }
    }
    return normalized
end

function M.variables(cfg, stack, network)
    if stack == "foundation" then
        return {name=cfg.name, region=cfg.region, vpc_cidr=cfg.vpc_cidr, operator_ipv4=cfg.operator_ipv4, project_name=cfg.project_name}
    end
    assert(stack == "server", "unknown stack " .. tostring(stack))
    object(network, {region=true, vpc_uuid=true, tag=true, firewall_id=true}, "network")
    for _, key in ipairs({"region", "vpc_uuid", "tag", "firewall_id"}) do
        string_field(network[key], "network." .. key, "^[%w][%w_.-]*$", 128)
    end
    assert(network.region == cfg.region, "network region differs from configuration")
    return {
        network = {region=network.region, vpc_uuid=network.vpc_uuid, tag=network.tag, firewall_id=network.firewall_id},
        project_name=cfg.project_name,
        name=cfg.server.name, image=cfg.server.image, size=cfg.server.size,
        ssh_key_name=cfg.server.ssh_key_name, additional_packages=packages(cfg.server.packages)
    }
end

return M
