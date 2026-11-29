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

**Note:** Below demo steps should be used **as a guideline** for doing your own demos. The full eight-session walkthrough is in the [presenter manual](../docs/PRESENTER-MANUAL.md), and every command with its expected result is in the [operations guide](../docs/OPERATIONS-GUIDE.md).

</div>

---

### 1. What Resources are getting deployed

Contoso's service desk runs the fictional *Contoso Support Copilot*, an AI-assisted app for synthetic employee incidents. The scenario deploys the app together with the controls a security engineer puts around it, so you can show identity, network, data, AI and monitoring security on one realistic workload.

Find the actual names with `azd env get-values`. Most resources are named `<type>-sc500-<token>`.

- `rg-<env>` - resource group, tagged `azd-env-name`.
- `app-sc500-…`, `asp-sc500-…`, `id-sc500-…` - App Service app with Entra sign-in restricted to the presenter, its plan and its user-assigned managed identity.
- `apim-sc500-…` - API Management Developer in **internal** VNet mode: the AI gateway. Its policy accepts only the app identity holding the `Gateway.Invoke` role.
- `ai-sc500-…` - Azure OpenAI with a `gpt-4.1-mini` deployment (`DataZoneStandard` by default), key authentication disabled and private access only.
- `kv-sc500-…` - Key Vault (RBAC, private, `demo-canary` trap secret).
- `stsc500…` - Storage account (private, shared keys disabled).
- `sql-sc500-…` / `sqldb-sc500` - Azure SQL Basic, Entra-only and audited.
- `vnet-sc500-…`, `pe-*`, `privatelink.*`, `nsg-*`, `nat-sc500-…` - network, private endpoints and DNS, NSGs and NAT Gateway.
- `bas-sc500-…`, `vm-sc500-…` - Azure Bastion and a Linux analyst VM whose own identity deliberately has no permissions.
- `log-sc500-…` (with Microsoft Sentinel) and `appi-sc500-…` - monitoring.
- Microsoft Entra: `sc500-signin-<env>-<suffix>` and `sc500-gateway-api-<env>-<suffix>` app registrations, deleted by `azd down`.

Deployment takes about 35–45 minutes, mostly for API Management.

### 2. What can I demo from this scenario after deployment

Pre-demo checklist (about 10 minutes before you start):

- `pwsh ./scripts/verify.ps1` passes. It checks sign-in enforcement, private DNS, NAT egress, gateway rejection and a real Key Vault 403.
- Sign in to the app as the presenter, select case SC-1001 and get an answer.
- In a private window, a second account is refused.
- For the detection demo, Sentinel rules are deployed (`pwsh ./scripts/deploy-sentinel-rules.ps1`) and the VM is running.

Demo flow (technical, about 60 minutes; each step maps to a full session in the presenter manual):

1. **(8 min) Identity without secrets.** Open the sign-in app registration: no client secrets, one federated credential for the app's managed identity. Open the gateway API registration: the `Gateway.Invoke` app role, with *Assignment required* set to Yes. Sign in as the presenter, then show a second account refused with 403.
2. **(8 min) Network before RBAC.** From your laptop, `az keyvault secret list --vault-name <VAULT_NAME>` fails with *not an approved private link*, even for the vault's Secrets Officer. Compare `Resolve-DnsName` on the laptop with `dig` on the VM (through Bastion): public address versus private `10.222.2.x`.
3. **(8 min) Data access is not management access.** On the VM, the VM identity gets `403` from Key Vault and Storage, and `sqlcmd` with its managed identity fails to log in. Show that storage account keys are rejected because shared key access is disabled.
4. **(10 min) Secure the AI path.** Ask the Copilot about SC-1001. Show the APIM inbound policy (`validate-azure-ad-token`, audience, allowed client, required role, then `authentication-managed-identity`). On the VM, show the three refusals: no token (401), wrong caller (Entra refuses to issue the token) and bypassing the gateway (the model returns PermissionDenied).
5. **(8 min) Hardening.** VM with no public IP, Trusted Launch and Bastion; App Service with HTTPS only, TLS 1.2, FTP and basic publishing credentials disabled, and VNet integration with route-all through NAT.
6. **(10 min) Detect and investigate.** In Log Analytics, query the Key Vault audit events (`SecretGet`, `Forbidden`, caller IP `10.222.3.4`). In Sentinel, open the *denied Key Vault data-plane access* incident and walk through entities and timeline. Optionally, read the canary secret as the presenter to raise the **High** *canary secret was read* incident.
7. **(8 min) Posture and trade-offs.** Show the Checkov triage in the [security notes](../docs/SECURITY-NOTES.md): scanner misattribution, design exceptions (public app with Entra sign-in, Key Vault purge protection off for a disposable lab) and cost-gated options (Defender for SQL).

Live URL:

- `azd env get-value APP_URL` (sign-in required, presenter only)

Contingency playbook:

- Sign-in fails right after deployment:
  - Wait a few minutes for Entra changes, then retry in a private window. If a consent prompt is blocked, an administrator grants consent for the `sc500-signin-…` app.
- The Copilot returns *The AI gateway rejected the request (HTTP 401)*:
  - The role assignment is propagating. Wait five minutes, then `az webapp restart -g <AZURE_RESOURCE_GROUP> -n <APP_NAME>`.
- No Sentinel incident:
  - Confirm the rules exist (Sentinel, then **Analytics**), re-run `pwsh ./scripts/verify.ps1` to generate a new denied read, and allow 5–15 minutes for ingestion and the rule schedule.
- VM commands fail:
  - Start the VM (`az vm start -g <AZURE_RESOURCE_GROUP> -n <VM_NAME>`) and allow a few minutes for cloud-init to install Azure CLI and `sqlcmd` after the first boot.

Clean up after the demo:

- `azd down --purge --force` removes the resource group, purges soft-deleted resources and deletes the two app registrations.

[comment]: <> (Add portal screenshots to demoguide/images and reference them here after a test deployment.)
