-- Read-only CPU worker preflight. No training, clone or package installation.
local function capture(command)
    local proc = assert(io.popen(command))
    local output = proc:read("a")
    assert(proc:close(), command .. " failed")
    return output:match("^[^\n]+") or ""
end
local prefix = 'export PATH="$HOME/.local/share/winlua/current:$PATH"; '
print("Torch-N CPU host", capture("uname -sm"))
print("Runtime", capture(prefix .. "lua -v"))
print("C compiler", capture("cc --version"))
print("C++ compiler", capture("c++ --version"))
print("Build tool", capture(prefix .. "xmake --version"))
print("Packages", capture(prefix .. "xrepo --version"))
print("Available CPUs", capture("nproc"))
print("Memory", capture("grep MemTotal /proc/meminfo"))
print("Home storage", capture('df -h "$HOME" | tail -1'))
print("Preflight passed. Torch-N itself has not been built.")
