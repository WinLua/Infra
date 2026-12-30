-- Resolve bundled modules independently of the caller's project directory.
local root = arg[0]:match("^(.*[/\\])") or "./"
package.path = root .. "?.lua"
local data = require("lib.data")
local inv = require("lib.inventory")
local config = require("lib.config")
local shell = require("lib.local")
local cloud = require("lib.cloud")
local enrollment = require("lib.enrollment")
local jobs = require("lib.jobs")
local usage = [[WinLua Infra v0.1.0
infra doctor | inventory [HOST|@GROUP] | plan [HOST|@GROUP]
infra status|bootstrap|bootstrap-apt HOST|@GROUP
infra run HOST|@GROUP script.lua
infra run HOST --job winlua-smoke --id ID
infra fetch HOST --job ID --out DIRECTORY
infra enroll HOST --state NAME [--identity FILE] [--platform PLATFORM]
infra cloud-plan server --state NAME --out FILE [--destroy]
infra cloud-apply server --state NAME --plan FILE
infra digitalocean list | infra digitalocean status DROPLET_ID
infra digitalocean watch --config FILE [--create --state DIRECTORY]
infra prepare | validate | render foundation|server | cloud-plan foundation|server
Run from a project directory. Use verified OpenSSH aliases or inventory.lua.]]
local function execute(command)
    local ok, why, code = os.execute(command)
    if not ok then os.exit(why == "exit" and code or 1) end
end
local function exists(path)
    local file, err, code = io.open(path,"rb")
    if file then file:close(); return true end
    if code ~= 2 then error(err,0) end
    return false
end
local function quote(file)
    assert(file:match("^[%w/._: \\-]+$"), "Unsupported path: " .. file)
    return '"' .. file .. '"'
end
local stacks = {"foundation","server"}
local function prepare()
    -- Give every consumer its own editable stack roots and independent state.
    local files = {"main.tf","versions.tf",".terraform.lock.hcl"}
    local extra = {foundation={"network.tftest.hcl"},server={"host.tftest.hcl","cloud-init.yaml.tftpl"}}
    assert(not exists("stacks"), "stacks already exists, refusing to overwrite")
    execute("mkdir stacks")
    for _,name in ipairs(stacks) do
        local dir = "stacks/" .. name
        execute("mkdir " .. dir)
        for _,list in ipairs({files,extra[name]}) do
            for _,file in ipairs(list) do
                local path = dir .. "/" .. file
                local input = assert(io.open(root .. path,"rb"))
                local out = assert(io.open(path,"wb"))
                assert(out:write(input:read("a")))
                input:close()
                assert(out:close())
            end
        end
    end
    print("Prepared local stacks. Configure separate state backends before live plans.")
end
local function variables(name)
    local cfg = config.load("infrastructure.lua")
    return config.variables(cfg, name, name == "server" and data.load("network.lua") or nil)
