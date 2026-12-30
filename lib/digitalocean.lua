-- Account inventory comes from DigitalOcean, independent of any OpenTofu state.
local shell = require("lib.local")
local M = {}

local function get(path, file)
    local token = os.getenv("DIGITALOCEAN_TOKEN")
    assert(token and token:match("^[%w_-]+$"), "Set DIGITALOCEAN_TOKEN from your secret manager")
    local url = "https://api.digitalocean.com/v2/droplets" .. path
    -- Keep the bearer header out of process arguments and logs.
    shell.run([[printf 'header = "Authorization: Bearer %s"\n' "$DIGITALOCEAN_TOKEN" | ]]
        .. shell.command("curl", "-q", "--config", "-", "--proto", "=https", "--fail", "--silent",
            "--show-error", "--retry", "2", "--max-time", "30", "--output", file, url),
        "DigitalOcean API request failed")
end

local fields = [[ [.id, .name, .status, .region.slug, .size_slug,
    ([.networks.v4[]? | select(.type == "public") | .ip_address] | join(","))] | @tsv ]]

function M.run(args)
    shell.posix()
    local action = args[2]
    if action == "watch" then return require("lib.digitalocean_watch").run(args) end
    assert((action == "list" and #args == 2)
        or (action == "status" and #args == 3 and args[3]:match("^%d+$")),
        "Usage: infra digitalocean list | infra digitalocean status DROPLET_ID")
    assert(os.execute("command -v jq >/dev/null"), "DigitalOcean inventory requires jq")
    local parent = os.getenv("TMPDIR") or "/tmp"
    shell.temporary(parent:gsub("/$", ""), function(temp)
        local response = temp .. "/response.json"
        local function jq(filter)
            return shell.command("jq", "-r", filter, response)
        end
        print("ID\tNAME\tSTATUS\tREGION\tSIZE\tPUBLIC_IPV4")
        if action == "status" then
            get("/" .. args[3], response)
            local filter = "if (.droplet.id | tostring) == $id then .droplet | " .. fields
                .. " else error(\"unexpected Droplet\") end"
            shell.run(shell.command("jq", "-r", "--arg", "id", args[3], filter, response),
                "Invalid DigitalOcean Droplet response")
            return
        end
        local page = 1
        while true do
            get("?per_page=100&page=" .. page, response)
            shell.run(jq("if (.droplets | type) == \"array\" then .droplets[] | " .. fields
                .. " else error(\"expected droplet list\") end"), "Invalid DigitalOcean list response")
            local next_page = shell.capture(jq(".links.pages.next // empty"))
            if next_page == "" then break end
            page = page + 1
        end
    end)
end

return M
