mock_provider "digitalocean" {
  mock_data "digitalocean_firewall" {
    defaults = { tags = ["lab-managed"] }
  }
  mock_data "digitalocean_vpc" {
    defaults = { region = "tor1" }
  }
  mock_data "digitalocean_ssh_key" {
    defaults = {
      id         = 123456
      public_key = "ssh-ed25519 example"
    }
  }
}
variables {
  network = {
    region      = "tor1"
    tag         = "lab-managed"
    vpc_uuid    = "12345678-1234-1234-1234-123456789abc"
    firewall_id = "12345678-1234-1234-1234-123456789def"
  }
  name         = "lab-01"
  size         = "s-1vcpu-1gb"
  image        = "ubuntu-24-04-x64"
  ssh_key_name = "test"
}
run "network_binding" {
  command = plan
  assert {
    condition     = digitalocean_droplet.server.vpc_uuid == var.network.vpc_uuid && contains(digitalocean_droplet.server.tags, var.network.tag) && digitalocean_droplet.server.region == var.network.region
    error_message = "Server must join the foundation VPC and firewall tag."
  }
}
run "reject_missing_firewall" {
  command = plan
  variables {
    network = {
      region      = "tor1"
      tag         = "lab-managed"
      vpc_uuid    = "12345678-1234-1234-1234-123456789abc"
      firewall_id = ""
    }
  }
  expect_failures = [var.network]
}

run "reject_unprotected_tag" {
  command = plan
  override_data {
    target = data.digitalocean_firewall.access
    values = { tags = ["unrelated"] }
  }
  expect_failures = [digitalocean_droplet.server]
}
run "reject_wrong_region" {
  command = plan
  override_data {
    target = data.digitalocean_vpc.network
    values = { region = "nyc3" }
  }
  expect_failures = [digitalocean_droplet.server]
}
