#!/bin/sh
# Mock cloud and SSH boundaries. No credentials, network or resources required.
set -eu
root=$(pwd)
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
mkdir "$tmp/bin" "$tmp/project" "$tmp/remote"
export MOCK_DIR="$tmp" PATH="$tmp/bin:$PATH"
unset WINLUA_SSH_CONFIG
cd "$tmp/project"
cp "$root/examples/torch-n/infrastructure.lua" .
printf 'return {region="tor1",vpc_uuid="vpc-1",tag="lab-managed",firewall_id="fw-1"}\n' > network.lua
cat > "$tmp/bin/tofu" <<'MOCK'
#!/bin/sh
set -eu
cd "${1#-chdir=}"
shift
case "$1" in
    init) ;;
    plan)
        plan= mode=normal
        for arg; do
            case "$arg" in
                -out=*) plan=${arg#-out=};;
                -destroy)
                    grep -q 'prevent_destroy = false' infra_destroy_override.tf
                    mode=destroy;;
            esac
        done
        printf '%s %s\n' "$PWD" "$mode" > "$plan"
        ;;
    apply)
        for plan; do :; done
        grep -Fq "$PWD " "$plan"
        printf '%s\n' "$PWD" >> "$MOCK_DIR/applied"
        touch terraform.tfstate
        ;;
    output) test -f terraform.tfstate; printf 192.0.2.10;;
    *) exit 99;;
esac
MOCK
cat > "$tmp/bin/ssh-keyscan" <<'MOCK'
#!/bin/sh
printf '# 192.0.2.10:22 SSH-2.0-OpenSSH\n192.0.2.10 ssh-ed25519 AAAATESTKEY\n'
MOCK
cat > "$tmp/bin/ssh" <<'MOCK'
#!/bin/sh
set -eu
printf '%s\n' "$*" >> "$MOCK_DIR/ssh"
case "$*" in
    *'sha256sum'*)
        if [ -f "$MOCK_DIR/wrong-key" ]; then printf '%064d  -\n' 0; exit; fi
        { cat .winlua-infra/states/smoke/host-proof; printf 'ssh-ed25519 AAAATESTKEY\n'; } |
            openssl dgst -sha256 | awk '{print $NF "  -"}'
        ;;
    *'cloud-init status'*|*'chmod 0600 /run/'*) ;;
    *'sh -s -- status'*) cat >/dev/null;;
    *'sh -s -- acceptance-01'*) grep -q 'xmake train-smoke';;
    *'acceptance-01/training && test -f .complete && cat SHA256SUMS') cat "$MOCK_DIR/remote/SHA256SUMS";;
    *'acceptance-01/training && test -f .complete && cat model.lua') cat "$MOCK_DIR/remote/model.lua";;
    *'acceptance-01/training && test -f .complete && cat metrics.json') cat "$MOCK_DIR/remote/metrics.json";;
    *'acceptance-01/training && test -f .complete && cat predictions.csv') cat "$MOCK_DIR/remote/predictions.csv";;
    *) exit 99;;
esac
MOCK
cat > "$tmp/bin/curl" <<'MOCK'
#!/bin/sh
set -eu
read -r header
case "$header" in *'Bearer mock-only'*) ;; *) exit 99;; esac
for arg; do
    if [ "${prev:-}" = --output ]; then output=$arg; fi
    prev=$arg
done
case "$arg" in
    'https://api.digitalocean.com/v2/droplets?per_page=100&page=1')
        printf '%s\n' '{"droplets":[{"id":5,"name":"builder","status":"active","region":{"slug":"tor1"},"size_slug":"s-2vcpu-4gb","networks":{"v4":[{"type":"public","ip_address":"192.0.2.10"}]}}],"links":{"pages":{"next":"https://api.digitalocean.com/v2/droplets?page=2"}}}' > "$output";;
    'https://api.digitalocean.com/v2/droplets?per_page=100&page=2')
        printf '%s\n' '{"droplets":[{"id":6,"name":"worker","status":"off","region":{"slug":"tor1"},"size_slug":"s-2vcpu-4gb","networks":{"v4":[]}}]}' > "$output";;
    'https://api.digitalocean.com/v2/droplets/5')
        printf '%s\n' '{"droplet":{"id":5,"name":"builder","status":"active","region":{"slug":"tor1"},"size_slug":"s-2vcpu-4gb","networks":{"v4":[]}}}' > "$output";;
    *) exit 99;;
esac
MOCK
chmod +x "$tmp/bin/"*
cli() { lua "$root/infra.lua" "$@"; }
reject() { if cli "$@" > "$tmp/refused" 2>&1; then echo "Unexpected success: $*"; exit 1; fi; }
cli prepare
cli cloud-plan server --state smoke --out create.tfplan
cli cloud-plan server --state other --out other.tfplan
reject cloud-plan server --state smoke --out create.tfplan
reject cloud-apply server --state other --plan create.tfplan
cp create.tfplan changed.tfplan
echo modified >> changed.tfplan
reject cloud-apply server --state smoke --plan changed.tfplan
test ! -f "$tmp/applied"
cli cloud-apply server --state smoke --plan create.tfplan
reject cloud-apply server --state smoke --plan create.tfplan
cli cloud-plan server --state smoke --out destroy.tfplan --destroy
test ! -e .winlua-infra/states/smoke/infra_destroy_override.tf
grep -q 'prevent_destroy = true' .winlua-infra/states/smoke/main.tf
cli cloud-apply server --state smoke --plan destroy.tfplan
test "$(wc -l < "$tmp/applied" | tr -d ' ')" -eq 2
: > "$tmp/wrong-key"
reject enroll smoke --state smoke
grep -q 'did not match the provisioning proof' "$tmp/refused"
test ! -e .winlua-infra/hosts/smoke/host.lua
rm "$tmp/wrong-key"
cli enroll smoke --state smoke
cli inventory | grep -q 'smoke'
cli status smoke
grep -q 'StrictHostKeyChecking=yes.*ssh_config' "$tmp/ssh"
cli run smoke --job winlua-smoke --id acceptance-01
reject run @cpu --job winlua-smoke --id acceptance-01
(
    cd "$tmp/remote"
    printf 'return {weights={1,2,3,4}}\n' > model.lua
    printf '{}\n' > metrics.json
    printf 'x,y,label\n' > predictions.csv
    shasum -a 256 model.lua metrics.json predictions.csv > SHA256SUMS
)
cli fetch smoke --job acceptance-01 --out results
cmp "$tmp/remote/model.lua" results/model.lua
reject fetch smoke --job acceptance-01 --out results
echo bad >> "$tmp/remote/model.lua"
reject fetch smoke --job acceptance-01 --out corrupted
test ! -e corrupted
grep -q 'Checksum mismatch' "$tmp/refused"
if command -v jq >/dev/null; then
    export DIGITALOCEAN_TOKEN=mock-only
    cli digitalocean list > "$tmp/list"
    grep -q builder "$tmp/list"
    grep -q worker "$tmp/list"
    cli digitalocean status 5 | grep -q active
fi
echo 'Saved plans, enrollment, smoke dispatch, artifact retrieval and DigitalOcean inventory passed'
