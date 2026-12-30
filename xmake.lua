set_project("winlua-infra")
task("infra")
    set_menu {
        usage = "xmake infra [options] [action] [host] [scriptname]",
        description = "Invoke the standalone Lua 5.5 controller",
        options = {
            {nil, "action", "v", "doctor", "Controller action"},
            {nil, "host", "v", nil, "OpenSSH alias or stack name"},
            {nil, "scriptname", "v", nil, "Local script for run or Droplet ID"},
            {nil, "state", "kv", nil, "Isolated server state"},
            {nil, "config", "kv", nil, "DigitalOcean watcher configuration"},
            {nil, "create", "k", nil, "Enable DigitalOcean watcher provisioning"},
            {nil, "out", "kv", nil, "Saved plan or artifact destination"},
            {nil, "plan", "kv", nil, "Saved plan to apply"},
            {nil, "destroy", "k", nil, "Plan deletion of the named server"},
            {nil, "identity", "kv", nil, "SSH identity for enrollment"},
            {nil, "platform", "kv", nil, "Platform for enrollment"},
            {nil, "job", "kv", nil, "Bundled job name for run or job ID for fetch"},
            {nil, "id", "kv", nil, "Job ID for run"}
        }
    }
    on_run(function ()
        import("core.base.option")
        local args = {"infra.lua", option.get("action") or "doctor"}
        for _, name in ipairs({"host", "scriptname"}) do
            if option.get(name) then table.insert(args, option.get(name)) end
        end
        for _, name in ipairs({"state", "config", "out", "plan", "identity", "platform", "job", "id"}) do
            local value = option.get(name)
            if value then
                table.insert(args, "--" .. name)
                table.insert(args, value)
            end
        end
        if option.get("destroy") then table.insert(args, "--destroy") end
        if option.get("create") then table.insert(args, "--create") end
        os.execv("lua", args, {curdir=os.projectdir()})
    end)
task_end()
