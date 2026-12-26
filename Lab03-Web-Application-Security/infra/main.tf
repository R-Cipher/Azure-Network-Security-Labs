resource "azurerm_resource_group" "main" {
  name     = "rg-lab-webapp-${var.your_name}"
  location = var.location
}

resource "azurerm_log_analytics_workspace" "main" {
  name                = "law-lab-webapp-${var.your_name}"
  location            = var.location
  resource_group_name = azurerm_resource_group.main.name
  sku                 = "PerGB2018"
  retention_in_days   = 30
}

resource "azurerm_virtual_network" "main" {
  name                = "vnet-webapp-${var.your_name}"
  location            = var.location
  resource_group_name = azurerm_resource_group.main.name
  address_space       = ["10.20.0.0/16"]
}
resource "azurerm_subnet" "appgw" {
  name                 = "AppGatewaySubnet"
  resource_group_name  = azurerm_resource_group.main.name
  virtual_network_name = azurerm_virtual_network.main.name
  address_prefixes     = ["10.20.1.0/24"]
}
resource "azurerm_subnet" "backend" {
  name                 = "backend-subnet"
  resource_group_name  = azurerm_resource_group.main.name
  virtual_network_name = azurerm_virtual_network.main.name
  address_prefixes     = ["10.20.2.0/24"]
}

# DVWA VM — deliberately vulnerable target
resource "azurerm_network_interface" "dvwa" {
  name                = "nic-dvwa-${var.your_name}"
  location            = var.location
  resource_group_name = azurerm_resource_group.main.name
  ip_configuration {
    name                          = "internal"
    subnet_id                     = azurerm_subnet.backend.id
    private_ip_address_allocation = "Static"
    private_ip_address            = "10.20.2.10"
  }
}
resource "azurerm_linux_virtual_machine" "dvwa" {
  name                            = "vm-dvwa-${var.your_name}"
  location                        = var.location
  resource_group_name             = azurerm_resource_group.main.name
  size                            = "Standard_D2s_v4"
  admin_username                  = var.admin_username
  admin_password                  = var.admin_password
  disable_password_authentication = false
  network_interface_ids           = [azurerm_network_interface.dvwa.id]
  os_disk {
    caching              = "ReadWrite"
    storage_account_type = "Standard_LRS"
  }
  source_image_id = var.source_image_reference
}

# Application Gateway with WAF_v2 in Detection mode
resource "azurerm_public_ip" "appgw" {
  name                = "pip-appgw-${var.your_name}"
  location            = var.location
  resource_group_name = azurerm_resource_group.main.name
  allocation_method   = "Static"
  sku                 = "Standard"
}

resource "azurerm_application_gateway" "main" {
  name                = "appgw-waf-${var.your_name}"
  location            = var.location
  resource_group_name = azurerm_resource_group.main.name
  firewall_policy_id  = azurerm_web_application_firewall_policy.main.id

  sku {
    name     = "WAF_v2"
    tier     = "WAF_v2"
    capacity = 1
  }

  gateway_ip_configuration {
    name      = "gw-ip-config"
    subnet_id = azurerm_subnet.appgw.id
  }

  frontend_port {
    name = "http-port"
    port = 80
  }

  frontend_ip_configuration {
    name                 = "frontend-ip"
    public_ip_address_id = azurerm_public_ip.appgw.id
  }

  backend_address_pool {
    name         = "dvwa-pool"
    ip_addresses = ["10.20.2.10"]
  }

  backend_http_settings {
    name                  = "http-settings"
    cookie_based_affinity = "Disabled"
    port                  = 80
    protocol              = "Http"
    request_timeout       = 30
  }

  http_listener {
    name                           = "http-listener"
    frontend_ip_configuration_name = "frontend-ip"
    frontend_port_name             = "http-port"
    protocol                       = "Http"
  }

  request_routing_rule {
    name                       = "routing-rule"
    rule_type                  = "Basic"
    priority                   = 100
    http_listener_name         = "http-listener"
    backend_address_pool_name  = "dvwa-pool"
    backend_http_settings_name = "http-settings"
  }
}

# WAFv2 Resource to associate with Application Gateway
resource "azurerm_web_application_firewall_policy" "main" {
  name                = "waf-policy-${var.your_name}"
  resource_group_name = azurerm_resource_group.main.name
  location            = var.location
  policy_settings {
    enabled = true
    mode    = "Detection" # Detects attacks but allows them through. Set to "Prevention" to block attacks.
  }
  custom_rules {
    name      = "blockDvwaExposure"
    priority  = 1
    rule_type = "MatchRule"
    action    = "Block"

    match_conditions {
      match_variables { variable_name = "QueryString" }
      operator           = "Contains"
      negation_condition = false
      match_values       = ["DVWA", "dvwa"]
    }
  }
  managed_rules {
    managed_rule_set {
      type    = "OWASP"
      version = "3.2"
    }
  }
}

# Send WAF logs to Log Analytics
resource "azurerm_monitor_diagnostic_setting" "appgw" {
  name                       = "diag-appgw"
  target_resource_id         = azurerm_application_gateway.main.id
  log_analytics_workspace_id = azurerm_log_analytics_workspace.main.id
  enabled_log { category = "ApplicationGatewayFirewallLog" }
  enabled_log { category = "ApplicationGatewayAccessLog" }
  enabled_metric { category = "AllMetrics" }
}

output "appgw_public_ip" { value = azurerm_public_ip.appgw.ip_address }
