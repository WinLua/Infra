# Declarative configuration

## SSH inventory

Save this as `inventory.lua` in a trusted project. Replace the sample alias with a verified OpenSSH destination.

```lua
return {
    hosts = {
        builder = {ssh = "torch-n-cpu", platform = "linux-x64", groups = {"build", "cpu"}}
    }
}
```

Use `linux-x64` or `linux-arm64`. Alternatively replace the ssh field with `address = "192.0.2.12", user = "deploy", port = 22`. Keep private keys in SSH configuration. Inventory and cloud settings are independent.

Run `infra inventory` and `infra plan @cpu` offline. With inventory present, unknown names fail. Remote commands require an explicit host or group. They process hosts in name order and stop on the first failure. Completed hosts stay changed. See the [Torch-N example](../examples/torch-n) for the CPU preflight.

## Optional DigitalOcean configuration

Use `infra prepare` once to copy the bundled stacks into a new project before validation or cloud planning. It refuses to overwrite an existing stacks directory. Rendering alone needs no stacks or provider access.

Create an `infrastructure.lua` file containing a returned data table. The loader accepts literal data only. It cannot execute functions or commands.

```lua
return {
    name = "torch-n-lab",
    provider = "digitalocean",
    region = "tor1",
    vpc_cidr = "10.124.0.0/20",
    operator_ipv4 = "192.0.2.12",
    server = {
        name = "torch-n-builder",
        image = "ubuntu-24-04-x64",
        size = "s-1vcpu-1gb",
        ssh_key_name = "operator",
        packages = {"cmake", "ninja-build"}
    }
}
```

Replace the example IP, region, image, size and SSH key name with values for your account. Check regional image and size availability before a live plan. `provider` defaults to `digitalocean`. `server.packages` is an optional list of additional Ubuntu packages installed by cloud-init. Changes to user data may replace a server and the stack has a destruction guard.

From your project directory, render input JSON for the existing stacks.

```sh
infra render foundation
infra render server
```

The server render reads the applied foundation's network output from `network.lua` in the working directory. Supply a data-only table with `region`, `vpc_uuid`, `tag` and `firewall_id`. Use the actual foundation output values. Keep generated files and state outside source control.

Optionally set `project_name = "WinLua4"` at the top level. The foundation creates that DigitalOcean project and the server stack assigns its Droplet to it. Without this setting, DigitalOcean uses the default project.

Rendering and validation do not create resources. Review the live OpenTofu plan against an initialized backend before applying. See [cloud configuration](cloud.md) for state and credential setup.

Run `lua tests/config.lua` from the Infra checkout to exercise validation without cloud access.
