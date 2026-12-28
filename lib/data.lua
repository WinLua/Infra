-- Read a bounded subset of Lua table literals. Never evaluate a project file.
local M = {}
function M.load(file)
    local f = assert(io.open(file, "rb"))
    local s = f:read(65537) or ""
    f:close()
    assert(#s <= 65536, file .. ": maximum size is 64 KiB")
    local pos = 1
    local function check(ok, msg)
        if not ok then error(file .. " at byte " .. pos .. ": " .. msg, 0) end
    end
    local function skip()
        repeat
            pos = s:match("^%s*()", pos)
            local stop = s:match("^%-%-[^\n]*()", pos)
            if not stop then return end
            pos = stop
        until false
    end
    local function take(token)
        skip()
        if s:sub(pos, pos+#token-1) == token then
            pos = pos + #token
            return true
        end
    end
    local function text()
        local quote = s:sub(pos,pos)
        check(quote == '"' or quote == "'", "expected quoted string")
        local stop = s:find(quote, pos+1, true)
        check(stop, "unclosed string")
        local value = s:sub(pos+1,stop-1)
        check(not value:find("[%c\\]"), "control characters and escapes are unsupported")
        pos = stop+1
        return value
    end
    local function value(depth)
        check(depth <= 12, "too deeply nested")
        if take("{") then
            local t, array = {}, nil
            while not take("}") do
                local key, stop = s:match("^([%a_][%w_]*)%s*=()", pos)
                if key then
                    pos = stop
                elseif take("[") then
                    skip()
                    key = text()
                    check(take("]") and take("="), "expected ] =")
                end
                check(array == nil or array == (key == nil), "mixed map and array")
                array = key == nil
                key = key or (#t+1)
                check(t[key] == nil, "duplicate key " .. key)
                t[key] = value(depth+1)
                if not take(",") and not take(";") then
                    check(take("}"), "expected comma or closing brace")
                    break
                end
            end
            return t
        end
        local digits, stop = s:match("^(%d+)()",pos)
        if digits then pos = stop; return tonumber(digits) end
        if take("true") then return true end
        if take("false") then return false end
        return text()
    end
    check(take("return"), "expected return")
    local result = value(1)
    take(";")
    skip()
    check(pos > #s and type(result) == "table", "expected one returned table")
    return result
end

-- Render the validated OpenTofu inputs. Only additional_packages may be empty.
function M.json(v)
    if type(v) == "string" then
        assert(not v:find("%c"), "control characters in input")
        return '"' .. v:gsub('\\','\\\\'):gsub('"','\\"') .. '"'
    elseif type(v) == "table" then
        local parts = {}
        if v[1] or not next(v) then
            for i, item in ipairs(v) do parts[i] = M.json(item) end
            return "[" .. table.concat(parts,",") .. "]"
        end
        for k,item in pairs(v) do
            parts[#parts+1] = M.json(k) .. ":" .. M.json(item)
        end
        table.sort(parts)
        return "{" .. table.concat(parts,",") .. "}"
    end
    assert(type(v) == "number" or type(v) == "boolean", "unsupported value")
    return tostring(v)
end
return M
