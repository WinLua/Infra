# DigitalOcean deployment boundary

An existing Ubuntu host only needs the SSH workflow in the [quick start](../README.md). The two optional OpenTofu roots model a persistent DigitalOcean environment. No account, region, price, image, quota, state service or deployment is assumed.

## Offline review

Use OpenTofu 1.13.14 (tested) with the pinned DigitalOcean 2.115.0 provider. From the Infra root run `lua infra.lua validate` with OpenTofu on PATH. On Apple Silicon, `./infra validate` and `./infra cloud-plan` can fetch and verify a checkout-local OpenTofu 1.13.14 if it is missing. Initializing a fresh checkout downloads the provider using the committed lockfiles. Test plans mock the cloud provider. No live credentials, resource creation or project checkouts are required. Run validation in a fresh checkout separate from production state.

| Stack | Owns | Required inputs |
| --- | --- | --- |
| foundation | VPC, managed-host tag, firewall for SSH from one IPv4 address | name, region, vpc_cidr, operator_ipv4 |
| server | One persistent Ubuntu Droplet, initial deploy account and prerequisites | network, name, size, image, ssh_key_name |

The VPC, firewall and persistent host have destroy guards. Named disposable server states support a separate, explicit destroy plan. The server checks the VPC region and firewall tag before provisioning. Do not share the tag with unrelated resources. The firewall allows outbound TCP and UDP. Review other firewalls, access paths and backup policies separately.

## Before a live plan

1. Confirm region availability, image and size slugs, quota and cost. Use an Ubuntu 24.04 image whose architecture matches the selected machine. Use a separate test project first.
2. Configure independent encrypted, access-controlled, backed-up and lockable state for each stack. The repository supplies no remote backend. Without configuration OpenTofu defaults to local state. Do not put production state, credentials or saved plans in Git. Initialize each root with the reviewed backend before planning.
3. Provide DIGITALOCEAN_TOKEN from your secret manager to the operator process. Use [infrastructure.lua](config.md) from your project directory with the installed `infra` command. Without that file, use TF_VAR_ environment variables or ignored .auto.tfvars files for inputs. Supply an existing DigitalOcean public key name. Never put private keys or reusable credentials in user data.
4. Run `lua infra.lua cloud-plan foundation`. This is an actual provider plan, distinct from `lua infra.lua plan HOST`, which is an offline description of SSH actions. Review the plan independently. Resource creation is a separate operator decision.
5. Once the foundation exists, export the single network object with `tofu -chdir=stacks/foundation output -json network`. When using infrastructure.lua, transcribe its four fields into a returned table in network.lua and run `infra cloud-plan server`. Otherwise pass that JSON as TF_VAR_network for the server stack, set its remaining inputs and run `lua infra.lua cloud-plan server`. Confirm the region, tag, firewall, user data and costs. A change to user data can require replacement.
6. After a separately approved deployment, verify the server's SSH host key through a trusted channel. Configure an alias for user deploy. Wait for cloud-init to finish and check its logs. Use ordinary `bootstrap` without sudo. This account is intended for unprivileged jobs. Configure an independent administrative recovery path before production use.

## Named server state and saved plans

