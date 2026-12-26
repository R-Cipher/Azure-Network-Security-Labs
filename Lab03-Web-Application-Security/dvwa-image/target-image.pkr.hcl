packer {
  required_plugins {
    azure = {
      source  = "github.com/hashicorp/azure"
      version = "~> 2.0"
    }
  }
}

variable "subscription_id" {
  type = string
}

variable "location" {
  type    = string
  default = "eastus"
}

variable "image_resource_group" {
  type    = string
}

variable "image_name" {
  type = string
}

source "azure-arm" "target" {
  use_azure_cli_auth = true
  subscription_id    = var.subscription_id

  managed_image_resource_group_name = var.image_resource_group
  managed_image_name                = var.image_name
  location                          = var.location
  vm_size                           = "Standard_D2s_v6"

  os_type         = "Linux"
  image_publisher = "Canonical"
  image_offer     = "0001-com-ubuntu-server-jammy"
  image_sku       = "22_04-lts-gen2"
  image_version   = "latest"

  communicator = "ssh"
  ssh_username = "packer"
}

build {
  sources = ["source.azure-arm.target"]

  provisioner "shell" {
    script          = "scripts/install-target-dvwa.sh"
    execute_command = "sudo -n -E bash '{{ .Path }}'"
  }
}