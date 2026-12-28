First preview of the WinLua infrastructure controller for Ubuntu 24.04.

- Define SSH hosts and groups in inventory.lua and preview the target list offline.
- Bootstrap a per-user XMake, Xrepo and Lua 5.5.1 runtime over verified SSH.
- Describe one DigitalOcean server and its network in Lua. Render inputs and validate isolated OpenTofu stacks. Live plans require separate credentials and state configuration.

Start with the [Torch-N CPU example](https://github.com/WinLua/Infra/tree/v0.1.0/examples/torch-n). Replace the sample values before connecting. On Apple Silicon, use the included ./infra launcher. Verify the downloaded archive with `shasum -a 256 -c SHA256SUMS`.

Tested from Apple Silicon to Ubuntu ARM64. DigitalOcean tests used mocked plans. The controller has no apply or destroy command.
