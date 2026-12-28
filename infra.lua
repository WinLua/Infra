-- Run from the Infra root. Accept a host alias, never a shell fragment.
local usage = [[lua infra.lua doctor
lua infra.lua validate
lua infra.lua cloud-plan foundation|server
lua infra.lua plan|status|bootstrap|bootstrap-apt HOST
lua infra.lua run HOST script.lua
Use an OpenSSH alias with a verified host key. Optionally set WINLUA_SSH_CONFIG.]]
local function fail(msg)
    io.stderr:write(msg, "\n")
    os.exit(2)
end
local action, host = arg[1], arg[2]
if not action or action == "--help" then print(usage) return end
local function execute(command)
    local ok, why, code = os.execute(command)
    if not ok then os.exit(why == "exit" and code or 1) end
end
if action == "validate" or action == "cloud-plan" then
    local plan = action == "cloud-plan"
    if plan and (#arg ~= 2 or (host ~= "foundation" and host ~= "server")) then fail(usage) end
    if not plan and #arg ~= 1 then fail(usage) end
    for _, name in ipairs(plan and {host} or {"foundation", "server"}) do
        local tofu = "tofu -chdir=stacks/" .. name .. " "
        if plan then
            -- Use only an operator-initialized backend. No automatic apply.
            execute(tofu .. "plan -input=false")
        else
            execute(tofu .. "init -input=false -backend=false -lockfile=readonly")
            execute(tofu .. "validate")
            execute(tofu .. "test")
        end
    end
    return
end
if action == "doctor" and #arg == 1 then
    print(_VERSION)
    assert(_VERSION == "Lua 5.5", "Use Lua 5.5")
    assert(os.execute("ssh -V"), "OpenSSH required")
    assert(io.open("bootstrap/ubuntu.sh", "rb")):close()
    print("Controller ready. Target reachability not checked.")
    return
end
local valid = {plan=true,status=true,bootstrap=true,["bootstrap-apt"]=true,run=true}
if not valid[action] or not host or not host:match("^[%w][%w._-]*$") or
    #arg ~= (action == "run" and 3 or 2) then fail(usage) end
if action == "plan" then
    print("Host: " .. host .. " (offline plan, no connection)")
    print("Ubuntu 24.04 x64/arm64; XMake 3.1.3 + Xrepo winlua.core 5.5.1")
    print("User prefix: ~/.local/share/winlua/current. Only bootstrap-apt requests sudo.")
    return
end
local ssh = "ssh -T -o BatchMode=yes -o StrictHostKeyChecking=yes -o ConnectTimeout=15"
local config = os.getenv("WINLUA_SSH_CONFIG")
if config then
    if not config:match("^[%w/._: \\-]+$") then fail("Unsupported SSH config path") end
    ssh = ssh .. ' -F "' .. config .. '"'
end
local file, command = "bootstrap/ubuntu.sh", "sh -s -- " .. action
if action == "run" then
    file = arg[3]
    if not file:match("^[%w/._: \\-]+%.lua$") then fail("Expected a local Lua file") end
    command = "exec .local/share/winlua/current/lua -E -"
end
local stream = assert(io.open(file, "rb"))
stream:close()
if action == "run" then
    execute(ssh .. " " .. host .. " sh -s -- status < bootstrap/ubuntu.sh")
end
execute(ssh .. " " .. host .. " " .. command .. ' < "' .. file .. '"')
