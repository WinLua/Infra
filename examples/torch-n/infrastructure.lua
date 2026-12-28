-- Illustrative values only. Replace the documentation IP and key name.
return {
    name = "torch-n-lab",
    provider = "digitalocean",
    region = "tor1",
    vpc_cidr = "10.124.0.0/20",
    operator_ipv4 = "192.0.2.12",
    server = {
        name = "torch-n-builder",
        image = "ubuntu-24-04-x64",
        size = "s-8vcpu-16gb",
        ssh_key_name = "operator",
        packages = {"cmake", "ninja-build"}
    }
}
