# WinLua Infra

Deploy from a Lua controller to Ubuntu over OpenSSH. Start with an existing host or use the separate OpenTofu definitions for DigitalOcean. Neither the controller nor the runtime requires access to private WinLua repositories.

[Architecture and coverage](docs/architecture.md) · [Test results](docs/verification.md) · [Cloud configuration](docs/cloud.md) · [Build](https://github.com/WinLua/Build) · [Packages](https://github.com/WinLua/Packages)

## Try v0.1.0

With XMake and a native compiler installed, run these commands in a project containing [inventory.lua and infrastructure.lua](examples/torch-n).

```sh
xrepo add-repo winlua https://github.com/WinLua/Packages.git
xrepo install -y winlua.infra
xrepo env -b "winlua.infra 0.1.0" infra inventory
xrepo env -b "winlua.infra 0.1.0" infra plan @cpu
```

The controller reads the current directory. See the [configuration guide](docs/config.md) for host groups and optional DigitalOcean stacks. Existing hosts need only SSH access and the target prerequisites below. No DigitalOcean CLI is required.

## Mac to Ubuntu

On Apple Silicon with Xcode command line tools and OpenSSH, use the checkout-local launcher. It verifies the XMake bundle and WinLua recipe, builds Lua 5.5.1 through Xrepo in the ignored .controller directory and reuses it on subsequent runs. There is no system installation. Replace `lab` with a trusted SSH alias as described below.

```sh
git clone https://github.com/WinLua/Infra.git
cd Infra
./infra doctor
./infra plan lab
./infra bootstrap lab
./infra run lab tests/remote.lua
```

Every `lua infra.lua` command below also accepts the `./infra` launcher on Apple Silicon. If you already have Lua 5.5.1 on PATH, use it directly. Alternatively, with XMake installed, get a Lua shell from the [public Xrepo registry](https://github.com/WinLua/Packages).

```sh
xrepo add-repo winlua https://github.com/WinLua/Packages.git
xrepo install -y winlua.core
xrepo env -b "winlua.core 5.5.1" shell
```

For the relative paths in this example, run from the checkout root. Configure an OpenSSH alias (here `lab`) for a non-root Ubuntu 24.04 account. Verify its host key independently and put it in known_hosts before use. For a separate config, set `WINLUA_SSH_CONFIG` to its path. Authentication must work without a password prompt. Use simple ASCII aliases and paths. No cloud token is needed for an existing host.

```sh
lua infra.lua doctor
lua infra.lua plan lab
lua infra.lua bootstrap lab
lua infra.lua status lab
lua infra.lua run lab tests/remote.lua
```

The plan is offline. The first checkout-local launcher invocation needs network access even for doctor or plan. The bootstrap installs per-user XMake, an Xrepo launcher and Lua 5.5.1. The target needs ca-certificates, curl, git, build-essential, libreadline-dev and unzip plus standard Ubuntu utilities. On a clean test machine where you authorize package installation, substitute `lua infra.lua bootstrap-apt lab` for the bootstrap line. That command uses noninteractive sudo for apt. The ordinary bootstrap never invokes sudo.

Use `xmake infra status lab` or `xmake infra run lab tests/remote.lua` to invoke the same controller from XMake with Lua 5.5 on PATH. For an interactive session on Ubuntu, use the following.

```sh
export PATH="$HOME/.local/share/winlua/current:$PATH"
lua -v
xmake --version
xrepo --version
```

## Operations and tests

- `status` verifies the selected release, executable checksums and Lua smoke test. A repeated bootstrap checks and reuses the selected release.
- `run` checks status, then streams one trusted Lua file into the remote interpreter. The script runs as the SSH account with its home directory as the initial working directory. Local modules and secrets are not copied. The command propagates the remote exit status. SSH transport errors usually return 255.
- `sh tests/controller.sh` uses mock SSH locally. `sh tests/accept.sh lab` exercises the remote bootstrap, reuse and error propagation. The latter installs a runtime in the target account.
- `./infra validate` on Apple Silicon (or `lua infra.lua validate` with OpenTofu on PATH) runs OpenTofu validation and mock tests. See [cloud configuration](docs/cloud.md) for prerequisites and the separate live plan command. No CLI action applies or destroys infrastructure.

## CPU build demonstration

Clone the public Build repository beside this one, then run `lua infra.lua run lab ../Build/tests/ubuntu.lua`. Its test job checks out a pinned public revision on the target, runs a C build and test and prints a JSON receipt. The checkout and binary are temporary. Build orchestration stays in the Build repository.
