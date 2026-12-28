# Verification record

The reference controller was an Apple Silicon Mac with OpenSSH. Tests used isolated local Ubuntu 24.04 cloud-image guests. The local VM access keys and host keys were test-specific. No DigitalOcean token, paid host or private WinLua checkout was needed.

| Check | Result |
| --- | --- |
| Anonymous Xrepo registration and installation on Apple Silicon | Lua 5.5.1 executed |
| Checkout-local launcher on Apple Silicon | Bootstrapped XMake 3.1.3 and ran Lua over SSH |
| Ubuntu x64 under QEMU emulation | Source bootstrap, status, repeat install and remote execution passed |
| Ubuntu ARM64 virtualized on Apple Silicon | Source bootstrap, status, repeat install and remote execution passed |
| Altered Xrepo launcher on the ARM64 guest | Status failed on digest mismatch and passed after restoring the original file |
| Remote exit 37 | Propagated to the controller |
| CPU example from public Build revision d65a5e3 | Both guests compiled, ran one C test each and emitted artifact receipts |
| OpenTofu 1.13.14 with DigitalOcean 2.115.0 | Both configurations validated and all six mocked plan checks passed |
| Rendered cloud-init with a placeholder public key | Ubuntu cloud-init schema accepted it. The DigitalOcean image and data source have not been tested. |

The live cloud plan, cloud resource creation, provider capacity and costs have not been tested. Run `sh tests/controller.sh` locally, `sh tests/accept.sh lab` on a test account and `lua infra.lua validate` with OpenTofu to repeat the core checks.

## Reproduction notes

The three repositories were cloned from public HTTPS URLs with Git interaction disabled and without local Git credentials. A new Mac controller cache ran the remote Build example and validated both OpenTofu roots against the locked provider. In both Ubuntu guests, the public Infra checkout also passed the controller mock tests and the XMake offline plan. This does not exercise outbound SSH from Linux.

The first x64 attempt failed before installing Lua because XMake's prebuilt Linux bundle required GLIBC_2.43. Ubuntu 24.04 provided 2.39. Both Linux targets now use the same verified source release, with no replacement of the system C library.

## v0.1.0 controller

On Apple Silicon, run the following in the checkout with Lua 5.5.1 on PATH.

```sh
lua tests/config.lua
lua tests/inventory.lua
sh tests/controller.sh
sh tests/project.sh
./infra validate
```

The Torch-N example was exercised with a test SSH alias and linux-arm64 in a disposable Ubuntu 24.04 guest. Bootstrap with apt, verified reuse, group status and the CPU preflight passed. Declaring the same guest as linux-x64 failed as expected. The cloud tests used a mock provider. The preflight checks the host tools only.
