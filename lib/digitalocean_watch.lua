local shell = require("lib.local")
local config = require("lib.data")
local M = {}
local sku, cap = "gpu-4000adax1-20gb", 0.76
local sizes_path = "/v2/sizes?gpu_minimum=1&gpu_maximum=1&per_page=200"
local droplets_path = "/v2/droplets?per_page=200"
local image_path = "/v2/images/gpu-h100x1-base"
local prefix = "torch-n-test-ada-"

local function checked(api, method, path, payload)
    local value, status = api:request(method, path, payload)
    if not value then error(("DigitalOcean %s %s returned HTTP %s"):format(method, path, status), 0) end
    return value
end

local function pages(api, response, key)
    local result = {}
    repeat
        for _, value in ipairs(assert(response[key])) do result[#result+1] = value end
        local next_page = response.links and response.links.pages and response.links.pages.next
        response = next_page and checked(api, "GET", next_page)
    until not response
    return result
end

local function has(values, wanted)
    for _, value in ipairs(values) do if value == wanted then return true end end
    return false
end

local function workers(droplets)
    local result = {}
    for _, droplet in ipairs(droplets) do
        if droplet.name:sub(1, #prefix) == prefix then result[#result+1] = droplet end
    end
    return result
end

local function get_workers(api)
    return workers(pages(api, checked(api, "GET", droplets_path), "droplets"))
end

local function offer(sizes)
    local best
    for _, size in ipairs(sizes) do
        if size.slug == sku and size.available == true and size.price_hourly > 0
            and size.price_hourly <= cap then
            for _, region in ipairs(size.regions) do
                assert(region:match("^[a-z][a-z][a-z]%d+$"), "Invalid DigitalOcean region")
                if not best or size.price_hourly < best.hourly_usd
                    or (size.price_hourly == best.hourly_usd
                        and (region == "tor1" or (best.region ~= "tor1" and region < best.region))) then
                    best = {size=sku, region=region, hourly_usd=size.price_hourly}
                end
            end
        end
    end
    return best
end

local function date() return os.date("!%Y-%m-%dT%H:%M:%SZ") end

local function save(json, file, state)
    shell.write(file .. ".tmp", json.encode(state) .. "\n")
    assert(os.rename(file .. ".tmp", file))
end

local function load(json, file)
    local text = shell.read(file, 1024 * 1024)
    local result, pos, err = json.decode(text)
    assert(not err and type(result) == "table" and text:sub(pos):match("^%s*$")
        and result.size == sku and result.name == prefix .. result.region
        and result.region:match("^[a-z][a-z][a-z]%d+$") and result.hourly_usd > 0
        and result.hourly_usd <= cap, "Invalid Ada launch receipt")
    return result
end

local function ssh_key(value)
    local key_type, data = value:match("^(%S+)%s+(%S+)")
    assert(key_type and data, "Invalid SSH public key")
    return key_type .. " " .. data
end

local function preflight(api, cfg, stock)
    local paths = {"/v2/projects/" .. cfg.project_id, "/v2/firewalls/" .. cfg.firewall_id,
        "/v2/account/keys?per_page=200", image_path}
    if stock.region == cfg.vpc_region then paths[#paths+1] = "/v2/vpcs/" .. cfg.vpc_id end
    local project, fw, keys, image, vpc = table.unpack(api:get_many(paths))
    assert(project.project.name == cfg.project_name, "DigitalOcean project identity changed")
    assert(image.image.status == "available" and has(image.image.regions, stock.region),
        "DigitalOcean NVIDIA image unavailable in " .. stock.region)
    if vpc then assert(vpc.vpc.region == stock.region, "DigitalOcean VPC region changed") end
    local fw = fw.firewall
    local rules = fw.inbound_rules
    assert(fw.status == "succeeded" and has(fw.tags, cfg.tag) and #rules == 1,
        "Existing Infra SSH firewall is unavailable")
    local rule = rules[1]
    local sources = rule.sources
    assert(rule.protocol == "tcp" and rule.ports == "22" and #sources.addresses == 1
        and sources.addresses[1] == api:public_ipv4(cfg.ca_file) .. "/32",
        "Infra firewall must allow SSH from this controller only")
    for field, values in pairs(sources) do
        assert(field == "addresses" or (type(values) == "table" and not next(values)),
            "Infra firewall has an additional SSH source")
    end
    local public = ssh_key(shell.read(cfg.identity .. ".pub"))
    local key_id
    for _, key in ipairs(pages(api, keys, "ssh_keys")) do
        if key.name == cfg.key_name and ssh_key(key.public_key) == public then
            assert(not key_id, "Duplicate Infra SSH key")
            key_id = key.id
        end
    end
    assert(key_id and shell.exists(cfg.identity), "Infra SSH identity unavailable")
    return key_id, public, image.image.id
end

local function create(api, json, cfg, root, file, stock)
    local key, public, image = preflight(api, cfg, stock)
    local proof = shell.capture("openssl rand -hex 32"):match("^([0-9a-f]+)%s*$")
    assert(proof and #proof == 64, "Could not generate an enrollment proof")
    local cloud = {users={"default", {name="deploy", lock_passwd=true, shell="/bin/bash",
        ssh_authorized_keys={public}}}, ssh_pwauth=false,
        write_files={{path="/run/winlua-test-host-proof", owner="deploy:deploy", permissions="0400",
            defer=true, content=proof}}}
    stock.name, stock.phase, stock.checked_at = prefix .. stock.region, "submitting", date()
    local payload = {name=stock.name, size=sku, region=stock.region, image=image, ssh_keys={key},
        tags={cfg.tag}, backups=false, ipv6=false, public_networking=true,
        user_data="#cloud-config\n" .. json.encode(cloud)}
    if stock.region == cfg.vpc_region then payload.vpc_uuid = cfg.vpc_id end
    shell.write(root .. "/host-proof", proof)
    save(json, file, stock)
    local result, status = api:request("POST", "/v2/droplets", payload)
    if not result then
        if status == 400 or status == 409 or status == 422 or status == 429 then
            stock.phase, stock.rejected = "waiting", status
            save(json, file, stock)
        end
        error("DigitalOcean Ada create returned HTTP " .. status, 0)
    end
    stock.id, stock.created_at, stock.phase = result.droplet.id, result.droplet.created_at, "provisioning"
    save(json, file, stock)
    print(("Ada create accepted for Droplet %d at $%.2f/hr"):format(stock.id, stock.hourly_usd))
end

local function recover(api, json, root, file, state, path)
    local result, status = api:request("GET", path .. "/actions?per_page=200")
    if not result and status == 404 then
        print("Ada action history is unavailable. Holding the launch receipt.")
        return
    end
    assert(result, "Could not retrieve Ada action history")
    local failed, removed
    local actions = pages(api, result, "actions")
    for _, action in ipairs(actions) do
        if action.type == "create" then
            if action.status ~= "errored" then
                print("Ada create has an unconfirmed outcome. Holding the launch receipt.")
                return
            end
            failed = true
        end
        if action.type == "destroy" and action.status == "completed" then removed = true end
    end
    if not failed or not removed or #get_workers(api) > 0 then
        print("Ada Droplet is missing. Holding the receipt until a failed create is confirmed.")
        return
    end
    local archive = root .. "/failed/" .. state.id
    shell.private(archive)
    state.phase, state.archived_at, state.actions = "create_failed", date(), actions
    save(json, archive .. "/state.json", state)
    for _, name in ipairs({"known_hosts", "candidate_host_key"}) do
        if shell.exists(root .. "/" .. name) then
            assert(os.rename(root .. "/" .. name, archive .. "/" .. name))
        end
    end
    if shell.exists(root .. "/host-proof") then assert(os.remove(root .. "/host-proof")) end
    assert(os.remove(file))
    print("Archived failed Ada create " .. state.id .. ". Stock polling can resume.")
end

local function verify(root, cfg, address)
    assert(address:match("^%d+%.%d+%.%d+%.%d+$"), "Invalid Droplet IPv4 address")
    local pinned = root .. "/known_hosts"
    local function ssh(known, command)
        return shell.capture(shell.command("ssh", "-T", "-F", "/dev/null", "-i", cfg.identity,
            "-o", "IdentitiesOnly=yes", "-o", "BatchMode=yes", "-o", "ConnectTimeout=8",
            "-o", "ForwardAgent=no", "-o", "StrictHostKeyChecking=yes", "-o", "HostKeyAlgorithms=ssh-ed25519",
            "-o", "UserKnownHostsFile=" .. known, "-o", "GlobalKnownHostsFile=/dev/null",
            "deploy@" .. address, command) .. " </dev/null 2>/dev/null")
    end
    if not shell.exists(pinned) then
        local ok, line = pcall(shell.capture,
            shell.command("ssh-keyscan", "-T", "5", "-t", "ed25519", address) .. " 2>/dev/null")
        if not ok then return end
        local host, key = line:match("^(%S+) (ssh%-ed25519 [A-Za-z0-9+/=]+)%s*$")
        assert(host == address, "Unexpected Ada SSH host key")
        local candidate = root .. "/candidate_host_key"
        shell.write(candidate, host .. " " .. key .. "\n")
        ok, line = pcall(ssh, candidate, [[
set -eu
test -r /run/winlua-test-host-proof
{ cat /run/winlua-test-host-proof; awk '{print $1, $2}' /etc/ssh/ssh_host_ed25519_key.pub; } | sha256sum
]])
        if not ok then return end
        local expected = shell.temporary(root, function(dir)
            shell.write(dir .. "/challenge", shell.read(root .. "/host-proof", 64) .. key .. "\n")
            return shell.sha(dir .. "/challenge")
        end)
        assert(line:match("^([a-f0-9]+)%s+%-%s*$") == expected, "Ada host proof did not match")
        assert(os.rename(candidate, pinned))
    end
    local ok, info = pcall(ssh, pinned, [[
set -eu
cloud-init status | grep -x 'status: done'
nvidia-smi --query-gpu=name,memory.total,driver_version --format=csv,noheader | grep 'RTX 4000 Ada'
nvidia-smi | awk '/CUDA Version:/ {print; exit}'
if [ -r /run/winlua-test-host-proof ]; then
    chmod 0600 /run/winlua-test-host-proof
    : > /run/winlua-test-host-proof
    chmod 000 /run/winlua-test-host-proof
fi
]])
    if ok then return info end
end

local function advance(api, json, cfg, root, file, state)
    if state.phase == "submitting" then
        local candidate
        for _, worker in ipairs(get_workers(api)) do
            if worker.name == state.name and worker.size_slug == sku and worker.region.slug == state.region
                and has(worker.tags, cfg.tag) then
                assert(not candidate, "Multiple Ada launch candidates")
                candidate = worker
            end
        end
        if not candidate then print("Ada create outcome unresolved. Holding its receipt."); return end
        state.id, state.phase = candidate.id, "provisioning"
        save(json, file, state)
    end
    assert(state.phase == "provisioning" or state.phase == "active", "Invalid Ada launch phase")
    assert(math.type(state.id) == "integer" and state.id > 0, "Invalid Ada Droplet ID")
    local path = "/v2/droplets/" .. state.id
    local result, status = api:request("GET", path)
    if status == 404 then return recover(api, json, root, file, state, path) end
    assert(result, "DigitalOcean could not look up the Ada Droplet")
    local worker = result.droplet
    assert(worker.id == state.id and worker.name == state.name and worker.size_slug == sku
        and worker.region.slug == state.region, "DigitalOcean returned an unexpected Ada Droplet")
    if not state.project_assigned then
        checked(api, "POST", "/v2/projects/" .. cfg.project_id .. "/resources",
            {resources={"do:droplet:" .. state.id}})
        state.project_assigned = true
        save(json, file, state)
    end
    if worker.status ~= "active" then return end
    local address
    for _, network in ipairs(worker.networks.v4) do
        if network.type == "public" then address = network.ip_address; break end
    end
    if not address then return end
    if state.address ~= address then
        state.phase, state.address = "active", address
        save(json, file, state)
    end
    for _, firewall in ipairs(checked(api, "GET", path .. "/firewalls").firewalls) do
        if firewall.id == cfg.firewall_id and firewall.status == "succeeded" then
            local info = verify(root, cfg, address)
            if info then
                state.phase, state.verification, state.verified_at = "ready", info, date()
                save(json, file, state)
                if shell.exists(root .. "/host-proof") then assert(os.remove(root .. "/host-proof")) end
                print("Ada worker ready, Droplet " .. state.id .. "\n" .. info)
            else
                print("Ada worker active. Waiting for SSH and GPU readiness.")
            end
            return
        end
    end
end

function M.tick(api, json, cfg, root)
    local file = root and root .. "/state.json"
    local state = file and shell.exists(file) and load(json, file)
    if state and state.phase == "ready" then return end
    if state and state.phase ~= "waiting" then return advance(api, json, cfg, root, file, state) end
    local sizes, droplets = table.unpack(api:get_many({sizes_path, droplets_path}))
    local existing = workers(pages(api, droplets, "droplets"))
    if #existing > 0 then
        print("Existing Ada worker " .. existing[1].id .. ". No additional worker requested.")
        if root then return end
    end
    local stock = offer(pages(api, sizes, "sizes"))
    if not stock then print("No RTX 4000 Ada stock at or below $0.76/hr."); return end
    print(("RTX 4000 Ada available in %s at $%.2f/hr"):format(stock.region, stock.hourly_usd))
    if root then create(api, json, cfg, root, file, stock) end
end

function M.run(args)
    shell.posix()
    local options = shell.options(args, 3, {config=true, state=true, create="flag"})
    assert(options.config and (options.create == true) == (options.state ~= nil),
        "Usage: infra digitalocean watch --config FILE [--create --state DIRECTORY]")
    local settings = config.load(options.config)
    for _, field in ipairs({"project_id", "project_name", "firewall_id", "tag", "key_name", "vpc_id", "vpc_region"}) do
        shell.id(settings[field])
    end
    settings.identity = shell.absolute(settings.identity)
    settings.ca_file = shell.absolute(settings.ca_file)
    local path, cpath = os.getenv("WINLUA_INFRA_LUA_PATH"), os.getenv("WINLUA_INFRA_LUA_CPATH")
    if path then package.path = package.path .. ";" .. path end
    if cpath then package.cpath = cpath end
    local digitalocean = require("lib.digitalocean_api")
    local function run(root)
        return M.tick(digitalocean.new(settings.ca_file), digitalocean.json, settings, root)
    end
    if not options.create then return run() end
    local state = shell.absolute(options.state)
    shell.private(state)
    local lock = state .. "/.watch-lock"
    if not os.execute(shell.command("mkdir", "-m", "700", lock) .. " 2>/dev/null") then
        print("Ada watcher lock is held. Skipping this check.")
        return
    end
    return shell.with_cleanup(function() return run(state) end,
        function() shell.run(shell.command("rmdir", lock)) end)
end

return M
