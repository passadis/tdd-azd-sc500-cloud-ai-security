# SC-500 cloud and AI security lab

[![Open in GitHub Codespaces](https://img.shields.io/badge/Open%20in-GitHub%20Codespaces-blue?logo=github)](https://codespaces.new/passadis/tdd-azd-sc500-cloud-ai-security)
[![Azure Developer CLI](https://img.shields.io/badge/Azure%20Developer%20CLI-ready-orange?logo=microsoft-azure)](https://learn.microsoft.com/azure/developer/azure-developer-cli/overview)

A presenter-led demonstration environment for **SC-500: Implement end-to-end security controls for cloud and AI workloads**. It deploys a fictional company's AI-assisted support app together with the identity, network, data, AI gateway and monitoring controls that protect it. Trainers use it to show how a security engineer secures and investigates a real workload.

💪 This template scenario is part of the larger **[Microsoft Trainer Demo Deploy Catalog](https://aka.ms/trainer-demo-deploy)**.

The scenario is fictional: Contoso's service desk uses the *Contoso Support Copilot* to discuss synthetic employee incidents. Every support case is synthetic. Never enter real personal data.

## 📋 What You'll Deploy

| Area | Resources |
| --- | --- |
| Application | 1 App Service plan (P0v3 Linux), 1 web app (Python 3.12, FastAPI), 1 user-assigned managed identity, App Service authentication with a federated credential (no client secret) |
| AI | 1 Azure OpenAI account with a `gpt-4.1-mini` deployment (`DataZoneStandard` by default), 1 API Management Developer instance in internal VNet mode with an Entra-validating policy |
| Data | 1 Key Vault (RBAC, 7-day soft delete, `demo-canary` trap secret), 1 Storage account (no shared keys), 1 Azure SQL server with a Basic database (Entra-only, audited) |
| Network | 1 VNet with 5 subnets, 4 private endpoints with private DNS zones, 2 NSGs, 1 NAT Gateway, 1 Azure Bastion (Basic) |
| Compute | 1 Ubuntu 22.04 VM (Standard_D2als_v6 by default, Trusted Launch, NVMe) with Azure CLI and `sqlcmd`, and a deliberately powerless system-assigned identity |
| Monitoring | 1 Log Analytics workspace with Microsoft Sentinel, 1 Application Insights (Entra-only ingestion), diagnostic settings on every service |
| Microsoft Entra ID | 2 single-tenant app registrations for this environment (sign-in app and gateway API), created by the hooks and deleted by `azd down` |

**Estimated cost: about $14/day** while running (retail, Sweden Central). See [Cost Management](#-cost-management).

## 🏗️ Architecture

![SC-500 lab architecture](https://raw.githubusercontent.com/passadis/tdd-azd-sc500-cloud-ai-security/main/demoguide/images/architecture.png)

The presenter signs in to the app, the only internet-facing component; App Service authentication allows only the presenter. The app calls an **internal** API Management gateway, which accepts only tokens issued to the app's managed identity with the `Gateway.Invoke` app role. The gateway then calls Azure OpenAI with **its own** managed identity. Key Vault, Storage, SQL and Azure OpenAI have public network access disabled and are reachable only through private endpoints. No keys, connection strings or client secrets are used anywhere, and every service sends its logs to one Sentinel-enabled workspace.

## ⏰ Deployment Time

Approximately **40 minutes**. API Management Developer in a virtual network accounts for about 30 of them.

## ⬇️ Prerequisites

**Tools.** Use the included dev container or GitHub Codespaces, or install the [Azure Developer CLI](https://learn.microsoft.com/azure/developer/azure-developer-cli/install-azd) and the tools listed in [prereqs.md](https://github.com/passadis/tdd-azd-sc500-cloud-ai-security/blob/main/prereqs.md): Azure CLI, PowerShell 7.4 or later, and an OpenSSH client (`ssh-keygen`).

**Azure permissions and quota.**

- **Owner**, or **Contributor** plus **User Access Administrator**, on the subscription. The deployment creates role assignments.
- Quota for **10 units of `gpt-4.1-mini`** of the selected deployment type in the chosen region, and permission to create Azure SQL servers there. The pre-checks verify both before anything is deployed.
- 2 free vCPUs of the lab VM family (**Dalsv6** by default) and of the total regional vCPU quota.

**Microsoft Entra ID.**

- Your account must be allowed to **register applications** (the default user setting, or the Application Developer role).
- The first sign-in asks for consent to *Sign you in and read your profile* (`User.Read`). If your tenant blocks user consent, an administrator must grant it for the `sc500-signin-…` app.
- Use a demo or test tenant where you are allowed to show identity configuration. A second test account is useful to show a refused sign-in.

**Supported regions.** The region list is limited to regions that offer `gpt-4.1-mini` (version 2025-04-14) as a **DataZoneStandard** deployment:

| Data zone | Regions |
| --- | --- |
| EU | `swedencentral` (default), `francecentral`, `germanywestcentral`, `italynorth`, `polandcentral`, `spaincentral`, `westeurope` |
| US | `eastus`, `eastus2`, `westus`, `westus3`, `northcentralus`, `southcentralus`, `centralus` |

With `DataZoneStandard`, prompts and completions are processed within the data zone of the region, not necessarily in the region itself.

**Recommended regions.** Some subscription types can't create Azure SQL servers in popular regions. In two of the author's test subscriptions, `westeurope` and `germanywestcentral` were restricted, while **`swedencentral`** (default), `francecentral` and `spaincentral` (EU), and `westus3` and `centralus` (US) passed every check in at least one of them. You don't need to guess: if the chosen region fails a pre-check, the `preprovision` hook tests the other supported regions for **your** subscription and lists up to three that pass. Nothing is deployed until the checks pass.

## 🚀 Deploy in 3 Steps

Sign in to both CLIs with the same account and tenant first: `azd auth login`, then `az login` (add `--tenant <tenant-id>` if you have several). The hooks use Azure CLI for Microsoft Graph and the pre-checks.

1. Initialize the template in an empty folder. azd asks for an environment name, for example `sc500-demo`; the resource group is `rg-<environment name>`.

   ```bash
   azd init -t passadis/tdd-azd-sc500-cloud-ai-security
   ```

2. Deploy. azd asks for the subscription and region, then the App Service plan: press Enter to keep the preselected `P0v3`. Legacy Basic and Standard plans have been observed to fail.

   ```bash
   azd up
   ```

3. Remove everything when you're done, including the two app registrations:

   ```bash
   azd down --purge --force
   ```

### Optional settings

Set these with `azd env set <NAME> <value>` before `azd up`:

| Setting | Default | Purpose |
| --- | --- | --- |
| `AZURE_LOCATION` | prompted | One of the supported regions |
| `AI_DEPLOYMENT_TYPE` | `DataZoneStandard` | `DataZoneStandard` or `GlobalStandard` (global processing, for example when data-zone quota isn't available) |
| `AI_MODEL_CAPACITY` | `10` | Model capacity in thousands of tokens per minute |
| `APP_SERVICE_SKU` | prompted, `P0v3` preselected | App Service plan size: `P0v3`, `P1v3`, `B1`, `B2`, `B3`, `S1`, `S2` or `S3`. The first `azd up` asks for it; press Enter to keep `P0v3`. Keep a Premium v3 size: creating the legacy Basic (`B*`) and Standard (`S*`) plans has been observed to fail with *No available instances to satisfy this request*, and `P0v3` costs less than `S1`. Setting it beforehand skips the prompt. |
| `VM_SIZE` | `Standard_D2als_v6` | Lab VM size: `Standard_D2als_v6`, `Standard_D2as_v6`, `Standard_D2s_v6`, `Standard_D2als_v7`, `Standard_D2as_v7`, `Standard_D2as_v5`, `Standard_D2s_v5`, `Standard_B2as_v2` or `Standard_B2s_v2`. Change it if the default isn't available or has no quota in your region. |
| `PRESENTER_OBJECT_ID`, `PRESENTER_UPN` | signed-in user | Make another user the presenter. Set both. |
| `APIM_PUBLISHER_EMAIL` | your email or UPN | API Management publisher contact |
| `SSH_PUBLIC_KEY` | generated | Use your own OpenSSH public key instead of the generated one |
| `ENABLE_SQL_DEFENDER` | `false` | Microsoft Defender for SQL on the lab server only (billed per server) |
| `ENABLE_ENCRYPTION_AT_HOST` | `false` | VM encryption at host. Register the `Microsoft.Compute/EncryptionAtHost` feature first. |

## 🔧 What's Automatically Configured

| Step | What happens |
| --- | --- |
| `preprovision` hook | Confirms Azure CLI is signed in as a user in the subscription's tenant. Asks for the subscription, region and App Service plan (`P0v3` preselected) if they aren't set yet. Checks model quota, Azure SQL availability and VM capacity, and stops early with a clear message if something is missing. Records you as the presenter, generates an SSH key pair under `.azure/<env>/` and creates the two Entra app registrations. |
| Provision | Deploys `infra/main.bicep` at subscription scope, which creates the resource group and calls `infra/resources.bicep`. |
| `postprovision` hook | Adds the App Service callback and a managed-identity federated credential to the sign-in app, and assigns `Gateway.Invoke` to the app's managed identity. |
| Deploy | Packages `src/` and deploys it to App Service, which builds it with Oryx. |
| `postdeploy` hook | Runs `scripts/verify.ps1` and prints the app URL, VM access details and next steps. A failed check is reported but doesn't fail `azd up`. |
| `postdown` hook | Deletes both app registrations, removes them from the Entra recycle bin and clears their IDs, so the next `azd up` starts clean. |

## ✅ Verify Deployment

1. Check the automated verification at the end of `azd up`. It confirms sign-in enforcement, private DNS from the VM, NAT egress, gateway rejection and a real Key Vault **403**. Re-run it any time with `pwsh ./scripts/verify.ps1`.
2. In the Azure portal, open the resource group `rg-<environment name>`. All resources carry the `azd-env-name` tag. All output values are in `azd env get-values`.
3. Open the app URL (`azd env get-value APP_URL`) and sign in as the presenter. Three synthetic cases appear. Entra changes can take a few minutes to apply; if sign-in fails right away, wait and retry. A second account is refused with **403**.
4. Select case SC-1001 and ask *"What evidence should I collect first?"*. An answer confirms the full path: App Service, then API Management, then Azure OpenAI.
5. About 15 minutes after deployment, deploy the Sentinel analytic rules with `pwsh ./scripts/deploy-sentinel-rules.ps1`. They need the first Key Vault audit event, which the verification generates, to have been ingested. Then run `pwsh ./scripts/verify.ps1` again to create a new denied read; the incident *SC-500 lab: denied Key Vault data-plane access* appears in Sentinel within 5–15 minutes.
6. To open the VM, go to the VM in the portal, then **Connect**, then **Bastion**. Use username `labuser`, authentication type **SSH Private Key from Local File**, and the private key at `azd env get-value SSH_PRIVATE_KEY_PATH` (not the `.pub` file).

## 🎓 What You'll Demonstrate

Aligned with **SC-500** (and relevant to AZ-500):

| Exam area | Weight | What you show |
| --- | --- | --- |
| Manage identity, access and governance | 20–25% | Secretless sign-in with a federated credential, app roles and *Assignment required*, managed identities, Azure RBAC, Key Vault, Azure Policy and Defender for Cloud views |
| Secure storage, databases and networking | 25–30% | Private endpoints and private DNS ("network before RBAC"), NSGs, NAT egress, storage without keys, Entra-only and audited SQL |
| Secure compute | 20–25% | Bastion instead of public SSH, Trusted Launch, App Service hardening, an AI gateway in API Management, data-zone model deployment |
| Manage and monitor security posture | 20–25% | Sentinel analytic rules and incidents from real events, KQL investigation, Application Insights, scanner triage |

Talking points worth emphasizing:

- **Network before RBAC.** You're the vault's Secrets Officer, but your laptop still can't read it, because the request never reaches RBAC evaluation.
- **Owner isn't data access.** Subscription Owner can't list blobs or log in to SQL; data planes need their own roles.
- **Three layers on the AI path.** The app needs a token for the gateway's audience, the right caller identity and the `Gateway.Invoke` role; the gateway then uses a separate identity for the model.
- **Detection from real events.** The VM's powerless identity produces genuine 403s that flow through diagnostic settings into Sentinel incidents.

Security Copilot, Purview, Defender plans, Azure Firewall, VPN, Virtual WAN, AKS and WAF aren't deployed; the presenter manual treats them as discussion topics.

## 📚 Demo Guide

- [Demo guide](https://github.com/passadis/tdd-azd-sc500-cloud-ai-security/blob/main/demoguide/demoguide.md): a 60-minute walkthrough with screenshots. Complete guide available.
- [Presenter manual](https://github.com/passadis/tdd-azd-sc500-cloud-ai-security/blob/main/docs/PRESENTER-MANUAL.md): eight three-hour sessions, session by session.
- [Operations guide](https://github.com/passadis/tdd-azd-sc500-cloud-ai-security/blob/main/docs/OPERATIONS-GUIDE.md): every service, how to reach it, and the exact commands with expected results.
- [Security notes](https://github.com/passadis/tdd-azd-sc500-cloud-ai-security/blob/main/docs/SECURITY-NOTES.md): scanner results, deliberate trade-offs and the tenant footprint.

## 🐛 Troubleshooting

| Symptom | Cause and fix |
| --- | --- |
| `Azure CLI isn't signed in` or a tenant mismatch | Run `az login --tenant <tenant-id>` with the same account as `azd auth login`. |
| Pre-check: model quota | Choose another region, lower `AI_MODEL_CAPACITY`, purge soft-deleted AI resources (`azd down --purge`), or request quota. |
| Pre-check: Azure SQL restricted, or other region checks fail | Your subscription can't use that region for this lab. The hook prints up to three regions that pass every check for your subscription; run `azd env set AZURE_LOCATION <region>` with one of them, then `azd up`. |
| Pre-check: resource group already exists in another region | A previous `azd up` created `rg-<env>` in a different region, and a resource group can't move. Switch back to that region, run `azd down --purge --force` first, or create a new environment with `azd env new <name>`. |
| Pre-check: VM size unavailable or vCPU quota | Pick another current-generation size, for example `azd env set VM_SIZE Standard_D2as_v6` (or `Standard_D2as_v5`), then `azd up`. The hook checks the size's own quota family and the total regional vCPU quota. |
| App Service plan fails with *No available instances to satisfy this request* | Azure has no free capacity for that size in the region right now. This has been observed mostly with the legacy Basic and Standard plans. Either run `azd up` again later (capacity often returns within an hour), or switch size and re-run: `azd env set APP_SERVICE_SKU P0v3` (or `P1v3` if P0v3 is the size that failed), then `azd up`. The rest of the deployment is kept, so the re-run is much faster. |
| `Couldn't create app registration` | Your account can't register applications in this tenant. Ask an administrator for the Application Developer role. |
| Sign-in shows a consent or approval prompt | Consent to `User.Read`, or ask an administrator to grant consent for the `sc500-signin-…` app. |
| Sign-in fails right after deployment | Entra and App Service authentication changes take a few minutes. Wait, then retry in a private window. |
| The app shows `The AI gateway rejected the request (HTTP 401)` | The role assignment is still propagating. Wait five minutes and restart the app: `az webapp restart -g <rg> -n <app>`. |
| `deploy-sentinel-rules.ps1` finds no events | Run `pwsh ./scripts/verify.ps1` to generate one, then wait 10–15 minutes. |
| Redeploy fails with a name conflict after a manual deletion | Clear the suffix to get new names: `azd env set RESOURCE_SUFFIX ""`, then run `azd up` again. |

Logs: deployment errors are under the resource group's **Deployments** blade. App logs are in Log Analytics (`AppServiceConsoleLogs`, `AppServiceHTTPLogs`) and Application Insights. Hook output is printed in the `azd up` console.

## 💰 Cost Management

Approximate fixed **retail** cost while the lab runs, based on Sweden Central list prices. Your prices and agreement discounts can differ.

| Resource | SKU | Approximate cost per day |
| --- | --- | --- |
| Azure Bastion | Basic | $4.56 |
| App Service | P0v3 (Linux) | $2.14 |
| API Management | Developer | $1.58 |
| NAT Gateway and two public IPs | Standard | $1.32 |
| Lab VM | Standard_D2als_v6 | $2.06 |
| Azure SQL | Basic | $0.16 |
| **Fixed subtotal** | | **about $12 per day** |

Usage-based charges come on top: model tokens, Log Analytics and Sentinel ingestion, private endpoints, storage, data transfer and disks. Expect **about $13–16 per day** for normal demonstration use.

Cost-saving tips:

- Run `azd down --purge --force` as soon as the class ends. This also purges the soft-deleted Key Vault, Azure OpenAI and API Management instances; purging releases the model quota, which a soft-deleted Azure OpenAI account keeps holding.
- Deallocating the VM between sessions saves only its compute cost; Bastion, API Management, the App Service plan and NAT keep billing.

> [!IMPORTANT]
> This template is built for training demos. It uses single-instance, non-zone-redundant SKUs, a public App Service front end protected by Entra sign-in, and Key Vault without purge protection so that `azd down` can clean up. Review the [security notes](https://github.com/passadis/tdd-azd-sc500-cloud-ai-security/blob/main/docs/SECURITY-NOTES.md) and harden availability, network exposure and data protection before any production use.

### Optional: Key Vault purge protection

Purge protection is a good Session 2 discussion point and recommended for production vaults. You can enable it after deployment:

```bash
az keyvault update --name "$(azd env get-value VAULT_NAME)" --enable-purge-protection true
```

> [!WARNING]
> Purge protection **can't be disabled** once enabled. After you enable it, `azd down` can't purge the vault: it stays soft-deleted for the 7-day retention period, and no one can permanently delete it. A soft-deleted vault isn't billed. The next `azd up` uses a new name suffix, so the retained vault doesn't block a redeployment.

## 📖 Additional Resources

- [SC-500T00 course](https://learn.microsoft.com/training/courses/sc-500t00) and [exam study guide](https://learn.microsoft.com/credentials/certifications/resources/study-guides/sc-500)
- [API Management in an internal virtual network](https://learn.microsoft.com/azure/api-management/api-management-using-with-internal-vnet)
- [App Service authentication with Microsoft Entra ID](https://learn.microsoft.com/azure/app-service/configure-authentication-provider-aad)
- [Azure OpenAI deployment types and data zones](https://learn.microsoft.com/azure/ai-foundry/foundry-models/concepts/deployment-types)

### Repository structure

```text
├── azure.yaml                 azd project: one App Service service and four hooks
├── infra/
│   ├── main.bicep             subscription scope: resource group, tags, calls resources.bicep
│   ├── resources.bicep        resource group scope: all lab resources
│   ├── abbreviations.json     resource name prefixes
│   ├── main.parameters.json   maps azd environment values to parameters
│   ├── modules/               network, data, AI gateway, app, compute, monitoring
│   ├── sentinel-rules.bicep   analytic rules, deployed after the first audit event
│   └── hooks/                 preprovision, postprovision, postdeploy, postdown (PowerShell 7)
├── scripts/                   verify.ps1, deploy-sentinel-rules.ps1, shared helpers
├── src/                       Contoso Support Copilot (FastAPI)
├── tests/                     unit tests (no Azure access needed)
├── docs/                      presenter manual, operations guide, security notes, architecture diagram source
├── demoguide/                 catalog demo guide and screenshots
├── prereqs.md                 tool prerequisites shown in the catalog
└── CONTRIBUTING.md            how to change and test this template
```

### Run the tests locally

```bash
python -m venv .venv
# Windows: .venv\Scripts\Activate.ps1   macOS/Linux: source .venv/bin/activate
pip install -r requirements-dev.txt
python -m pytest -q
```

To run the app against an Azure OpenAI deployment you can reach, copy `src/.env.sample` to `src/.env`, fill in the values, and from `src/` run `uvicorn main:app --env-file .env`. The app has no authentication of its own; in Azure, App Service authentication protects it.

## 💭 Feedback and Contributing

Issues and pull requests are welcome; see [CONTRIBUTING.md](https://github.com/passadis/tdd-azd-sc500-cloud-ai-security/blob/main/CONTRIBUTING.md). For other scenarios, browse the [Trainer Demo Deploy catalog](https://aka.ms/trainer-demo-deploy).

Licensed under the [MIT License](https://github.com/passadis/tdd-azd-sc500-cloud-ai-security/blob/main/LICENSE).
