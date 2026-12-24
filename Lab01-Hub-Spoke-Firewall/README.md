# Azure Network Security and Traffic Analysis Lab

[![Microsoft Azure](https://img.shields.io/badge/Microsoft_Azure-0078D4?style=flat&logo=microsoftazure&logoColor=white)](https://azure.microsoft.com/)
[![Terraform](https://img.shields.io/badge/Terraform-7B42BC?style=flat&logo=terraform&logoColor=white)](https://www.terraform.io/)

## At a Glance

Lab 1 is an end-to-end Azure hub-and-spoke network security implementation. It builds a hub VNet with Azure Firewall and Bastion, two peered spoke VNets with private Ubuntu VMs, user-defined routes (UDRs), network security groups (NSGs), Network Watcher flow logs and packet capture, Traffic Analytics, and Log Analytics KQL validation.

The lab was validated with traffic between `10.1.1.4` (Spoke 1) and `10.2.1.4` (Spoke 2). The final teardown removes the lab resources to avoid ongoing Azure charges.

[Watch the video walkthrough here](https://www.loom.com/share/2c9ebc20d515456da30a91191a02d64a)

## Table of Contents

- [1. Objective and Architecture](#1-objective-and-architecture)
- [2. What This Project Implements](#2-what-this-project-implements)
- [3. Repository Structure](#3-repository-structure)
- [4. Prerequisites](#4-prerequisites)
- [5. Deploy and Validate](#5-deploy-and-validate)
- [6. Validation Evidence](#6-validation-evidence)
- [7. Troubleshooting and Roadblocks](#7-troubleshooting-and-roadblocks)
- [8. Teardown and Cost Control](#8-teardown-and-cost-control)
- [9. Security and Platform Notes](#9-security-and-platform-notes)
- [10. Key Takeaways](#10-key-takeaways)

## 1. Objective and Architecture

The objective is to prove that traffic between two private spoke VMs can be routed through a central Azure Firewall and then observed with Azure monitoring tools.

![Lab 1 Azure hub-and-spoke network architecture](lab01-network-architecture.png)

Traffic path:

1. Spoke 1 (`10.1.0.0/16`) sends traffic from its VM subnet (`10.1.1.0/24`).
2. A UDR sends `10.2.0.0/16` traffic to the Azure Firewall private IP in the hub.
3. Hub-to-spoke and spoke-to-hub VNet peerings provide the connected network path.
4. Azure Firewall evaluates the ICMP and TCP network rule.
5. Spoke 2 receives the traffic on `10.2.1.0/24`; the reverse UDR sends return traffic through the firewall.

The hub uses `10.0.0.0/16`, including dedicated `AzureFirewallSubnet`, `AzureFirewallManagementSubnet`, and `AzureBastionSubnet` subnets. Bastion Standard provides controlled access to the private VMs.

## 2. What This Project Implements

- Resource group, VNets, subnets, and private Ubuntu VMs.
- Bidirectional hub/spoke VNet peering with forwarded traffic enabled.
- Azure Firewall Basic with a rule allowing ICMP and TCP between the spoke address spaces.
- UDRs that force spoke-to-spoke traffic through the firewall instead of the default peering route.
- NSG rules for SSH and ICMP validation.
- Azure Bastion Standard with native-client tunneling enabled.
- Network Watcher and virtual network flow logs for both spokes.
- Storage for raw flow-log records and Log Analytics for Traffic Analytics.
- Firewall diagnostic logs sent to Log Analytics.
- Network Watcher packet capture and Wireshark inspection.
- Validation, troubleshooting, and teardown procedures.

## 3. Repository Structure

```text
.
├── Lab01-Hub-Spoke-Firewall/
│   ├── infra/
│   │   ├── main.tf
│   │   ├── variables.tf
│   │   ├── outputs.tf
│   │   └── providers.tf
│   └── lab01-network-architecture.png
└── README.md
```

Terraform state, plans, variable files, credentials, and downloaded packet captures are environment-specific artifacts. Do not commit secrets or subscription-specific values.

## 4. Prerequisites

- An Azure subscription and permission to create networking, compute, monitoring, storage, and Bastion resources.
- Azure CLI, Terraform, and Wireshark.
- A logged-in Azure CLI session:

  ```bash
  az login
  az account set --subscription "<subscription-id>"
  az account show --query "{subscription:id,tenant:tenantId,user:user.name}" --output table
  ```

- A globally unique name suffix. The validated example uses `romy`.
- A secure admin password or SSH key supplied through a local, ignored variable mechanism. Never place the plaintext lab password in this README.

## 5. Deploy and Validate

Run Azure control-plane commands from the local workstation. Do not assume that an SSH shell on a VM has the required Azure CLI extensions, permissions, or network access.

```bash
cd Lab01-Hub-Spoke-Firewall/infra
terraform init
terraform validate
terraform plan \
  -var='yourname=romy' \
  -var='admin_password=<lab-password>'
terraform apply \
  -var='yourname=romy' \
  -var='admin_password=<lab-password>'
```

Record the outputs without exposing credentials:

```bash
terraform output
az vm list -g "rg-lab-network-romy" \
  --query "[].{name:name,privateIp:networkProfile.networkInterfaces[0].id}" \
  --output table
```

Confirm the actual private addresses before testing. The validated run used:

```text
Spoke 1 VM: 10.1.1.4
Spoke 2 VM: 10.2.1.4
```

### Bastion SSH

`az ssh vm` timed out because the VMs are private-only and the command does not create a private route. Use the Bastion Standard native client instead:

```bash
az network bastion ssh \
  --name "bastion-romy" \
  --resource-group "rg-lab-network-romy" \
  --target-resource-id "<target-vm-resource-id>" \
  --auth-type password \
  --username "<admin-username>"
```

The Bastion host must have `tunneling_enabled = true`. For peered-VNet CLI SSH, Bastion Standard is the appropriate lab choice; Bastion Developer is limited to same-VNet portal sessions, while Premium is unnecessary for this validation. The `enableTunneling` Azure CLI extension initially produced a `KeyError`; updating the extension resolved it:

```bash
az extension update --name bastion
az extension show --name bastion --query version --output tsv
```

### Connectivity and packet capture

From Spoke 1, test Spoke 2:

```bash
ping -c 30 10.2.1.4
```

Create a Network Watcher packet capture against the source VM, stop it after the test, and download the resulting `.cap` file. Captures may be stored under nested blob names; download using the complete blob name rather than only the visible folder:

```bash
az vm extension set \
  --resource-group "rg-lab-network-romy" \
  --vm-name "vm-spoke1-romy" \
  --name NetworkWatcherAgentLinux \
  --publisher Microsoft.Azure.NetworkWatcher

az network watcher packet-capture show-status \
  --location "eastus" \
  --name "<capture-name>"

az storage blob download \
  --account-name "<storage-account>" \
  --container-name "<container>" \
  --name "<full/nested/blob-name.cap>" \
  --file "spoke1-to-spoke2.cap" \
  --auth-mode login
```

Open the capture in Wireshark and filter with `icmp`. The expected evidence is echo requests from `10.1.1.4` and echo replies from `10.2.1.4`.

## 6. Validation Evidence

### ICMP result

The validation produced **30 successful ICMP requests and 30 replies** between `10.1.1.4` and `10.2.1.4`. This confirms reachability through the configured route and firewall rule, not merely that the two VNets were peered.

### Packet capture interpretation

Wireshark showed the request/reply pairs and the expected private source and destination addresses. The packet capture is endpoint evidence: it proves what the capture point observed, but it does not by itself prove every intermediate hop. TTL values can change at routed hops, and a capture taken on one side of the path will not show the other side's entire route. Interpret TTL and source fields together with UDR, firewall, and flow-log evidence.

### Bastion evidence

Bastion Standard native-client SSH records showed successful access to the private VM without assigning a public IP to either spoke VM. The records also confirmed that the SSH path depended on Bastion tunneling and the permitted NSG rule.

### Traffic Analytics and KQL

Traffic Analytics records appeared in the current `NTANetAnalytics` table after the expected processing delay. A representative query is:

```kusto
NTANetAnalytics
| where TimeGenerated > ago(24h)
| where SrcIp == "10.1.1.4" or DestIp == "10.2.1.4"
| summarize Records=count(), Bytes=sum(toint(OutboundBytes)) by SrcIp, DestIp, L4Protocol
| order by Records desc
```

The observations were:

- Flow data was delayed and aggregated; it did not arrive as one Log Analytics row per ping packet.
- The ICMP traffic was visible as summarized network flow evidence, alongside the packet capture's per-packet evidence.
- Some records had blank `SrcIp` or a blank platform-rule field. Those values are not proof that traffic was absent; they can reflect aggregation, record type, or a field that is not populated for that path.
- Older examples use `AzureNetworkAnalytics_CL`; the current Traffic Analytics table for this lab is `NTANetAnalytics`. Query the table that exists in the workspace.

## 7. Troubleshooting and Roadblocks

| Symptom | Resolution |
|---|---|
| `az ssh vm` times out | The VMs are private-only. Use Bastion, VPN, or another private path; `--prefer-private-ip` only selects an address. |
| Bastion CLI SSH cannot reach a peered VNet | Use Bastion Standard (not Developer); Premium is not required for this lab. Enable native-client tunneling. |
| Bastion tunneling is not available | Set `tunneling_enabled = true` and update the Bastion CLI extension. |
| `enableTunneling` raises an Azure CLI extension `KeyError` | Run `az extension update --name bastion`, then retry the command. |
| Azure commands fail from a VM shell | Run control-plane commands locally with the intended tenant, subscription, permissions, and CLI extensions. |
| Packet capture cannot start | Install the `NetworkWatcherAgentLinux` extension on the target VM, verify the VM is running and the Network Watcher is in the correct region, then retry. |
| `show-status` syntax fails | Use `az network watcher packet-capture show-status --location "<region>" --name "<capture-name>"`; this command does not take `--resource-group`. Check `az network watcher packet-capture show-status --help`. |
| Downloaded capture is empty or missing | Flow-log and capture artifacts may use nested blob names. List the container and download the complete `.cap` blob name. |
| Traffic Analytics query returns no rows | Allow for delayed/aggregated processing, verify the workspace and time window, and query `NTANetAnalytics` rather than assuming the legacy `AzureNetworkAnalytics_CL` table. |
| `SrcIp` or platform-rule fields are blank | Treat blank fields as a record-shape or aggregation nuance. Correlate with packet capture, firewall logs, and the other populated flow fields. |
| TTL appears unexpected | TTL is not a route trace. Source-side capture, routing hops, and packet-processing behavior can change the observed value; correlate with UDR and firewall evidence. |

## 8. Teardown and Cost Control

Azure Firewall, Bastion, public IPs, VMs, storage, and Log Analytics can incur charges. Tear down immediately after validation:

```bash
cd Lab01-Hub-Spoke-Firewall/infra
terraform destroy \
  -var='yourname=romy' \
  -var='admin_password=<lab-password>'
```

If Terraform state is unavailable, delete only the lab resource group after verifying its name and contents:

```bash
az group show --name "rg-lab-network-romy" --output table
az group delete --name "rg-lab-network-romy" --yes --no-wait
```

Confirm that the resource group, public IPs, Bastion, firewall, VMs, storage account, Network Watcher resources, and Log Analytics workspace are gone. Keep any evidence needed for the lab before deletion.

## 9. Security and Platform Notes

- Use placeholders for subscription IDs, passwords, secrets, and SSH keys. Never commit a plaintext password, private key, `terraform.tfvars`, or sensitive state.
- The NSG rules in this teaching lab allow SSH and ICMP broadly. Restrict source ranges for real environments.
- The lab uses virtual network flow logs. NSG flow logs are a legacy/retiring path: Azure stopped accepting new NSG flow logs after June 30, 2025, and existing NSG flow logs are scheduled to retire September 30, 2027. Do not treat a new NSG-flow-log design as a future production recommendation; review Microsoft's current migration guidance and platform support.
- A Network Watcher is regional and may already exist in `NetworkWatcherRG`. Reuse the correct regional watcher rather than creating duplicates in a production design.
- Terraform state can contain sensitive infrastructure details. Protect it and remove local lab artifacts according to the environment's retention requirements.

## 10. Key Takeaways

Peering supplies connectivity, but it does not by itself enforce centralized inspection. UDRs create the intended inspection path, Azure Firewall makes the allow/deny decision, NSGs provide subnet/NIC controls, Bastion provides private administrative access, packet capture proves packet-level behavior, and Traffic Analytics/KQL provides delayed flow-level correlation. Validate the complete chain, then tear down the lab.
