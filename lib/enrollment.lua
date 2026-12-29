local shell = require("lib.local")
local cloud = require("lib.cloud")
local data = require("lib.data")
local M = {}
local hosts = shell.directory .. "/hosts"

local function directory(alias)
    return hosts .. "/" .. shell.id(alias)
end

function M.list()
    local result = {}
    if package.config:sub(1, 1) ~= "/" or not shell.exists(hosts) then return result end
    local entries = shell.capture("for entry in " .. hosts
        .. "/*/host.lua; do if test -f \"$entry\"; then printf '%s\\n' \"$entry\"; fi; done")
    for path in entries:gmatch("[^\n]+") do
        local alias = path:match("^%.winlua%-infra/hosts/([%w_.-]+)/host%.lua$")
        assert(alias, "Invalid generated inventory path")
        local entry = data.load(path)
        result[alias] = {ssh=alias, platform=entry.platform, groups={"build", "cpu"}}
    end
    return result
end

function M.ssh_config(alias)
    return directory(alias) .. "/ssh_config"
end

local function ssh_path(path)
    local full = shell.absolute(path)
    assert(full:match("^[%w/._: -]+$"), "Unsupported OpenSSH configuration path: " .. full)
    return '"' .. full .. '"'
end

local function retire_proof(alias)
    local trusted = shell.command("ssh", "-T", "-F", M.ssh_config(alias), alias) .. " "
    shell.run(trusted .. shell.quote(
        "if [ -r /run/winlua-host-proof ]; then chmod 0600 /run/winlua-host-proof && : > /run/winlua-host-proof && chmod 000 /run/winlua-host-proof; fi")
        .. " </dev/null", "Host key pinned, but could not retire the remote enrollment proof")
end

local function proof_exchange(alias, state, address, proof, identity, platform)
    local target = directory(alias)
    if shell.exists(target) then
        local entry = data.load(target .. "/host.lua")
        assert(entry.state == state and entry.address == address and entry.platform == platform,
            "Alias is already enrolled. Choose a new alias for the new host.")
        retire_proof(alias)
        print("Already enrolled: " .. alias)
        return
    end
    shell.temporary(hosts, function(temp)
        local staged = temp .. "/" .. alias
        shell.private(staged)
        local pinned = staged .. "/known_hosts"
        local config = table.concat({
            "Host " .. alias,
            "  HostName " .. address,
            "  User deploy",
            "  HostKeyAlias " .. alias,
            "  HostKeyAlgorithms ssh-ed25519",
            "  UserKnownHostsFile " .. ssh_path(target .. "/known_hosts"),
            "  GlobalKnownHostsFile /dev/null",
            "  StrictHostKeyChecking yes",
            "  BatchMode yes",
            "  ForwardAgent no",
            "  UpdateHostKeys no",
            "  ConnectTimeout 8",
        }, "\n") .. "\n"
        if identity then
            config = config .. "  IdentityFile " .. ssh_path(identity) .. "\n  IdentitiesOnly yes\n"
        end
        local cfg = staged .. "/ssh_config"
        shell.write(cfg, config)
        local ssh = shell.command("ssh", "-T", "-F", cfg, "-o",
            "UserKnownHostsFile=" .. ssh_path(pinned), alias) .. " "
        local challenge = [[
set -eu
test -r /run/winlua-host-proof || exit 75
{ cat /run/winlua-host-proof; awk '{print $1, $2}' /etc/ssh/ssh_host_ed25519_key.pub; } | sha256sum
]]
        local checked = false
        for attempt = 1, 24 do
            local scanned, keys = pcall(shell.capture, shell.command("ssh-keyscan", "-T", "5", "-t",
                "ed25519", address) .. " 2>/dev/null")
            if scanned then
                local key
                for line in keys:gmatch("[^\r\n]+") do
                    if not line:match("^%s*#") and not line:match("^%s*$") then
                        local host, candidate = line:match("^(%S+) (ssh%-ed25519 [A-Za-z0-9+/=]+)%s*$")
                        assert(not key and host == address and candidate, "Expected a single Ed25519 host key")
                        key = candidate
                    end
                end
                assert(key, "Expected a single Ed25519 host key")
                shell.write(pinned, alias .. " " .. key .. "\n")
                local available, reply = pcall(shell.capture, ssh .. shell.quote(challenge) .. " </dev/null 2>/dev/null")
                if available then
                    local candidate = temp .. "/challenge"
                    shell.write(candidate, proof .. key .. "\n")
                    local answer = reply:match("^([0-9a-f]+)%s+%-%s*$")
                    assert(answer == shell.sha(candidate), "SSH host key did not match the provisioning proof")
                    checked = true
                    break
                end
            end
            if attempt < 24 then shell.run("sleep 8") end
        end
        assert(checked, "Could not verify the SSH host key. Check cloud-init, access rules and the operator key.")
        shell.run(ssh .. shell.quote("timeout 300 cloud-init status --wait") .. " </dev/null", "Cloud-init did not complete cleanly")
        shell.write(staged .. "/host.lua",
            ("return {state=%q,address=%q,platform=%q}\n"):format(state, address, platform))
        shell.run(shell.command("mv", "-n", staged, hosts))
        assert(not shell.exists(staged), "Alias was concurrently enrolled")
        retire_proof(alias)
        print("Enrolled " .. alias .. " from state " .. state)
    end)
end

function M.enroll(args)
    local alias = shell.id(args[2])
    local options = shell.options(args, 3, {state=true, identity=true, platform=true})
    local platform = options.platform or "linux-x64"
    assert(platform == "linux-x64" or platform == "linux-arm64", "Unsupported Ubuntu platform")
    assert(options.state, "Usage: infra enroll HOST --state NAME [--identity FILE] [--platform PLATFORM]")
    shell.private(shell.directory)
    shell.private(hosts)
    if options.identity then
        assert(os.execute(shell.command("test", "-f", shell.absolute(options.identity))), "SSH identity file does not exist")
    end
    return cloud.enrollment(options.state, function(address, proof)
        assert(#proof == 64 and proof:match("^[0-9a-f]+$"), "Invalid provisioning proof")
        return proof_exchange(alias, options.state, address, proof, options.identity, platform)
    end)
end

return M
