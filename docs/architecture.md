# Architecture and support

## Responsibilities

| Owner | Responsibility |
| --- | --- |
| Infra | Standalone Lua controller, SSH, host lifecycle, network and cloud-init. OpenTofu owns cloud resources and state. |
| [Build](https://github.com/WinLua/Build) | Reusable XMake targets, CPU test runner and artifact receipts. Future CI, toolchain images, caches and agent registration belong here. |
| [Packages](https://github.com/WinLua/Packages) | Xrepo package recipes and source pins. The initial package is winlua.core. |
| Each project | Its own XMake configuration, target requirements, tests, data, deployment profiles and training commands. |

The controller uses the system OpenSSH client, so SSH keys and host definitions remain local. OpenTofu is optional when an Ubuntu host already exists. The XMake task delegates to the same standalone Lua program. XMake builds tools and Xrepo resolves packages. Neither owns cloud state.

## Platform contract

| Identifier | Controller | Managed host |
| --- | --- | --- |
| macos-arm64 | Tested on Apple Silicon | Outside initial scope |
| linux-x64 | Offline checks passed, SSH deployment pending | Ubuntu 24.04, source bootstrap passed under x64 emulation |
| linux-arm64 | Offline checks passed, SSH deployment pending | Ubuntu 24.04, XMake source build tested under ARM virtualization |
| windows-x64 | Planned, native OpenSSH | Outside initial scope |
| windows-arm64 | Planned, native OpenSSH | Outside initial scope |

Controllers should eventually target either Linux architecture. The target detects its own CPU at runtime. Treat x64, amd64 and x86_64 as x64, and arm64 and aarch64 as ARM64. Intel macOS and 32-bit CPUs are excluded. Linux target support does not imply a particular provider offers both architectures.

## Bootstrap path

1. The controller streams [ubuntu.sh](../bootstrap/ubuntu.sh) with strict SSH host verification. The target rejects unsupported systems and root execution. A per-user lock serializes installation.
2. The Ubuntu user downloads XMake 3.1.3 over HTTPS and checks SHA-256. Both architectures build the same pinned source archive. The upstream Linux x86_64 bundle requested GLIBC_2.43 in our Ubuntu 24.04 test and could not start.
3. The bootstrap downloads one Xrepo recipe from a pinned public Git commit and verifies its digest. XMake runs its bundled Xrepo client in a temporary package environment. The recipe verifies the official Lua 5.5.1 source hash and compiles it locally.
4. The runtime and launchers live beneath the user's .local/share/winlua directory. A successful smoke test precedes an atomic current symlink switch. Older releases are retained. No login files or system PATH are edited.
5. A local manifest catches accidental changes to the three launchers. It cannot protect against a compromised account. If validation fails, inspect the version directory and move it aside before retrying. Keep prior releases until the replacement is verified.

The initial bootstrap needs Internet access to GitHub, the Lua source host, Xrepo metadata and, for bootstrap-apt, Ubuntu mirrors. The recipe and source hashes pin key inputs. Toolchain packages and auxiliary registry metadata can change. This is not a bit-reproducible machine image.

## Subsequent work

Prove Linux and Windows controllers independently. Select state storage and access policies before a live deployment. Keep NFS, backups and resource expiry in Infra. Keep CI, container images, registries, reporting and CPU/GPU runners in Build. Project-specific CUDA versions, model checkpoints and performance thresholds stay with their owners. Use independent disposable worker state and expiration controls before starting paid workers.
