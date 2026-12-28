# Verification record

The reference controller was an Apple Silicon Mac with OpenSSH. Tests used isolated local Ubuntu 24.04 cloud-image guests. The local VM access keys and host keys were test-specific. No DigitalOcean token, paid host or private WinLua checkout was needed.

| Check | Result |
| --- | --- |
| Anonymous Xrepo registration and installation on Apple Silicon | Lua 5.5.1 executed |
| Checkout-local launcher on Apple Silicon | Bootstrapped XMake 3.1.3 and ran Lua over SSH |
| Ubuntu ARM64 virtualized on Apple Silicon | Source bootstrap, status, repeat install and remote execution passed |
| Altered Xrepo launcher on the ARM64 guest | Status failed on digest mismatch and passed after restoring the original file |
| Remote exit 37 | Propagated to the controller |
| CPU example from public Build revision d65a5e3 | ARM64 guest compiled, ran one C test and emitted an artifact receipt |
| OpenTofu 1.13.14 with DigitalOcean 2.115.0 | Both configurations validated and all six mocked plan checks passed |
| Rendered cloud-init with a placeholder public key | Ubuntu cloud-init schema accepted it. The DigitalOcean image and data source have not been tested. |

The live cloud plan, cloud resource creation, provider capacity and costs have not been tested. Run `sh tests/controller.sh` locally, `sh tests/accept.sh lab` on a test account and `lua infra.lua validate` with OpenTofu to repeat the core checks.
