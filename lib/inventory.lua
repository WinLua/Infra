-- Load and select hosts from a declarative inventory.
local data = require("lib.data")
local M = {}
local platforms = {
    ["linux-x64"] = true, ["linux-arm64"] = true,
}
local function name_ok(s)
    return type(s) == "string" and s:match("^[%w][%w_.-]*$") ~= nil
end
local function fail(message)
    error("inventory: " .. message, 3)
end
local function keys(t, allowed, context)
    if type(t) ~= "table" then fail(context .. " must be a table") end
    for key in pairs(t) do
        if not allowed[key] then fail(context .. " has unknown field " .. tostring(key)) end
    end
end
local function groups_list(groups, context)
    if groups == nil then return {} end
    if type(groups) ~= "table" then fail(context .. " must be a list") end
    local count, seen, result = 0, {}, {}
    for k, group in pairs(groups) do
        if type(k) ~= "number" or k % 1 ~= 0 or k < 1 then fail(context .. " must be a list") end
        if not name_ok(group) or seen[group] then fail(context .. " contains an invalid or duplicate group") end
        seen[group] = true
        count = count + 1
    end
    for i = 1, count do
        if groups[i] == nil then fail(context .. " must not contain gaps") end
        result[i] = groups[i]
    end
    table.sort(result)
    return result
end
function M.validate(inventory)
    keys(inventory, {hosts=true}, "root")
    if type(inventory.hosts) ~= "table" or next(inventory.hosts) == nil then
        fail("hosts must be a nonempty table")
    end
    local result = {hosts = {}}
    for name, host in pairs(inventory.hosts) do
        if not name_ok(name) then fail("invalid host name " .. tostring(name)) end
        local context = "host " .. name
        keys(host, {ssh=true,address=true,user=true,port=true,platform=true,groups=true}, context)
        if not platforms[host.platform] then fail(context .. " requires a supported platform") end
        if host.ssh ~= nil then
            if not name_ok(host.ssh) then fail(context .. " has invalid SSH alias") end
            if host.address ~= nil or host.user ~= nil or host.port ~= nil then
                fail(context .. " cannot combine SSH alias with address, user or port")
            end
        else
            if not name_ok(host.address) or not name_ok(host.user) then
                fail(context .. " requires a safe address and user")
            end
            if host.port ~= nil and (type(host.port) ~= "number" or host.port % 1 ~= 0 or host.port < 1 or host.port > 65535) then
                fail(context .. " has invalid port")
            end
        end
        result.hosts[name] = {
            name=name, ssh=host.ssh, address=host.address, user=host.user,
            port=host.port, platform=host.platform, groups=groups_list(host.groups, context .. " groups"),
        }
    end
    return result
end
function M.load(path)
    return M.validate(data.load(path))
end
function M.select(inventory, selector)
    if selector ~= nil and type(selector) ~= "string" then fail("invalid selector") end
    local group = selector and selector:match("^@(.+)$")
    if selector and not name_ok(group or selector) then fail("invalid selector") end
    local result = {}
    for name, host in pairs(inventory.hosts) do
        local match = selector == nil or (not group and name == selector)
        if group then
            for _, item in ipairs(host.groups) do
                if item == group then match = true break end
            end
        end
        if match then result[#result + 1] = host end
    end
    if #result == 0 then fail("unknown host or empty group " .. tostring(selector)) end
    table.sort(result, function(a, b) return a.name < b.name end)
    return result
end
return M
