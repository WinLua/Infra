# Torch-N CPU worker preview

Run from this directory using an installed infra command, or substitute the absolute path to the Infra checkout's launcher. The example assumes an OpenSSH alias called torch-n-cpu. Configure its user, address and identity in your local SSH config and verify its host key independently. Set the inventory platform to linux-arm64 for an ARM64 guest.

```sh
infra inventory
infra plan @cpu
infra render foundation
```

These checks use example values. To target a real, existing Ubuntu 24.04 server, confirm the alias first. Ordinary bootstrap needs the [prerequisites](https://github.com/WinLua/Infra#mac-to-ubuntu). Use bootstrap-apt only if you intend to install them with sudo.

```sh
infra bootstrap builder
infra status @build
infra run builder check.lua
```

The preflight checks CPU development tools. It neither builds Torch-N nor requires private repository access. The optional cloud configuration is independent of SSH inventory. Replace the placeholder operator IP, SSH key name, region, image, size and CIDR before using it. See [configuration](https://github.com/WinLua/Infra/blob/v0.1.0/docs/config.md).
