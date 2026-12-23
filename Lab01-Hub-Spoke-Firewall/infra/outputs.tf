output "spoke1_private_ip" {
  value = azurerm_network_interface.spoke1.private_ip_address
}

output "spoke2_private_ip" {
  value = azurerm_network_interface.spoke2.private_ip_address
}

output "firewall_private_ip" {
  value = azurerm_firewall.main.ip_configuration[0].private_ip_address
}

output "bastion_host_name" {
  value = azurerm_bastion_host.bastion.name
}

output "bastion_public_ip" {
  value = azurerm_bastion_host.bastion.ip_configuration[0].public_ip_address_id
}