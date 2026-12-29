variable "name" {
  type = string
  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{2,35}$", var.name))
    error_message = "Use a lowercase deployment name, 3 to 36 characters."
  }
}
variable "region" { type = string }
variable "vpc_cidr" { type = string }
variable "operator_ipv4" {
  type = string
  validation {
    condition     = can(cidrnetmask("${var.operator_ipv4}/32"))
    error_message = "Supply a single operator IPv4 address."
  }
}
variable "project_name" {
  type    = string
  default = ""
}
resource "digitalocean_project" "deployment" {
  count       = var.project_name == "" ? 0 : 1
  name        = var.project_name
  description = "WinLua Infra deployment"
  purpose     = "Other"
  environment = "Development"
}
resource "digitalocean_vpc" "private" {
  name     = var.name
  region   = var.region
  ip_range = var.vpc_cidr
  lifecycle { prevent_destroy = true }
}
resource "digitalocean_tag" "managed" {
  name = "${var.name}-managed"
}
resource "digitalocean_firewall" "ssh" {
  name = "${var.name}-ssh"
  tags = [digitalocean_tag.managed.id]
  inbound_rule {
    protocol         = "tcp"
    port_range       = "22"
    source_addresses = ["${var.operator_ipv4}/32"]
  }
  dynamic "outbound_rule" {
    for_each = toset(["tcp", "udp"])
    content {
      protocol              = outbound_rule.value
      port_range            = "1-65535"
      destination_addresses = ["0.0.0.0/0", "::/0"]
    }
  }
  lifecycle { prevent_destroy = true }
}
output "network" {
  value = {
    region      = digitalocean_vpc.private.region
    vpc_uuid    = digitalocean_vpc.private.id
    tag         = digitalocean_tag.managed.id
    firewall_id = digitalocean_firewall.ssh.id
  }
}
