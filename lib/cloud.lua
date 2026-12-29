local shell = require("lib.local")
local data = require("lib.data")
local M = {}

local function tofu(directory, ...)
    -- The named state must stay within this explicitly selected stack.
    return "unset TF_WORKSPACE TF_DATA_DIR TF_CLI_ARGS TF_CLI_ARGS_init TF_CLI_ARGS_plan"
        .. " TF_CLI_ARGS_apply TF_CLI_ARGS_output TF_CLI_CONFIG_FILE TF_VAR_host_proof; "
        .. "export TF_IN_AUTOMATION=1 TF_WORKSPACE=default; " .. shell.command("tofu", "-chdir=" .. directory, ...)
end

local function dir(name)
    assert(shell.id(name):match("^[a-z0-9][a-z0-9-]*$"), "Use a lowercase named server state")
    return shell.directory .. "/states/" .. name
end

local server_files = {"main.tf", "versions.tf", ".terraform.lock.hcl", "cloud-init.yaml.tftpl"}
local backend = [[terraform {
  backend "local" {
    path = "terraform.tfstate"
  }
}
]]

local function with_state(name, create, work)
    shell.private(shell.directory)
    shell.private(shell.directory .. "/states")
    local directory = dir(name)
    if create and not shell.exists(directory) then
        shell.temporary(shell.directory .. "/states", function(temp)
            local staged = temp .. "/" .. name
            shell.private(staged)
            for _, file in ipairs(server_files) do
                shell.write(staged .. "/" .. file, shell.read("stacks/server/" .. file, 262144))
            end
            shell.write(staged .. "/infra_backend.tf", backend)
            local proof = shell.capture("openssl rand -hex 32"):match("^([0-9a-f]+)%s*$")
            assert(proof and #proof == 64, "Could not generate the enrollment proof")
            shell.write(staged .. "/host-proof", proof)
            shell.run(shell.command("mv", "-n", staged, shell.directory .. "/states"))
        end)
    end
    assert(shell.exists(directory .. "/host-proof"), "Unknown named server state: " .. name)
    assert(shell.read(directory .. "/infra_backend.tf") == backend, "Named server state must use its isolated local backend")
    local lock = directory .. "/.infra-lock"
    shell.run(shell.command("mkdir", "--", lock), "Server state is in use")
    return shell.with_cleanup(function() return work(directory) end,
        function() shell.run(shell.command("rmdir", "--", lock)) end)
end

function M.plan(args, variables)
    local options = shell.options(args, 3, {state=true, out=true, destroy="flag"})
    assert(args[2] == "server" and options.state and options.out,
        "Usage: infra cloud-plan server --state NAME --out FILE [--destroy]")
    local output = shell.absolute(options.out)
    assert(not shell.exists(output), "Saved plan already exists: " .. output)
    return with_state(options.state, not options.destroy, function(directory)
        local vars = variables("server")
        vars.host_proof = shell.read(directory .. "/host-proof", 64)
        local input = directory .. "/inputs.tfvars.json"
        shell.write(input, data.json(vars))
        local override = directory .. "/infra_destroy_override.tf"
        assert(not shell.exists(override), "Unexpected destroy override in the named stack")
        shell.run(tofu(directory, "init", "-input=false", "-lockfile=readonly"))
        shell.temporary(directory, function(temp)
            local plan = shell.absolute(temp .. "/plan")
            local command = tofu(directory, "plan", "-input=false", "-var-file=inputs.tfvars.json", "-out=" .. plan)
            if options.destroy then
                assert(shell.exists(directory .. "/terraform.tfstate"), "Named server state has no local state file")
                shell.write(override, [[resource "digitalocean_droplet" "server" {
  lifecycle {
    prevent_destroy = false
  }
}
]])
                command = command .. " -destroy"
            end
            shell.with_cleanup(function() shell.run(command, "OpenTofu plan failed") end, function()
                if options.destroy then assert(os.remove(override)) end
            end)
            local digest = shell.sha(plan)
            shell.write(directory .. "/" .. digest .. ".reviewed", options.destroy and "destroy\n" or "plan\n")
            shell.run("umask 077; set -C; cat " .. shell.quote(plan) .. " > " .. shell.quote(output),
                "Could not save plan without overwriting an existing path")
            print("Saved plan SHA-256 " .. digest .. " (" .. options.state .. ")")
        end)
    end)
end

function M.apply(args)
    local options = shell.options(args, 3, {state=true, plan=true})
    assert(args[2] == "server" and options.state and options.plan,
        "Usage: infra cloud-apply server --state NAME --plan FILE")
    local input = shell.absolute(options.plan)
    return with_state(options.state, false, function(directory)
        shell.temporary(directory, function(temp)
            local plan = shell.absolute(temp .. "/plan")
            shell.run(shell.command("cp", "--", input, plan), "Could not copy saved plan")
            local record = directory .. "/" .. shell.sha(plan) .. ".reviewed"
            assert(shell.exists(record), "Plan was not produced by Infra for the selected server state")
            shell.run(tofu(directory, "apply", "-input=false", plan), "OpenTofu apply failed")
            assert(os.remove(record))
        end)
    end)
end

function M.enrollment(name, enroll)
    return with_state(name, false, function(directory)
        local address = shell.capture(tofu(directory, "output", "-raw", "address"), "Server has no applied address")
        local a, b, c, d = address:match("^(%d+)%.(%d+)%.(%d+)%.(%d+)$")
        assert(a and #address <= 15, "Invalid server address in state")
        for _, octet in ipairs({a,b,c,d}) do assert(tonumber(octet) <= 255, "Invalid server address in state") end
        return enroll(address, shell.read(directory .. "/host-proof", 64))
    end)
end

return M
