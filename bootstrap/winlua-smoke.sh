#!/bin/sh
set -eu
id=${1:?missing job ID}
case "$id" in *[!A-Za-z0-9_.-]*|[!A-Za-z0-9]*) exit 2;; esac
umask 077
real_home="$HOME"
export PATH="$real_home/.local/share/winlua/current:$PATH"
jobs="$real_home/.local/share/winlua/jobs"
mkdir -p "$jobs"
run="$jobs/$id"
mkdir "$run" || { echo "Job ID already exists: $id" >&2; exit 1; }
printf 'RUN=%s\n' "$run"
export WINLUA_ACCEPT_ROOT="$run"
mkdir -p "$run/home" "$run/example" "$run/training"
export HOME="$run/home" XDG_CACHE_HOME="$run/home/.cache" XMAKE_STATS=false XMAKE_COLORTERM=nocolor GIT_TERMINAL_PROMPT=0
export XMAKE_GLOBALDIR="$run/global" XMAKE_PKG_INSTALLDIR="$run/packages" XMAKE_PKG_CACHEDIR="$run/cache" WINLUA_ROCKS_ROOT="$run/rocks"
cd "$run"
xrepo add-repo winlua https://github.com/WinLua/Packages.git
xrepo install -y -j 2 winlua
cat > "$run/native.sh" <<'WINLUA_PAYLOAD'
set -eu
command -v lua
command -v luac
command -v luarocks
command -v xmake
case "$(command -v lua)" in
    "$WINLUA_ACCEPT_ROOT"/packages/*) ;;
    *) echo "Lua is outside the clean Xrepo install" >&2; exit 1 ;;
esac
lua -v
luac -v
luarocks --version
luarocks config rocks_trees
cd "$WINLUA_ACCEPT_ROOT/example"
cp "$WINLUA_EXAMPLES/"* .
xmake -j 2
lua -e 'package.cpath="out/?.so;"..package.cpath; assert(require("hello")=="hello from WinLua"); print("XMAKE_MODULE=PASS")'
luarocks make winlua-hello-0.1-1.rockspec
lua -e 'assert(require("hello")=="hello from WinLua"); print("LUAROCKS_MODULE=PASS")'
WINLUA_PAYLOAD
cat > "$run/training/fit.lua" <<'WINLUA_PAYLOAD'

local function sigmoid(z)
    return 1 / (1 + math.exp(-z))
end

local function samples(side, offset_x, offset_y)
    local rows = {}
    for i = 1, side do
        for j = 1, side do
            local x = (i - (side + 1) / 2 + offset_x) * 2 / side
            local y = (j - (side + 1) / 2 + offset_y) * 2 / side
            local product = x * y
            rows[#rows + 1] = {features = {1, x, y, product}, label = product > 0 and 1 or 0}
        end
    end
    return rows
end

local function probability(weights, row)
    local score = 0
    for index, weight in ipairs(weights) do
        score = score + weight * row.features[index]
    end
    return sigmoid(score)
end

local function cross_entropy(p, label)
    return label == 1 and -math.log(p) or -math.log(1 - p)
end

local function train()
    local rows = samples(20, 0, 0)
    local weights = {0, 0, 0, 0}
    local epochs, learning_rate = 250, 2
    for _ = 1, epochs do
        local gradient = {0, 0, 0, 0}
        for _, row in ipairs(rows) do
            local error = probability(weights, row) - row.label
            for index, feature in ipairs(row.features) do
                gradient[index] = gradient[index] + error * feature
            end
        end
        for index, derivative in ipairs(gradient) do
            weights[index] = weights[index] - learning_rate * derivative / #rows
        end
    end
    local loss = 0
    for _, row in ipairs(rows) do
        loss = loss + cross_entropy(probability(weights, row), row.label)
    end
    loss = loss / #rows
    assert(loss < math.log(2), "training failed to reduce loss")
    local model <close> = assert(io.open("model.lua", "w"))
    assert(model:write(string.format([[
return {
    type = "logistic_regression",
    feature_order = {"bias", "x", "y", "x_times_y"},
    weights = {%.17g, %.17g, %.17g, %.17g},
    train_samples = %d,
    epochs = %d,
    initial_train_loss = %.17g,
    final_train_loss = %.17g,
}
]], table.unpack({weights[1], weights[2], weights[3], weights[4], #rows, epochs, math.log(2), loss}))))
end

local function evaluate()
    local model = assert(loadfile("model.lua", "t", {}))()
    local rows = samples(18, 0.21, -0.13)
    local predictions <close> = assert(io.open("predictions.csv", "w"))
    assert(predictions:write("x,y,label,prediction,probability\n"))
    local correct, loss = 0, 0
    for _, row in ipairs(rows) do
        local p = probability(model.weights, row)
        local prediction = p >= 0.5 and 1 or 0
        if prediction == row.label then
            correct = correct + 1
        end
        loss = loss + cross_entropy(p, row.label)
        assert(predictions:write(string.format("%.9f,%.9f,%d,%d,%.9f\n",
            row.features[2], row.features[3], row.label, prediction, p)))
    end
    local accuracy = correct / #rows
    assert(accuracy >= 0.95, "reloaded model failed the accuracy threshold")
    local metrics <close> = assert(io.open("metrics.json", "w"))
    assert(metrics:write(string.format([[
{
  "model": "logistic_regression",
  "data": "synthetic quadrant classification",
  "train_samples": %d,
  "epochs": %d,
  "test_samples": %d,
  "test_correct": %d,
  "initial_train_loss": %.9f,
  "final_train_loss": %.9f,
  "test_loss": %.9f,
  "test_accuracy": %.9f
}
]], model.train_samples, model.epochs, #rows, correct,
        model.initial_train_loss, model.final_train_loss, loss / #rows, accuracy)))
    print(string.format("MODEL_RELOAD=PASS (%d/%d correct)", correct, #rows))
end

if arg[1] == "train" then
    train()
elseif arg[1] == "eval" then
    evaluate()
else
    error("expected train or eval")
end
WINLUA_PAYLOAD
cat > "$run/training/xmake.lua" <<'WINLUA_PAYLOAD'
task("train-smoke")
    set_menu({usage = "xmake train-smoke", description = "Train and evaluate the CPU smoke model"})
    on_run(function ()
        os.vrunv("lua", {"-E", "fit.lua", "train"})
        os.vrunv("lua", {"-E", "fit.lua", "eval"})
    end)
WINLUA_PAYLOAD
xrepo env -b winlua sh "$run/native.sh"
printf 'WINLUA_ACCEPTANCE=PASS\n'
cd "$run/training"
xrepo env -b winlua xmake train-smoke
cat metrics.json
sha256sum model.lua metrics.json predictions.csv > SHA256SUMS
: > .complete
printf 'WINLUA_TRAINING=PASS\n'
