-- Run from the Infra repository root with Lua 5.5.
local inv = require("lib.inventory")
local sample = {
    hosts = {
        zebra = {ssh="lab", platform="linux-x64", groups={"cpu", "build"}},
        alpha = {address="192.0.2.1", user="deploy", port=2222, platform="linux-arm64", groups={"build"}},
        spare = {ssh="spare", platform="linux-x64"},
    }
}
local inventory = inv.validate(sample)
local all = inv.select(inventory)
assert(#all == 3 and all[1].name == "alpha" and all[3].name == "zebra")
assert(all[1].address == "192.0.2.1" and all[1].user == "deploy" and all[1].port == 2222)
assert(#all[2].groups == 0)
local group = inv.select(inventory, "@build")
assert(#group == 2 and group[1].name == "alpha" and group[2].name == "zebra")
assert(inv.select(inventory, "zebra")[1].ssh == "lab")
local function rejects(fn)
    assert(not pcall(fn), "expected rejection")
end
for _, host in ipairs({
    {ssh="-oProxyCommand=bad", platform="linux-x64"},
    {ssh="lab;bad", platform="linux-x64"},
    {ssh="lab", address="example.com", user="deploy", platform="linux-x64"},
    {ssh="lab", port=22, platform="linux-x64"},
    {address="example.com", user="-bad", platform="linux-x64"},
    {address="example.com", user="deploy", port=65536, platform="linux-x64"},
    {ssh="lab"},
    {ssh="lab", platform="linux-x64", typo=true},
    {ssh="lab", platform="linux-x64", groups={"a", "a"}},
    {ssh="lab", platform="linux-x64", groups={[2]="a"}},
    {ssh="lab", platform="linux-x64", groups={"bad group"}},
}) do
    rejects(function() inv.validate({hosts={test=host}}) end)
end
rejects(function() inv.validate({hosts={}}) end)
rejects(function() inv.validate({hosts={["-bad"]={ssh="lab",platform="linux-x64"}}}) end)
rejects(function() inv.select(inventory, "@missing") end)
rejects(function() inv.select(inventory, "missing") end)
rejects(function() inv.select(inventory, "@") end)
rejects(function() inv.select(inventory, "-oProxyCommand=bad") end)
local path = os.tmpname()
local function write(contents)
    local file = assert(io.open(path, "wb"))
    assert(file:write(contents))
    file:close()
end
write([[return { hosts = {
    lab = { ssh = "lab", platform = "linux-arm64", groups = {"build"} }
} }]])
local loaded = inv.load(path)
assert(inv.select(loaded, "@build")[1].ssh == "lab")
write([[return { hosts = { lab = { ssh = os.execute("false"), platform = "linux-x64" } } }]])
rejects(function() inv.load(path) end)
os.remove(path)
print("Inventory checks passed")
