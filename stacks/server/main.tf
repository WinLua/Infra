variable "network" {
  type = object({
    region      = string
    vpc_uuid    = string
    tag         = string
    firewall_id = string
  })
  validation {
    condition     = alltrue([for v in values(var.network) : length(trimspace(v)) > 0])
    error_message = "Use the network output from the applied foundation."
  }
}
variable "name" { type = string }
variable "image" { type = string }
variable "size" { type = string }
variable "ssh_key_name" { type = string }
data "digitalocean_ssh_key" "operator" {
  name = var.ssh_key_name
}
data "digitalocean_firewall" "access" {
  firewall_id = var.network.firewall_id
}
data "digitalocean_vpc" "network" {
  id = var.network.vpc_uuid
}
resource "digitalocean_droplet" "server" {
  name     = var.name
  image    = var.image
  size     = var.size
  region   = var.network.region
  vpc_uuid = var.network.vpc_uuid
  tags     = [var.network.tag]
  ssh_keys = [data.digitalocean_ssh_key.operator.id]
  user_data = templatefile("${path.module}/cloud-init.yaml.tftpl", {
    public_key = data.digitalocean_ssh_key.operator.public_key
  })
  lifecycle {
    prevent_destroy = true
    precondition {
      condition     = contains(data.digitalocean_firewall.access.tags, var.network.tag)
      error_message = "The referenced firewall must apply to the deployment tag."
    }
    precondition {
      condition     = data.digitalocean_vpc.network.region == var.network.region
      error_message = "The selected VPC and host must use the same region."
    }
  }
}
output "address" { value = digitalocean_droplet.server.ipv4_address }
output "private_address" { value = digitalocean_droplet.server.ipv4_address_private }
