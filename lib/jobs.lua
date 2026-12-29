local shell = require("lib.local")
local M = {}
local files = {"model.lua", "metrics.json", "predictions.csv"}
local file_set = {["model.lua"]=true, ["metrics.json"]=true, ["predictions.csv"]=true}

function M.parse_run(args)
    local options = shell.options(args, 3, {job=true, id=true})
    assert(options.job == "winlua-smoke" and options.id, "Usage: infra run HOST --job winlua-smoke --id ID")
    return shell.id(options.id)
end

function M.parse_fetch(args)
    local options = shell.options(args, 3, {job=true, out=true})
    assert(options.job and options.out, "Usage: infra fetch HOST --job ID --out DIRECTORY")
    return shell.id(options.job), shell.absolute(options.out)
end

function M.fetch(ssh, id, output)
    shell.posix()
    assert(not shell.exists(output), "Output directory already exists: " .. output)
    local parent, name = output:match("^(.*)/([^/]+)$")
    assert(parent and parent ~= "" and name ~= "." and name ~= "..", "Expected a new output directory")
    shell.temporary(parent, function(temp)
        local staged = temp .. "/" .. name
        shell.private(staged)
        local function retrieve(file)
            local remote = "cd .local/share/winlua/jobs/" .. id .. "/training && test -f .complete && cat " .. file
            shell.run(ssh .. " " .. shell.quote(remote) .. " </dev/null > " .. shell.quote(staged .. "/" .. file),
                "Could not retrieve " .. file .. " for job " .. id)
        end
        retrieve("SHA256SUMS")
        local manifest = {}
        for line in shell.read(staged .. "/SHA256SUMS", 1024):gmatch("[^\n]+") do
            local digest, file = line:match("^([0-9a-f]+)  ([%w.]+)$")
            assert(file and file_set[file] and #digest == 64 and not manifest[file], "Invalid job checksum manifest")
            manifest[file] = digest
        end
        for _, file in ipairs(files) do
            assert(manifest[file], "Job checksum missing for " .. file)
            retrieve(file)
            assert(shell.sha(staged .. "/" .. file) == manifest[file], "Checksum mismatch for " .. file)
        end
        shell.run(shell.command("mv", "-n", "--", staged, parent), "Could not publish job results")
        assert(not shell.exists(staged), "Output directory was concurrently created")
        print("Verified model, metrics and predictions in " .. output)
    end)
end

return M
