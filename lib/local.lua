-- POSIX controller helpers. The original inventory-only commands also work on Windows.
local M = {directory = ".winlua-infra"}

function M.quote(value)
    assert(type(value) == "string" and not value:find("%z"), "Invalid shell argument")
    return "'" .. value:gsub("'", "'\\''") .. "'"
end

function M.command(...)
    local args = {...}
    for index, value in ipairs(args) do args[index] = M.quote(value) end
    return table.concat(args, " ")
end

function M.run(command, message)
    local ok, _, code = os.execute(command)
    assert(ok, (message or "Command failed") .. " (exit " .. tostring(code) .. ")")
end

function M.capture(command, message, limit)
    local pipe = assert(io.popen(command, "r"))
    local result = pipe:read((limit or 65536) + 1) or ""
    local ok = pipe:close()
    assert(ok and #result <= (limit or 65536), message or "Could not read command output")
    return result
end

function M.exists(path)
    local q = M.quote(path)
    return os.execute("test -e " .. q .. " || test -L " .. q) == true
end

function M.read(path, limit)
    local file <close> = assert(io.open(path, "rb"))
    local result = file:read((limit or 65536) + 1) or ""
    assert(#result <= (limit or 65536), "File is too large: " .. path)
    return result
end

function M.write(path, contents)
    local file <close> = assert(io.open(path, "wb"))
    assert(file:write(contents))
    assert(file:flush())
end

function M.id(value)
    assert(type(value) == "string" and #value <= 63 and value:match("^[A-Za-z0-9][A-Za-z0-9_.-]*$"),
        "Expected a name of up to 63 letters, digits, dots, underscores or hyphens")
    return value
end

function M.options(args, first, allowed)
    local result = {}
    while first <= #args do
        local key = args[first]:match("^%-%-([a-z-]+)$")
        assert(key and allowed[key] and result[key] == nil, "Unexpected or repeated option " .. args[first])
        if allowed[key] == "flag" then
            result[key] = true
            first = first + 1
        else
            local value = args[first + 1]
            assert(value and value ~= "" and not value:match("^%-%-"), "Missing value for " .. args[first])
            result[key] = value
            first = first + 2
        end
    end
    return result
end

function M.posix()
    assert(package.config:sub(1, 1) == "/", "This command requires a POSIX controller")
end

function M.private(path)
    M.posix()
    assert(os.execute(M.command("test", "!", "-L", path)), "Refusing a symlink at " .. path)
    M.run("umask 077; " .. M.command("mkdir", "-p", "--", path), "Could not create " .. path)
    M.run(M.command("chmod", "700", path), "Could not protect " .. path)
end

function M.absolute(path)
    assert(type(path) == "string" and path ~= "" and not path:find("[%c]"), "Invalid path")
    if path:sub(1, 1) == "/" then return path end
    return M.capture("pwd -P"):gsub("\n$", "") .. "/" .. path
end

function M.sha(path)
    local value = M.capture(M.command("openssl", "dgst", "-sha256") .. " < " .. M.quote(path))
    local digest = value:match("([0-9a-f]+)%s*$")
    assert(digest and #digest == 64, "Could not calculate SHA-256")
    return digest
end

function M.with_cleanup(work, cleanup)
    local ok, result = pcall(work)
    local cleaned, issue = pcall(cleanup)
    if not ok then error(result, 0) end
    if not cleaned then error(issue, 0) end
    return result
end

function M.temporary(parent, work)
    local path = M.capture(M.command("mktemp", "-d", parent .. "/.tmp.XXXXXXXX")):gsub("\n$", "")
    return M.with_cleanup(function() return work(path) end,
        function() M.run(M.command("rm", "-rf", "--", path)) end)
end

return M
