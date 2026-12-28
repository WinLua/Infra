set_project("winlua-infra")
task("infra")
    set_menu {
        usage = "xmake infra [action] [host] [scriptname]",
        description = "Invoke the standalone Lua 5.5 controller",
        options = {
            {nil, "action", "v", "doctor", "Controller action"},
            {nil, "host", "v", nil, "OpenSSH alias or stack name"},
            {nil, "scriptname", "v", nil, "Local script for run"}
        }
    }
    on_run(function ()
        import("core.base.option")
        local args = {"infra.lua", option.get("action") or "doctor"}
        for _, name in ipairs({"host", "scriptname"}) do
            if option.get(name) then table.insert(args, option.get(name)) end
        end
        os.execv("lua", args, {curdir=os.projectdir()})
    end)
task_end()
