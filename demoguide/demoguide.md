[comment]: <> (please keep all comment items at the top of the markdown file)
[comment]: <> (please do not change the \*\*\*, as well as <div> placeholders for Note and Tip layout)
[comment]: <> (please keep the ### 1. and 2. titles as is for consistency across all demoguides)
[comment]: <> (section 1 provides a bullet list of resources + clarifying screenshots of the key resources details)
[comment]: <> (section 2 provides summarized step-by-step instructions on what to demo)
[comment]: <> (screenshots live in demoguide/images; capture list and file names are in demoguide/images/README.md)

# Demo Guide - SC-500 cloud and AI security lab

📑 Demo Guide Contents

---

### SC-500 cloud and AI security lab - demo scenario

<div style="background: lightgreen;
            font-size: 14px;
            color: black;
            padding: 5px;
            border: 1px solid lightgray;
            margin: 5px;">

**Note:** Below demo steps should be used **as a guideline** for doing your own demos. Please consider contributing to add additional demo steps.

</div>

<div style="background: lightblue;
            font-size: 14px;
            color: black;
            padding: 5px;
            border: 1px solid lightgray;
            margin: 5px;">

**Tip:** This guide is a 60-minute condensed version. The [presenter manual](https://github.com/passadis/tdd-azd-sc500-cloud-ai-security/blob/main/docs/PRESENTER-MANUAL.md) expands it into eight three-hour sessions, and the [operations guide](https://github.com/passadis/tdd-azd-sc500-cloud-ai-security/blob/main/docs/OPERATIONS-GUIDE.md) lists every command with its expected result.

</div>

---

### 1. What Resources are getting deployed

Contoso's service desk runs the fictional *Contoso Support Copilot*, an AI-assisted app for synthetic employee incidents. The scenario deploys the app with the controls a security engineer puts around it: Entra sign-in without secrets, an internal AI gateway, private endpoints, Bastion and Microsoft Sentinel. One workload demonstrates identity, network, data, AI and monitoring security. Deployment takes about 40 minutes, mostly for API Management.

Find the exact names with `azd env get-values`. Most resources are named `<type>-sc500-<token>`.

- rg-%azdenvironmentname% - Azure Resource Group, with every resource tagged `azd-env-name`.
- app-sc500-…, asp-sc500-…, id-sc500-… - App Service web app (Python), its P0v3 plan and its user-assigned managed identity. Entra sign-in is restricted to the presenter.
- apim-sc500-… - API Management Developer in **internal** VNet mode: the AI gateway. Its policy accepts only the app identity holding the `Gateway.Invoke` app role.
- ai-sc500-… - Azure OpenAI with a `gpt-4.1-mini` deployment (`DataZoneStandard` by default), with key authentication disabled and private access only.
- kv-sc500-… - Key Vault (RBAC, private, `demo-canary` trap secret).
- stsc500… - Storage account (private, shared keys disabled).
- sql-sc500-… / sqldb-sc500 - Azure SQL server and Basic database, Entra-only and audited.
- vnet-sc500-…, pe-*, privatelink.*, nsg-*, nat-sc500-… - VNet, private endpoints and private DNS zones, NSGs and NAT Gateway.
- bas-sc500-…, vm-sc500-… - Azure Bastion and a Linux analyst VM whose own identity deliberately has no permissions.
- log-sc500-… with Microsoft Sentinel, and appi-sc500-… - Log Analytics workspace and Application Insights.
- Microsoft Entra ID: sc500-signin-%env%-%suffix% and sc500-gateway-api-%env%-%suffix% app registrations, deleted by `azd down`.

<img src="https://raw.githubusercontent.com/passadis/tdd-azd-sc500-cloud-ai-security/refs/heads/main/demoguide/images/architecture.png" alt="SC-500 lab architecture" style="width:70%;">
<br></br>

<img src="https://raw.githubusercontent.com/passadis/tdd-azd-sc500-cloud-ai-security/refs/heads/main/demoguide/images/rg-overview.png" alt="Resource group overview" style="width:70%;">
<br></br>

<img src="https://raw.githubusercontent.com/passadis/tdd-azd-sc500-cloud-ai-security/refs/heads/main/demoguide/images/vnet-subnets.png" alt="Virtual network subnets" style="width:70%;">
<br></br>

### 2. What can I demo from this scenario after deployment

Pre-demo checklist (about 10 minutes before you start):

- `pwsh ./scripts/verify.ps1` passes. It checks sign-in enforcement, private DNS, NAT egress, gateway rejection and a real Key Vault 403.
- Sign in to the app as the presenter, select case SC-1001 and get an answer. A second account is refused in a private window.
- For the detection demo, the Sentinel rules are deployed (`pwsh ./scripts/deploy-sentinel-rules.ps1`) and the VM is running.

1. **Identity without secrets (8 min).** In Microsoft Entra ID, open the **sc500-signin-…** app registration and show **Certificates & secrets**: no client secrets, one federated credential for the app's managed identity. Open **sc500-gateway-api-…** and show the `Gateway.Invoke` app role; under **Enterprise applications**, *Assignment required* is **Yes**.

<img src="https://raw.githubusercontent.com/passadis/tdd-azd-sc500-cloud-ai-security/refs/heads/main/demoguide/images/entra-fc.png" alt="Federated credential instead of a client secret" style="width:70%;">
<br></br>

2. Browse to the app URL and sign in as the presenter. Then sign in with a second account in a private window and show the **403**: Entra authenticated the user, but App Service authentication authorizes only the presenter.

<img src="https://raw.githubusercontent.com/passadis/tdd-azd-sc500-cloud-ai-security/refs/heads/main/demoguide/images/app-signedin.png" alt="Contoso Support Copilot with synthetic cases" style="width:70%;">
<br></br>

3. **Network before RBAC (8 min).** From your laptop, run `az keyvault secret list --vault-name <VAULT_NAME>`. It fails with *Connection is not an approved private link*, even though you are the vault's Secrets Officer. Compare `Resolve-DnsName <VAULT_NAME>.vault.azure.net` on the laptop (public address) with `dig +short` on the VM through Bastion (private `10.222.2.x`).

<img src="https://raw.githubusercontent.com/passadis/tdd-azd-sc500-cloud-ai-security/refs/heads/main/demoguide/images/kv-network.png" alt="Key Vault with public network access disabled" style="width:70%;">
<br></br>

4. **Data access is not management access (8 min).** On the VM, the VM's own identity gets **403** from Key Vault and Storage, and `sqlcmd` with its managed identity fails to log in. Storage account keys are rejected because shared key access is disabled.

5. **Secure the AI path (10 min).** Ask the Copilot about SC-1001. In API Management, open **APIs** > *Support OpenAI* > inbound policy: `validate-azure-ad-token` (audience, allowed client, required role), then `authentication-managed-identity` to the model. On the VM, show three refusals: no token (**401**), wrong caller (Entra refuses to issue the token) and bypassing the gateway (the model returns *PermissionDenied*).

<img src="https://raw.githubusercontent.com/passadis/tdd-azd-sc500-cloud-ai-security/refs/heads/main/demoguide/images/apim-openai-policies.png" alt="API Management AI gateway policy" style="width:70%;">
<br></br>

6. **Hardening (8 min).** The VM has no public IP and uses Trusted Launch, and administration goes through Bastion. App Service uses HTTPS only and TLS 1.2, with FTP and basic publishing credentials disabled and VNet integration routing all traffic through NAT.

7. **Detect and investigate (10 min).** In Log Analytics, query the Key Vault audit events (`SecretGet`, `Forbidden`, caller IP from the VM subnet). In Microsoft Sentinel (or the Defender portal, if your tenant uses it), open the *SC-500 lab: denied Key Vault data-plane access* alert or incident and walk through its entities and timeline. Optionally, read the canary secret as the presenter from the VM to raise the **High** *SC-500 lab: canary secret was read* alert.

<img src="https://raw.githubusercontent.com/passadis/tdd-azd-sc500-cloud-ai-security/refs/heads/main/demoguide/images/sentinel-alerts.png" alt="Microsoft Sentinel alerts in the Defender portal: canary secret read (High) and denied Key Vault access (Medium)" style="width:70%;">
<br></br>

8. **Posture and trade-offs (8 min).** Walk through the scanner triage in the [security notes](https://github.com/passadis/tdd-azd-sc500-cloud-ai-security/blob/main/docs/SECURITY-NOTES.md): scanner misattributions, design exceptions (public app with Entra sign-in, Key Vault purge protection off for a disposable lab) and cost-gated options (Defender for SQL).

Contingency playbook:

- Sign-in fails right after deployment: wait a few minutes for Entra changes, then retry in a private window. If consent is blocked, an administrator grants it for the sc500-signin-… app.
- The Copilot returns *The AI gateway rejected the request (HTTP 401)*: the role assignment is still propagating. Wait five minutes, then `az webapp restart -g <AZURE_RESOURCE_GROUP> -n <APP_NAME>`.
- No Sentinel incident: confirm the rules exist under Sentinel > **Analytics**, re-run `pwsh ./scripts/verify.ps1` to generate a new denied read, and allow 5–15 minutes.
- VM commands fail: start the VM (`az vm start -g <AZURE_RESOURCE_GROUP> -n <VM_NAME>`) and allow a few minutes after the first boot for cloud-init to install Azure CLI and `sqlcmd`.

Clean up after the demo with `azd down --purge --force`. It removes the resource group, purges soft-deleted resources and deletes the two app registrations.

[comment]: <> (this is the closing section of the demo steps. Please do not change anything here to keep the layout consistant with the other demoguides.)
<br></br>

---

<div style="background: lightgray;
            font-size: 14px;
            color: black;
            padding: 5px;
            border: 1px solid lightgray;
            margin: 5px;">

**Note:** This is the end of the current demo guide instructions.

</div>
