terraform {
  required_version = ">= 1.10, < 2"
  required_providers {
    digitalocean = {
      source  = "digitalocean/digitalocean"
      version = "= 2.115.0"
    }
  }
}
provider "digitalocean" {}