end
local function tofu(action,name)
    if action == "validate" then
        assert(#arg == 1,usage)
        if exists("infrastructure.lua") then config.load("infrastructure.lua") end
        if exists("inventory.lua") then inv.load("inventory.lua") end
        for _,stack in ipairs(stacks) do
            local dir = "stacks/" .. stack
            assert(exists(dir .. "/main.tf"), "Missing project stacks. Run infra prepare first.")
            local cmd = "tofu -chdir=" .. dir .. " "
            execute(cmd .. "init -input=false -backend=false -lockfile=readonly")
            execute(cmd .. "validate")
            execute(cmd .. "test")
        end
        return
    end
    assert(#arg == 2 and (name == "foundation" or name == "server"), usage)
    if action == "render" then print(data.json(variables(name))); return end
    local cmd = "tofu -chdir=stacks/" .. name .. " plan -input=false"
    if exists("infrastructure.lua") then
        assert(package.config:sub(1,1) == "/", "Use render with OpenTofu on Windows")
        for key,v in pairs(variables(name)) do
            local val = type(v) == "table" and data.json(v) or v
            assert(not val:find("'",1,true), "Unsupported variable value")
            cmd = cmd .. " -var '" .. key .. "=" .. val .. "'"
        end
    end
    execute(cmd)
end
local function select_hosts(action, selector)
    local generated = enrollment.list()
    local manual = exists("inventory.lua")
    if manual or next(generated) then
        local inventory = manual and inv.load("inventory.lua") or {hosts={}}
        local enrolled = next(generated) and inv.validate({hosts=generated}) or {hosts={}}
        for name, host in pairs(enrolled.hosts) do
            assert(not inventory.hosts[name], "Manual inventory already defines enrolled host " .. name)
            host.enrolled = true
            inventory.hosts[name] = host
        end
        return inv.select(inventory,selector)
    end
    assert(action ~= "inventory" and selector and selector:match("^[%w][%w._-]*$"),
        "Expected inventory.lua or an OpenSSH alias")
    return {{name=selector,ssh=selector,groups={}}}
end
local function remote(action,h,job_id,output)
    local ssh = "ssh -T -o BatchMode=yes -o StrictHostKeyChecking=yes -o ConnectTimeout=15"
    local path = os.getenv("WINLUA_SSH_CONFIG")
    if h.enrolled then
        ssh = ssh .. " -F " .. shell.quote(enrollment.ssh_config(h.name))
    elseif path then
        ssh = ssh .. " -F " .. quote(path)
    end
    if h.port then ssh = ssh .. " -p " .. h.port end
    ssh = ssh .. " " .. (h.ssh or (h.user .. "@" .. h.address))
    local expected = h.platform and (" " .. h.platform) or ""
    local function bootstrap(op)
        execute(ssh .. " sh -s -- " .. op .. expected .. " < " .. quote(root .. "bootstrap/ubuntu.sh"))
    end
    if action == "fetch" then
        jobs.fetch(ssh, job_id, output)
    elseif action == "run" and job_id then
        bootstrap("status")
        execute(ssh .. " sh -s -- " .. shell.quote(job_id) .. " < " .. quote(root .. "bootstrap/winlua-smoke.sh"))
    elseif action == "run" then
        local file = quote(arg[3])
        assert(arg[3]:match("%.lua$") and exists(arg[3]), "Expected a local Lua file")
        bootstrap("status")
        execute(ssh .. " exec .local/share/winlua/current/lua -E - < " .. file)
    else
        bootstrap(action)
    end
end
local function main()
    local action, selector = arg[1], arg[2]
    if not action or action == "--help" then print(usage); return end
    if action == "--version" then print("WinLua Infra v0.1.0"); return end
    if action == "prepare" and #arg == 1 then return prepare() end
    if action == "cloud-plan" and #arg > 2 then return cloud.plan(arg, variables) end
    if action == "cloud-apply" then return cloud.apply(arg) end
    if action == "digitalocean" then return require("lib.digitalocean").run(arg) end
    if action == "enroll" then
        if exists("inventory.lua") then
            assert(not inv.load("inventory.lua").hosts[selector], "Alias is already in manual inventory")
        end
        return enrollment.enroll(arg)
    end
    if action == "validate" or action == "render" or action == "cloud-plan" then
        return tofu(action,selector)
    end
    if action == "doctor" and #arg == 1 then
        assert(_VERSION == "Lua 5.5", "Use Lua 5.5")
        assert(exists(root .. "bootstrap/ubuntu.sh"))
        execute("ssh -V")
        print("Lua 5.5 controller ready. Target reachability not checked.")
        return
    end
    local job_id, output
    if action == "run" and arg[3] and arg[3]:match("^%-%-") then job_id = jobs.parse_run(arg) end
    if action == "fetch" then job_id, output = jobs.parse_fetch(arg) end
    if job_id then shell.posix(); shell.id(selector) end
    local list = action == "inventory" or action == "plan"
    local valid = {status=true,bootstrap=true,["bootstrap-apt"]=true,run=true}
    assert(job_id or (list and #arg <= 2) or (valid[action] and #arg == (action == "run" and 3 or 2)),usage)
    if action == "plan" and exists("infrastructure.lua") then
        local cfg = config.load("infrastructure.lua")
        print("Offline desired server:",cfg.server.name,cfg.region,cfg.server.image,cfg.server.size)
        print("Additional packages:",table.concat(cfg.server.packages,", "))
        if not selector and not exists("inventory.lua") and not next(enrollment.list()) then return end
    end
    local hosts = select_hosts(action,selector)
    for _,h in ipairs(hosts) do
        print(h.name, h.ssh or (h.user .. "@" .. h.address .. ":" .. (h.port or 22)),
            h.platform or "auto",table.concat(h.groups,","))
        if not list then remote(action,h,job_id,output) end
    end
    if action == "plan" then print("Offline plan: Ubuntu 24.04, XMake 3.1.3, Lua 5.5.1. No SSH or cloud changes.") end
end
local ok, err = pcall(main)
if not ok then io.stderr:write("infra: ",tostring(err),"\n"); os.exit(2) end
