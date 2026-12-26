# Lab 3 Learning Notes — Web Application Security

## Lab purpose

This lab places deliberately vulnerable DVWA behind an Azure Application Gateway WAF. The workflow is:

1. Terraform deploys the network, DVWA backend, Application Gateway WAF, public IP, and Log Analytics.
2. WAF **Detection** mode logs suspicious requests but forwards them to DVWA.
3. Authorized tests demonstrate SQL injection, stored XSS, and command injection against DVWA.
4. WAF **Prevention** mode logs suspicious requests and blocks them before they reach DVWA.
5. A custom WAF rule and KQL queries are used to validate organization-specific protection.
6. `terraform destroy` removes the lab and stops the WAF hourly cost.

The WAF is a protective layer; it does not repair the vulnerable DVWA code.

## The common idea behind injection attacks

All three attacks take advantage of an application treating user-provided text as **instructions** instead of only as data.

| Attack | Where the injected instructions execute | Main impact |
| --- | --- | --- |
| XSS | A visitor's browser | Changes page behavior or affects browser sessions and other viewers |
| SQL injection | The application's database query | Changes query logic and may expose or alter database data |
| Command injection | The server's operating system | Runs unintended commands on the VM and may expose files or system information |

## XSS — Cross-Site Scripting

### What happens

DVWA stores the guestbook entry and later inserts it into the returned HTML without safely encoding it. If the stored value contains HTML/JavaScript, the browser interprets it as executable code instead of ordinary text.

The vulnerable application delivers the payload, but the **browser** is where the JavaScript executes. With stored XSS, every user who views the affected page can trigger the stored payload.

### Expected lab behavior

Ordinary text appearing below the form is normal guestbook behavior. To prove stored XSS, use a harmless alert-only payload in the Message field while DVWA is set to Low security:

```html
<script>alert('Stored XSS')</script>
```

The alert should appear when the entry is rendered. A shorter alternative is:

```html
<svg/onload=alert(1)>
```

Another harmless persistence test is:

```html
<script>document.title='Stored XSS proof'</script>
```

Reloading the guestbook should change the browser tab title. Use **Clear Guestbook** after testing.

Do not use cookie-stealing or data-exfiltration payloads for this lab.

### Why the payload format can vary

`<script>...</script>` is the classic form when input is inserted into HTML content. The effective syntax depends on the context where the application places the input: HTML content, an HTML attribute, a URL, or JavaScript code.

Common defenses include output encoding, input validation, framework auto-escaping, and Content Security Policy.

## SQL injection

### What happens

The vulnerable application builds a SQL statement by concatenating form input. SQL syntax entered into a field can change the meaning of the database query rather than remain a normal user ID.

The database may return records that should not be returned or allow authentication logic to be bypassed. The main affected component is the database and the application logic that depends on its results.

## Command injection

### What happens

The vulnerable application builds an operating-system command from user input. Extra command syntax can cause the server to execute an additional command.

The command runs on the VM hosting DVWA, so this attack can affect server files, processes, configuration, and system information. It is different from XSS because the execution location is the server operating system, not the browser.

## Detection versus Prevention

| WAF mode | Request behavior | DVWA receives the request? | Expected result |
| --- | --- | --- | --- |
| Detection | Log and forward | Yes | The vulnerable behavior can be observed |
| Prevention | Log and block | No | Matching malicious traffic normally receives HTTP 403 |

Detection mode is useful for observing matches and tuning rules. Prevention mode is used to enforce the protection.

## Custom WAF rule

The lab custom rule is named `blockDvwaExposure` because Azure WAF custom rule names must be alphanumeric; names with hyphens can fail with `ApplicationGatewayFirewallCustomRuleInvalidName`.

The rule:

- Inspects the **query string**, the part of a URL after `?`.
- Matches values containing `DVWA` or `dvwa`.
- Uses priority `1`, so it is evaluated early.
- Has action `Block`.
- Is attached to the Application Gateway through `firewall_policy_id`.

Example requests:

```text
# Baseline: should not match the custom rule
http://<appgw-public-ip>/?test=normal

# Trigger: should match the custom rule
http://<appgw-public-ip>/?app=DVWA
http://<appgw-public-ip>/?app=dvwa
```

With the current policy in Detection mode, a trigger can still load DVWA. That lack of visible blocking is expected; the match should appear in the WAF firewall log.

After changing the policy to Prevention and applying Terraform, repeat the trigger request. It should return HTTP 403 and should not reach DVWA.

This rule does not inspect every part of a request. A value in the URL path, an HTTP header, or a POST body will not match unless the rule is configured to inspect that variable.

## KQL validation

Allow a few minutes for diagnostic data to arrive in Log Analytics, then query recent custom-rule matches:

```kusto
AzureDiagnostics
| where ResourceType == "APPLICATIONGATEWAYS"
| where Category == "ApplicationGatewayFirewallLog"
| where TimeGenerated > ago(30m)
| where requestUri_s contains "DVWA" or requestUri_s contains "dvwa"
| project TimeGenerated, action_s, ruleId_s, ruleGroup_s,
          requestUri_s, clientIP_s
| order by TimeGenerated desc
```

Important fields include the action, rule ID, rule group, request URI, client IP, and event time. Detection should show a logged match while traffic continues. Prevention should show a blocked action and an HTTP 403 to the client.

## AT&T Internet Security warning

AT&T ActiveArmor/Internet Security may classify a public DVWA endpoint as a phishing page because the lab intentionally contains attack-like content.

Safe options:

- Verify the browser address matches the Terraform Application Gateway public IP.
- Allowlist only the exact lab IP or hostname through Smart Home Manager if it is confirmed to be the user's own lab.
- Temporarily use a phone hotspot for testing.
- Remove the exception and restore normal protection after the lab.

Do not expose DVWA directly to the public internet or create a broad security exception.

## VM password recovery and replacement

There are two different passwords:

### Linux VM administrator password

An existing VM administrator password can be reset with Azure CLI:

```bash
az vm user update \
  --resource-group rg-lab-webapp-<your_name> \
  --name vm-dvwa-<your_name> \
  --username <admin_username> \
  --password '<new-password>'
```

### DVWA web login

The common DVWA default is `admin` / `password`. If the DVWA account was changed and cannot be recovered, recreating the DVWA container or VM may be simpler.

### Replace only the VM

Prefer replacing only the VM rather than destroying the entire environment:

```bash
cd infra
terraform plan -replace='azurerm_linux_virtual_machine.dvwa'
terraform apply -replace='azurerm_linux_virtual_machine.dvwa'
```

This should preserve the VNet, subnets, NIC/private IP, Application Gateway/public IP, WAF, and Log Analytics. `terraform destroy -target=...` is possible for recovery, but targeted operations are exceptional and can leave an incomplete plan.

The current `infra/main.tf` does not include a `custom_data` installation script. Replacing the VM will not automatically reinstall Docker/DVWA unless the configured `source_image_id` already contains them or another provisioning step installs them.

## AzureRM 5 and configuration notes

The lab uses AzureRM `~> 5.0.0`. The WAF policy is a separate `azurerm_web_application_firewall_policy` resource and is associated with the Application Gateway using:

```hcl
firewall_policy_id = azurerm_web_application_firewall_policy.main.id
```

Use one WAF configuration approach in practice: an attached WAF policy or inline Application Gateway WAF configuration, not both.
