#!/bin/sh
# Project-relative paths, sorted groups and cloud-plan inputs. No real SSH or cloud.
set -eu
root=$(pwd)
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
cp examples/torch-n/*.lua "$tmp"
cd "$tmp"
export PATH="$tmp:$PATH"
unset WINLUA_SSH_CONFIG
cat > ssh <<'MOCK'
#!/bin/sh
echo "$*" >> trace
cat >/dev/null
MOCK
cat > tofu <<'MOCK'
#!/bin/sh
printf '%s\n' "$@" > args
MOCK
chmod +x ssh tofu
cli() { lua "$root/infra.lua" "$@"; }
cli prepare
if cli prepare 2>/dev/null; then exit 1; fi
test -f stacks/server/.terraform.lock.hcl
cli inventory | grep -q torch-n-cpu
cli render foundation | grep -q '"name":"torch-n-lab"'
if cli render server 2>/dev/null; then exit 1; fi
echo 'return {region="tor1", vpc_uuid="vpc-1", tag="test", firewall_id="fw-1"}' > network.lua
cli render server | grep -Fq '"additional_packages":["cmake","ninja-build"]'
cli cloud-plan server
grep -Fxq 'additional_packages=["cmake","ninja-build"]' args
cat > inventory.lua <<'DATA'
return {hosts={
  z={ssh="lab",platform="linux-x64",groups={"cpu"}},
  a={user="deploy",address="192.0.2.1",port=2222,platform="linux-arm64",groups={"cpu"}}
}}
DATA
if cli status typo 2>/dev/null; then exit 1; fi
test ! -f trace
cli status @cpu
sed -n '1p' trace | grep -q -- '-p 2222 deploy@192.0.2.1 sh -s -- status linux-arm64'
sed -n '2p' trace | grep -q 'lab sh -s -- status linux-x64'
cli run z check.lua
grep -q 'lab exec .local/share/winlua/current/lua' trace
echo 'Project and group checks passed'