Run the [smoke workflow](../README.md#provision-and-run-a-smoke-job) from a project prepared with the current Infra templates. `--state smoke` owns a private local stack at `.winlua-infra/states/smoke`, separate from the prepared server and foundation roots. Each named state gets its own copy of the server configuration at first use. Keep its directory with the project for repeat plans, enrollment and teardown. Keep the directory and saved plans private. OpenTofu includes sensitive inputs and may include enrollment data in plans and state. For production or remote state, use the existing explicit OpenTofu workflow with a separately configured backend.

`cloud-apply` accepts only a saved, unmodified plan produced by Infra for the selected state. OpenTofu also checks the plan against its current state. For a disposable server, review the destroy plan before applying it:

```sh
infra cloud-plan server --state smoke --out smoke-destroy.tfplan --destroy
infra cloud-apply server --state smoke --plan smoke-destroy.tfplan
```

A destroy plan temporarily overrides the server guard in that named stack only. Infra restores the guard before applying the saved plan and keeps the local state history and enrollment records. Use a fresh state and alias for a replacement worker.

Enrollment reads the address from the applied state and uses cloud-init to tie the scanned Ed25519 key to a one-time provisioning proof. It pins the verified key before adding the alias to `infra inventory` and retires the remote proof. Supply `--identity FILE` if the authorized key is outside OpenSSH's defaults or your agent, and `--platform linux-arm64` for ARM hosts. If a job fails, inspect its Infra output and use a fresh job ID for another attempt. Fetch requires a completed job and a destination directory that does not exist yet.

For provider inventory, `infra digitalocean list` lists account Droplets across pages and `infra digitalocean status DROPLET_ID` reports live details for one Droplet. Both use read-only API requests. `infra status HOST` checks the bootstrapped WinLua runtime over SSH.

## RTX 4000 Ada stock watcher

`infra digitalocean watch` reports live stock for an on-demand RTX 4000 Ada at up to US$0.76/hour and shows any existing test worker. Add `--create --state DIRECTORY` to authorize a provisioning check. Run one invocation per scheduled check. On macOS use a LaunchAgent with a 300-second interval.

```sh
infra digitalocean watch --config ada.lua
infra digitalocean watch --config ada.lua --create --state /absolute/private/path
```

Supply `DIGITALOCEAN_TOKEN` from the local secret store. Set `WINLUA_INFRA_LUA_PATH` and `WINLUA_INFRA_LUA_CPATH` to semicolon-separated module paths for the Lua 5.5-compatible Cqueues-N build, its `http1_socket` adapter, pinned lua-http, LPeg, lpeg_patterns, fifo and dkjson. The watcher also accepts the dkjson module bundled with LuaRocks. Keep the TLS CA bundle current and use a Cqueues-N build with TLS support. The client limits request time and response size, verifies the peer name, and runs independent HTTPS requests in batches of up to eight.

The local config is a single Lua table literal. Set `project_id`, `project_name`, `firewall_id`, `tag`, `key_name`, `identity`, `ca_file`, `vpc_id`, and `vpc_region`. The SSH identity path points to the private key and must have a matching `.pub` file. The configured firewall must allow TCP port 22 only from the controller's current public IPv4 address. The configured VPC applies when an offer is in its region. The watcher pins the Droplet's SSH host key using a one-time cloud-init proof.

Only one watcher may own the state directory. Keep its receipts, enrollment proof and host keys private. A missing Droplet is eligible for retry once DigitalOcean records a failed create, completed removal and no existing Ada worker. Other uncertain outcomes retain the receipt. If a process is terminated while holding `.watch-lock`, verify it has exited before removing that lock. Preserve the receipt. An enrolled worker continues billing until its authorized teardown.

### Shared tooling candidates

- A WinLua4 dependency bundle could install Cqueues-N, the lua-http adapter, JSON support and CA configuration together. Today the watcher takes those components from the controller's module paths.
- Infra's DigitalOcean `status` reads an exact ID. An exact-ID delete command and a readiness wait would complete the standalone API lifecycle. The existing OpenTofu destroy workflow applies to resources in its own state.
- The watcher guards its fleet with one fixed Droplet-name prefix. A configurable scope would support an isolated lifecycle rehearsal alongside an enrolled worker. A shared process lock and receipt helper would let other WinLua4 tools use the same crash and concurrency safeguards.

These stacks do not yet set up backups, NFS, monitoring, container services, GPU workers or CI. Configure and test restoration before storing important data. Keep disposable workers in a different state with independent expiration and failed-job cleanup.

[Provider resources](https://docs.digitalocean.com/reference/terraform/reference/resources/droplet/) · [Firewall](https://docs.digitalocean.com/reference/terraform/reference/resources/firewall/) · [OpenTofu state](https://opentofu.org/docs/language/state/)

## Rehearsal checklist

- Validate the generated [cloud-init template](../stacks/server/cloud-init.yaml.tftpl) with a test public key and Ubuntu's `cloud-init schema`. Check the deployment user, SSH key, disabled password access and package installation.
- Check that the planned firewall has exactly one inbound rule for the operator's IPv4 /32. Confirm the tag is unique, the VPC is in the intended region and the subnet is available.
- Review an independent recovery method and backup location before replacing any persistent host. Deletion protection in these definitions is an OpenTofu lifecycle guard. It does not cover deletion through another tool.
- Use the SSH acceptance test after cloud-init completes. Perform a second no-change plan before promoting the environment.
