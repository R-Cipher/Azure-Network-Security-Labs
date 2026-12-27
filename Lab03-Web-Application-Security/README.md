# 🛡️ Lab 03: Web Application Security with Azure WAF

![Azure](https://img.shields.io/badge/Azure-0078D4?style=flat&logo=microsoftazure&logoColor=white)
![Terraform](https://img.shields.io/badge/Terraform-7B42BC?style=flat&logo=terraform&logoColor=white)
![Packer](https://img.shields.io/badge/Packer-02A8EF?style=flat&logo=packer&logoColor=white)
![Docker](https://img.shields.io/badge/Docker-2496ED?style=flat&logo=docker&logoColor=white)
![Ubuntu](https://img.shields.io/badge/Ubuntu_22.04-E95420?style=flat&logo=ubuntu&logoColor=white)
![KQL](https://img.shields.io/badge/Validated_with-KQL-lightgrey?style=flat)

> **Put a WAF in front of a vulnerable app, attack it, and compare what gets logged with what gets blocked.** An Azure Application Gateway with WAF_v2 protects a deliberately vulnerable web app (DVWA) on a private VM, and sends its firewall logs to Log Analytics.

**Author:** Romy Francis ([@R-Cipher](https://github.com/R-Cipher))

---

## 📋 At a Glance

| | |
|---|---|
| **Cloud** | Microsoft Azure |
| **Region** | East US |
| **IaC** | Terraform, AzureRM `~> 5.0.0` (locked `5.0.1`) |
| **Image build** | Packer, Azure plugin `~> 2.0`, Ubuntu 22.04 LTS Gen2 |
| **Resources managed** | 11, all in one resource group |
| **Edge** | Application Gateway `WAF_v2`, 1 capacity unit, HTTP on port 80 |
| **WAF rules** | OWASP 3.2 managed rule set plus one custom rule |
| **WAF mode** | Detection in the committed code; both Detection and Prevention were tested |
| **Target app** | DVWA in a Docker container, on a VM with no public IP |
| **Logging** | Firewall log, access log and metrics to Log Analytics (30-day retention) |

> ⚠️ **DVWA is vulnerable on purpose.** Run this only in a subscription you own, and destroy it when you finish.
---
## Video Walkthrough

<a href="https://www.loom.com/share/62b78477dbc1432888e0a451d20a398e">
  <img src="lab03-video-thumbnail.png" alt="Watch the Lab 03 walkthrough: Azure WAF detect vs. block" width="480">
</a>

## 📑 Table of Contents

1. [Business Problem and Use Case](#1--business-problem-and-use-case)
2. [Architecture](#2--architecture)
3. [Key Concepts](#3--key-concepts)
4. [Design Decisions](#4--design-decisions)
5. [Prerequisites](#5--prerequisites)
6. [Project Structure and Naming](#6--project-structure-and-naming)
7. [The Code](#7--the-code)
8. [Deployment](#8--deployment)
9. [Detection vs Prevention](#9--detection-vs-prevention)
10. [Validation](#10--validation)
11. [Troubleshooting](#11--troubleshooting)
12. [Clean Up](#12--clean-up)
13. [Key Takeaways and Next Steps](#13--key-takeaways-and-next-steps)

---

## 1. 💼 Business Problem and Use Case

### The problem

Many companies depend on older web apps that have known flaws and can't be fixed quickly. The vendor is gone, the code is fragile, or the fix is months away. Until then, the app is exposed to common attacks such as SQL injection and cross-site scripting.

Network rules alone don't help. If port 80 is open so customers can use the app, an attack arrives on the same port as a normal request.

### The use case

*This is an example scenario, not a real client.*

A mid-sized retailer runs a customer order portal that a penetration test found vulnerable to SQL injection. The rewrite is six months out, and the portal can't go offline. The business needs to:

- **Reduce risk now**, without changing the application code
- **Avoid blocking real customers**, because a false positive is a lost order
- **Have evidence** of who is attacking and what they tried, for the security team and auditors

### The solution

| Business need | How this lab meets it |
|---|---|
| Protect the app without code changes | Application Gateway inspects each request before it reaches the app |
| Remove direct exposure | The app VM has only a private IP; the gateway is the public entry point |
| Avoid blocking real customers | Start in **Detection** mode, review matches, then move to **Prevention** |
| Cover a risk specific to this app | A custom rule runs before the managed OWASP rules |
| Keep evidence | Firewall and access logs go to Log Analytics and are searchable with KQL |

DVWA stands in for the vulnerable portal. A WAF buys time; it doesn't replace fixing the code.

---

## 2. 🌐 Architecture

![Lab 03 architecture: Application Gateway WAF_v2 in front of a private DVWA VM, with logs sent to Log Analytics](architecture-diagram.png)

### Request flow

```mermaid
flowchart LR
    C["Client"] -->|"HTTP :80"| PIP["Public IP"]
    PIP --> L["http-listener"]
    L --> W{"WAF policy<br/>custom rule, then OWASP 3.2"}
    W -->|"no match"| VM["DVWA VM<br/>10.20.2.10:80"]
    W -->|"match in Detection"| VM
    W -->|"blocked in Prevention"| B["403 Forbidden"]
    W -. "firewall + access logs" .-> LAW[("Log Analytics")]
```

### Azure resources

```
rg-lab-webapp-romy
├── vnet-webapp-romy                 10.20.0.0/16
│   ├── AppGatewaySubnet             10.20.1.0/24
│   │   └── appgw-waf-romy           Application Gateway (WAF_v2)
│   └── backend-subnet               10.20.2.0/24
│       └── nic-dvwa-romy            10.20.2.10 (static)
│           └── vm-dvwa-romy         Standard_D2s_v4, DVWA container
├── pip-appgw-romy                   Standard, static public IP
├── waf-policy-romy                  OWASP 3.2 + blockDvwaExposure
├── law-lab-webapp-romy              Log Analytics workspace
└── diag-appgw                       Diagnostic setting on the gateway

rg-lab-pentest-images-romy           Existing group, not managed by this Terraform
└── DVWA_target                      Managed image built by Packer
```

---

## 3. 🧠 Key Concepts

| Concept | Plain-English meaning |
|---|---|
| **WAF** | Web Application Firewall. Reads the content of web requests and looks for attacks, which a port-based firewall can't do. |
| **Application Gateway** | Azure's layer 7 load balancer. Here it is the public entry point and hosts the WAF. |
| **WAF policy** | A separate resource holding the mode and rules. The gateway points to it with `firewall_policy_id`. |
| **Detection mode** | Logs requests that match a rule, but still lets them through. |
| **Prevention mode** | Logs matching requests and blocks them with a `403`. |
| **OWASP 3.2 rule set** | Managed rules for common attacks such as SQL injection and cross-site scripting. |
| **Custom rule** | A rule you write yourself. It is evaluated before the managed rules. |
| **DVWA** | Damn Vulnerable Web Application, an app built with security holes for practice. |
| **Managed image** | A saved VM disk that new VMs can be created from. |

---

## 4. 🧩 Design Decisions

| Decision | Reasoning | Trade-off |
|---|---|---|
| **Start in Detection mode** | Shows what the rules would catch before they affect real users. | Attacks still reach the app until you switch to Prevention. |
| **Application Gateway WAF, not Front Door** | One regional app with a private backend doesn't need a global edge service. | No global edge or caching. |
| **Standalone WAF policy** | Rules can be reviewed and changed separately from routing. | One more resource to manage. |
| **OWASP managed rules plus one custom rule** | Broad coverage from Microsoft's managed set, with room for app-specific rules. | Managed rules may need tuning for false positives. |
| **No public IP on the VM** | Internet users can reach the app only through the gateway. | Administration needs another route, such as Run Command or Bastion. |
| **Static private IP (`10.20.2.10`)** | The backend pool targets a fixed address. | The address is written in two places and must match. |
| **Separate subnets** | Application Gateway needs its own subnet, and the split gives each tier a boundary for future NSGs. | No NSGs are attached yet. |
| **Bake DVWA into an image with Packer** | The VM starts with the app already installed, so each rebuild is the same. | A change to the app means a new image build. |
| **Fixed capacity of 1** | Keeps lab cost down and predictable. | No autoscaling, and not suitable for production availability. |
| **Send both firewall and access logs** | The firewall log shows which rule matched; the access log shows the response the client got. | More log data to pay for. |

---

## 5. ✅ Prerequisites

- An Azure subscription where you can create resource groups, networking, VMs and an Application Gateway
- vCPU quota in East US for `Standard_D2s_v6` (image build) and `Standard_D2s_v4` (lab VM)
- [Azure CLI](https://learn.microsoft.com/cli/azure/install-azure-cli), signed in
- [Terraform](https://developer.hashicorp.com/terraform/install)
- [Packer](https://developer.hashicorp.com/packer/install)
- A resource group to hold the managed image (created in Step 1)

```bash
az login
az account set --subscription "<subscription-id-or-name>"
```

---

## 6. 📁 Project Structure and Naming

```
Lab03-Web-Application-Security/
├── dvwa-image/
│   ├── scripts/
│   │   └── install-target-dvwa.sh   # Installs Docker and starts DVWA
│   ├── target-image.pkr.hcl         # Packer template
│   └── variables.pkrvars.hcl        # Your values (do not commit)
├── infra/
│   ├── main.tf                      # Network, VM, gateway, WAF, logging
│   ├── providers.tf                 # AzureRM provider
│   ├── variables.tf
│   └── terraform.tfvars             # Your values (do not commit)
├── architecture-diagram.png
└── README.md
```

### Terraform variables

| Variable | Default | Purpose |
|---|---|---|
| `your_name` | none (required) | Added to resource names |
| `location` | none (required) | Azure region; must match the image's region |
| `admin_username` | none (required) | VM admin user |
| `admin_password` | none (required) | VM admin password, marked sensitive |
| `source_image_reference` | none (required) | Resource ID of the Packer image |

### Packer variables

| Variable | Default | Purpose |
|---|---|---|
| `subscription_id` | none (required) | Subscription used for the build |
| `location` | `eastus` | Build and image region |
| `image_resource_group` | none (required) | Existing resource group for the image |
| `image_name` | none (required) | Name of the managed image |

### 🔐 Keep these out of Git

```gitignore
*.tfvars
*.pkrvars.hcl
*.tfstate
*.tfstate.*
.terraform/
```

`terraform.tfvars` holds the VM password in plain text. Terraform state can hold it too, even though the variable is marked `sensitive`.

---

## 7. 🧱 The Code

<details>
<summary><b>infra/providers.tf</b></summary>

```hcl
terraform {
  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 5.0.0"
    }
  }
}

provider "azurerm" {
  features {
    resource_group {
      prevent_deletion_if_contains_resources = false
    }
  }
}
```

</details>

<details>
<summary><b>infra/variables.tf</b></summary>

```hcl
variable "your_name" {
  description = "Your name appened to the resource name"
  type        = string
}

variable "location" {
  description = "The location for the resources"
  type        = string
}

variable "admin_username" {
  description = "The admin username for the virtual machine"
  type        = string
}

variable "admin_password" {
  description = "The admin password for the virtual machine"
  type        = string
  sensitive   = true
}

variable "source_image_reference" {
  description = "The source image reference for the virtual machine"
  type        = any
}
```

</details>

<details>
<summary><b>infra/main.tf</b></summary>

```hcl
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
```

</details>

<details>
<summary><b>dvwa-image/target-image.pkr.hcl</b></summary>

```hcl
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
```

</details>

<details>
<summary><b>dvwa-image/scripts/install-target-dvwa.sh</b></summary>

```bash
#!/usr/bin/env bash
 set -Eeuo pipefail
 
 readonly CONTAINER_NAME="dvwa"
 readonly IMAGE="vulnerables/web-dvwa"
 readonly URL="http://127.0.0.1/"
 
 fail() {
   echo "ERROR: $*" >&2
   docker ps -a --filter "name=^/${CONTAINER_NAME}$" >&2 || true
   docker logs --tail 100 "$CONTAINER_NAME" >&2 || true
   exit 1
 }
 
 trap 'fail "Installation failed at line $LINENO."' ERR
 export DEBIAN_FRONTEND=noninteractive
 
 apt-get update
 apt-get install -y --no-install-recommends docker.io curl ca-certificates
 
 systemctl enable docker
 systemctl start docker
 systemctl is-active --quiet docker || fail "Docker is not active"
 
 docker pull "$IMAGE"
 docker rm -f "$CONTAINER_NAME" >/dev/null 2>&1 || true
 
 docker run -d \
   --name "$CONTAINER_NAME" \
   --restart unless-stopped \
   -p 80:80 \
   "$IMAGE" >/dev/null
 
 for attempt in $(seq 1 60); do
   if curl --silent --show-error --fail --max-time 5 "$URL" >/dev/null; then
     echo "DVWA is ready at $URL"
     exit 0
   fi
   docker inspect -f '{{.State.Running}}' "$CONTAINER_NAME" 2>/dev/null | grep -q true || fail "DVWA stopped before becoming ready"
   sleep 2
 done
 
 fail "DVWA did not become ready within 120 seconds"
```

</details>

### Notes on the code

- **The WAF is attached by one line:** `firewall_policy_id` on the gateway links it to the policy.
- **`blockDvwaExposure`:** matches any query string containing `DVWA` or `dvwa`. Its action is `Block`, but that takes effect only in Prevention mode.
- **The install script checks its own work:** it waits up to 120 seconds for DVWA to respond and fails the Packer build if it doesn't.
- **The container survives a reboot:** Docker is enabled at boot and the container uses `--restart unless-stopped`, so DVWA starts when a VM is created from the image.

---

## 8. 🚀 Deployment

### Step 1: Build the DVWA image

Create the image resource group if you don't have one:

```bash
az group create --name "<image-resource-group>" --location eastus
```

Create `dvwa-image/variables.pkrvars.hcl`:

```hcl
location             = "eastus"
subscription_id      = "00000000-0000-0000-0000-000000000000"
image_resource_group = "<image-resource-group>"
image_name           = "DVWA_target"
```

Build it from inside `dvwa-image/`, because the script path is relative:

```bash
cd dvwa-image
packer init target-image.pkr.hcl
packer validate -var-file="variables.pkrvars.hcl" target-image.pkr.hcl
packer build -var-file="variables.pkrvars.hcl" target-image.pkr.hcl
```

### Step 2: Get the image ID

```bash
az image show \
  --resource-group "<image-resource-group>" \
  --name "DVWA_target" \
  --query id --output tsv
```

### Step 3: Create your variables file

Create `infra/terraform.tfvars`:

```hcl
your_name              = "romy"
location               = "eastus"
admin_username         = "<admin-username>"
admin_password         = "<strong-password>"
source_image_reference = "<image-id-from-step-2>"
```

### Step 4: Deploy the lab

```bash
cd ../infra
terraform init
terraform validate
terraform plan
terraform apply
```

Expect **11 resources to add**. Get the public address when it finishes:

```bash
terraform output -raw appgw_public_ip
```

Open `http://<appgw-public-ip>/` in a browser. The DVWA login page should load through the gateway.

---

## 9. 🔀 Detection vs Prevention

This is the main test in the lab: send the same requests in each mode and compare. Both modes were tested.

| | Detection | Prevention |
|---|---|---|
| **Normal request** | Reaches DVWA | Reaches DVWA |
| **Request that breaks a WAF rule** | Logged, still reaches DVWA | Logged and blocked with `403` |
| **`blockDvwaExposure` match** | Logged only, despite the `Block` action | Blocked with `403` |
| **Risk** | Attacks get through | Real users may be blocked by a false positive |
| **When to use it** | First rollout and tuning | Production, once tuned |

### Send the test requests

```bash
IP=$(terraform output -raw appgw_public_ip)

# 1. Normal request
curl -s -o /dev/null -w "%{http_code}\n" "http://$IP/login.php"

# 2. Matches the custom rule
curl -s -o /dev/null -w "%{http_code}\n" "http://$IP/login.php?test=dvwa"

# 3. SQL injection pattern, for the OWASP rules
curl -s -o /dev/null -w "%{http_code}\n" "http://$IP/login.php?id=1%27%20OR%20%271%27%3D%271"
```

| Request | Expected in Detection | Expected in Prevention |
|---|---|---|
| 1. Normal | `200` | `200` |
| 2. Custom rule | `200` | `403` |
| 3. SQL injection | `200` | `403` |

### Switch modes

In `infra/main.tf`, change the mode in `policy_settings`:

```hcl
mode = "Prevention"
```

Then run `terraform apply` and send the same three requests again. Change it back to `"Detection"` to return to the committed setting.

---

## 10. 🔍 Validation

| Check | How |
|---|---|
| Terraform is valid | `terraform validate` in `infra/` |
| Backend is healthy | `az network application-gateway show-backend-health --resource-group rg-lab-webapp-romy --name appgw-waf-romy` |
| App loads through the gateway | `http://<appgw-public-ip>/` shows the DVWA login page |
| VM has no public IP | `az vm list-ip-addresses --resource-group rg-lab-webapp-romy --output table` shows only `10.20.2.10` |
| WAF mode is what you expect | `az network application-gateway waf-policy show --resource-group rg-lab-webapp-romy --name waf-policy-romy --query policySettings.mode` |
| Logs arrive | Run the KQL queries below in the Log Analytics workspace |

### Which rules matched?

```kusto
AzureDiagnostics
| where Category == "ApplicationGatewayFirewallLog"
| project TimeGenerated, clientIp_s, requestUri_s, ruleId_s, action_s, Message
| order by TimeGenerated desc
```

### Which rules fire most often?

```kusto
AzureDiagnostics
| where Category == "ApplicationGatewayFirewallLog"
| summarize Hits = count() by ruleId_s, action_s, Message
| order by Hits desc
```

Use the second query for tuning before you move to Prevention.

> 💡 New logs can take several minutes to appear. Browsing by IP address can also match an OWASP rule about numeric host headers, so expect some entries from normal traffic.

---

## 11. 🔧 Troubleshooting

| Symptom | Likely cause | Fix |
|---|---|---|
| Packer reports missing variables | `variables.pkrvars.hcl` isn't loaded automatically | Pass `-var-file="variables.pkrvars.hcl"` |
| Packer can't find the install script | Packer was run from another folder | Run it from `dvwa-image/` |
| Packer can't find the image resource group | The template expects it to exist | Create it first with `az group create` |
| VM creation fails on the image | Wrong image ID, or the image is in another region | Check `source_image_reference`, and use the same `location` for both |
| Quota or size error | No vCPU quota for the VM size in the region | Request quota, or change the size |
| Gateway returns `502` | The backend is unhealthy | Check backend health, then confirm the `dvwa` container is running on the VM |
| Attacks aren't blocked | The policy is in Detection mode | Set `mode = "Prevention"` and apply |
| Normal requests get `403` | False positive in Prevention mode | Find the rule ID in the firewall log, then add an exclusion or tune that rule |
| No firewall logs | Ingestion delay, or no request matched a rule | Send test request 3, wait, then query again |

---

## 12. 🧹 Clean Up

```bash
cd infra
terraform destroy
```

This removes the 11 lab resources. It does **not** remove the Packer image, which Terraform doesn't manage:

```bash
az image delete --resource-group "<image-resource-group>" --name "DVWA_target"
```

> ⚠️ The provider sets `prevent_deletion_if_contains_resources = false`, so destroy also deletes anything you added to the lab resource group by hand.

### 💰 What costs money

| Item | Why |
|---|---|
| Application Gateway WAF_v2 | Hourly charge plus capacity, even with no traffic |
| `Standard_D2s_v4` VM and its disk | Compute while running; the disk while it exists |
| Standard public IP | Hourly charge while it exists |
| Log Analytics | Billed by data ingested |
| Managed image | Storage while it exists |
| Packer build VM | Compute during the build only |

The WAF policy setting, VNet and subnets aren't the cost drivers here. Check the [Azure pricing calculator](https://azure.microsoft.com/pricing/calculator/) for current rates, and destroy the lab when you finish.

---

## 13. 🏁 Key Takeaways and Next Steps

### What this lab demonstrates

- ✅ Protecting a vulnerable web app without changing its code
- ✅ The practical difference between WAF Detection and Prevention
- ✅ Combining managed OWASP rules with a custom rule
- ✅ Keeping a backend private behind Application Gateway
- ✅ Building a repeatable VM image with Packer and deploying it with Terraform
- ✅ Investigating WAF activity with KQL

### Known limitations

- The committed code runs in Detection mode, so it logs attacks but doesn't stop them.
- Anyone on the internet can reach DVWA through the gateway. There is no source IP restriction.
- Traffic is HTTP only, from client to gateway and from gateway to VM.
- No NSGs are attached to either subnet.
- The custom rule checks only the query string, and only for `DVWA` and `dvwa`. Mixed case such as `Dvwa`, or a match in the URL path, is not caught.
- The VM uses password authentication.
- There is one VM and one gateway capacity unit, so there is no high availability.
- The DVWA container image isn't pinned to a version.
- Terraform state is stored locally.

### Planned enhancements

- 🚦 Restrict access to a trusted IP with an NSG or a WAF custom rule
- 🔒 Add an HTTPS listener with a certificate from Key Vault, and redirect HTTP
- 🧱 Add NSGs so the backend accepts port 80 only from `AppGatewaySubnet`
- 🔁 Make the WAF mode a Terraform variable
- 🔑 Replace the VM password with an SSH key
- 🔔 Add an alert for spikes in WAF matches
- ☁️ Move Terraform state to an Azure Storage backend

### References

- [WAF on Application Gateway overview](https://learn.microsoft.com/azure/web-application-firewall/ag/ag-overview)
- [Troubleshoot WAF for Application Gateway](https://learn.microsoft.com/azure/web-application-firewall/ag/web-application-firewall-troubleshoot)
