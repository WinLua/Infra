mock_provider "digitalocean" {}
variables {
  name          = "lab"
  region        = "tor1"
  vpc_cidr      = "10.124.0.0/20"
  operator_ipv4 = "192.0.2.12"
}
run "restricted_ssh" {
  command = plan
  assert {
    condition = length(digitalocean_firewall.ssh.inbound_rule) == 1 && alltrue([
      for rule in digitalocean_firewall.ssh.inbound_rule :
      rule.protocol == "tcp" && rule.port_range == "22" && length(rule.source_addresses) == 1 && contains(rule.source_addresses, "192.0.2.12/32")
    ])
    error_message = "SSH must be limited to the operator."
  }
}
run "reject_subnet" {
  command = plan
  variables { operator_ipv4 = "0.0.0.0/0" }
  expect_failures = [var.operator_ipv4]
}
