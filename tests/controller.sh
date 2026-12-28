#!/bin/sh
# Exercise local validation, SSH command construction and exit propagation.
set -eu
d=$(mktemp -d)
trap 'rm -rf -- "$d"' EXIT
export PATH="$d:$PATH" TRACE="$d/trace"
unset WINLUA_SSH_CONFIG
cat > "$d/ssh" <<'MOCK'
#!/bin/sh
echo "$*" >> "$TRACE"
cat >/dev/null
case "$*" in
    *"status") exit 0 ;;
    *"current/lua"*) exit 37 ;;
    *) exit 99 ;;
esac
MOCK
chmod +x "$d/ssh"
reject() {
    if lua infra.lua "$@" 2>/dev/null; then exit 1; fi
}
lua infra.lua plan vm
reject bootstrap '-oProxyCommand=bad'
reject status 'host;false'
reject run vm 'file$(bad).lua'
reject cloud-plan '../bad'
reject bootstrap vm extra
test ! -f "$TRACE"
code=0
lua infra.lua run vm tests/remote.lua || code=$?
test "$code" = 37
grep -q 'BatchMode=yes' "$TRACE"
grep -q 'StrictHostKeyChecking=yes' "$TRACE"
echo "Controller checks passed"
