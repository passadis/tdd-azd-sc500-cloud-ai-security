# SC-500 cloud and AI security lab (azd)

[![Open in GitHub Codespaces](https://img.shields.io/badge/Open%20in-GitHub%20Codespaces-blue?logo=github)](https://codespaces.new/passadis/tdd-azd-sc500-cloud-ai-security)
[![Azure Developer CLI](https://img.shields.io/badge/Azure%20Developer%20CLI-ready-orange?logo=microsoft-azure)](https://learn.microsoft.com/azure/developer/azure-developer-cli/overview)

A presenter-led demonstration environment for **SC-500: Implement end-to-end security controls for cloud and AI workloads**. One `azd up` deploys a fictional company's AI-assisted support app together with the identity, network, data, AI gateway and monitoring controls that protect it. You then use it across eight three-hour sessions to show how a security engineer protects and investigates a real workload.

The scenario is fictional: Contoso's service desk uses the *Contoso Support Copilot* to discuss synthetic employee incidents. Every support case is synthetic. Never enter real personal data.

- [Presenter manual](docs/PRESENTER-MANUAL.md): the story and demonstrations, session by session.
- [Operations guide](docs/OPERATIONS-GUIDE.md): every service, how to reach it, and the exact commands with expected results.
- [Demo guide](demoguide/demoguide.md): a condensed walkthrough for the Trainer Demo Deploy catalog.
- [Security notes](docs/SECURITY-NOTES.md): scanner results, deliberate trade-offs and the tenant footprint.

## Architecture

![SC-500 lab architecture](demoguide/images/architecture.png)

The diagram is generated from [docs/architecture/architecture.py](docs/architecture/architecture.py). The same flow as text:
```mermaid
flowchart LR
    P[Presenter browser] -->|HTTPS + Entra sign-in| APP[App Service: Contoso Support Copilot]
    APP -->|Managed identity token, VNet integration| APIM[API Management: internal AI gateway]
    APIM -->|Its own managed identity, private endpoint| AI[Azure OpenAI gpt-4.1-mini]
    B[Azure Bastion] -->|SSH| VM[Lab VM: analyst workstation]
    VM -->|Private DNS| PE[Private endpoints]
    PE --> KV[Key Vault] & ST[Storage] & SQL[Azure SQL]
    VM & APP --> NAT[NAT Gateway: explicit egress]
    KV & ST & SQL & AI & APIM & APP -. diagnostics .-> LOG[Log Analytics + Microsoft Sentinel]
```

The app is the only internet-facing component, and App Service authentication allows only the presenter to use it. The app calls an **internal** API Management gateway that accepts only tokens issued to the app's managed identity with the `Gateway.Invoke` app role. The gateway then calls Azure OpenAI with **its own** identity. Key Vault, Storage, SQL and Azure OpenAI have public network access disabled and are reachable only through private endpoints. No keys, connection strings or client secrets are used anywhere.

## What gets deployed

| Area | Resources |
| --- | --- |
| Application | App Service plan (S1 Linux), web app (Python 3.12, FastAPI), user-assigned managed identity, App Service authentication with a federated credential (no client secret) |
| AI | Azure OpenAI account with a `gpt-4.1-mini` deployment (`DataZoneStandard` by default), API Management Developer in internal VNet mode with an Entra-validating policy |
| Data | Key Vault (RBAC, 7-day soft delete, `demo-canary` trap secret), Storage account (no shared keys), Azure SQL Basic (Entra-only, audited) |
| Network | VNet with five subnets, four private endpoints and private DNS zones, two NSGs, NAT Gateway, Azure Bastion Basic |
| Compute | Ubuntu 22.04 VM (Standard_B2s, Trusted Launch) with Azure CLI and `sqlcmd`, and a deliberately powerless system-assigned identity |
| Monitoring | Log Analytics with Microsoft Sentinel, Application Insights (Entra-only ingestion), diagnostic settings on every service |
| Microsoft Entra | Two single-tenant app registrations for this environment: the sign-in app and the gateway API. Both are deleted by `azd down`. |

## SC-500 coverage

| Exam area | Weight | Sessions | Demonstrated with |
| --- | --- | --- | --- |
| Manage identity, access and governance | 20–25% | 1, 2, 6 | App registrations, managed identities, federated credentials, app roles, Azure RBAC, Key Vault, Azure Policy and Defender for Cloud views |
| Secure storage, databases and networking | 25–30% | 2, 3 | Private endpoints and DNS, NSGs, NAT, storage without keys, Entra-only and audited SQL |
| Secure compute | 20–25% | 4, 5 | Bastion, Trusted Launch, App Service hardening, AI gateway in API Management, data-zone model deployment |
| Manage and monitor security posture | 20–25% | 6, 7, 8 | Sentinel analytic rules and incidents from real events, KQL, Application Insights |

Security Copilot, Purview, Defender plans, Azure Firewall, VPN, Virtual WAN, AKS and WAF aren't deployed; the presenter manual treats them as discussion topics.

## Prerequisites

**Tools.** Use the included dev container or GitHub Codespaces, or install:

- [Azure Developer CLI](https://learn.microsoft.com/azure/developer/azure-developer-cli/install-azd) (`azd`), tested with 1.36
- [Azure CLI](https://learn.microsoft.com/cli/azure/install-azure-cli) (`az`); the hooks use it for Microsoft Graph and pre-checks
- [PowerShell 7.4 or later](https://learn.microsoft.com/powershell/scripting/install/installing-powershell) (`pwsh`) on Windows, macOS or Linux
- An OpenSSH client (`ssh-keygen`), included in Windows 10/11, macOS and most Linux distributions
- Git, and optionally Python 3.12 to run the tests

**Azure.**

- A subscription in which you have **Owner**, or **Contributor** plus **User Access Administrator**. The deployment creates role assignments.
- Quota for **10 units of `gpt-4.1-mini`** of the selected deployment type in the chosen region, and permission to create Azure SQL servers there. The pre-checks verify both before anything is deployed.

**Microsoft Entra ID.**

- Your account must be allowed to **register applications** (the default user setting, or the Application Developer role).
- The first sign-in asks for consent to *Sign you in and read your profile* (`User.Read`). If your tenant blocks user consent, an administrator must grant it for the `sc500-signin-…` app.
- Use a test or demo tenant where you are allowed to show identity configuration.

## Deploy

```bash
azd init -t passadis/tdd-azd-sc500-cloud-ai-security
cd tdd-azd-sc500-cloud-ai-security   # if azd init created a new folder

azd auth login
az login          # same account and tenant; add --tenant <tenant-id> if you have several

azd up
```

`azd init` asks for an environment name (for example, `sc500-demo`). The resource group is `rg-<environment name>`.

`azd up` runs the following steps. It takes **about 35–45 minutes**, mostly for API Management.

| Step | What happens |
| --- | --- |
| `preprovision` hook | Confirms Azure CLI is signed in as a user in the subscription's tenant. Asks for the subscription and region if they aren't set yet. Checks model quota, Azure SQL availability and VM capacity in that region and stops early with a clear message if something is missing. Records you as the presenter, generates an SSH key pair under `.azure/<env>/` and creates the two Entra app registrations. |
| Provision | Deploys `infra/main.bicep` at subscription scope. |
| `postprovision` hook | Adds the App Service callback and a managed-identity federated credential to the sign-in app, and assigns `Gateway.Invoke` to the app's managed identity. |
| Deploy | Packages `src/` and deploys it to App Service, which builds it with Oryx. |
| `postdeploy` hook | Runs `scripts/verify.ps1` and prints the app URL, VM access details and next steps. A failed check is reported but doesn't fail `azd up`. |

### Region and data zone

The region list is limited to regions that offer `gpt-4.1-mini` (version 2025-04-14) as a **DataZoneStandard** deployment:

| Data zone | Regions |
| --- | --- |
| EU | `swedencentral` (default), `francecentral`, `germanywestcentral`, `italynorth`, `polandcentral`, `spaincentral`, `westeurope` |
| US | `eastus`, `eastus2`, `westus`, `westus3`, `northcentralus`, `southcentralus`, `centralus` |

With `DataZoneStandard`, prompts and completions are processed within the data zone of the region, which isn't necessarily the region itself. To use **global** processing instead, for example when data-zone quota isn't available, run this before `azd up`:

```bash
azd env set AI_DEPLOYMENT_TYPE GlobalStandard
```

Some subscription types can't create Azure SQL servers in every region. The pre-checks detect this. To choose another region, run `azd env set AZURE_LOCATION <region>` and re-run `azd up`.

### Optional settings

Set these with `azd env set <NAME> <value>` before `azd up`:

| Setting | Default | Purpose |
| --- | --- | --- |
| `AZURE_LOCATION` | prompted | One of the regions above |
| `AI_DEPLOYMENT_TYPE` | `DataZoneStandard` | `DataZoneStandard` or `GlobalStandard` |
| `AI_MODEL_CAPACITY` | `10` | Model capacity in thousands of tokens per minute |
| `PRESENTER_OBJECT_ID`, `PRESENTER_UPN` | signed-in user | Make another user the presenter. Set both. |
| `APIM_PUBLISHER_EMAIL` | your email or UPN | API Management publisher contact |
| `SSH_PUBLIC_KEY` | generated | Use your own OpenSSH public key instead of the generated one |
| `ENABLE_SQL_DEFENDER` | `false` | Microsoft Defender for SQL on the lab server only (billed per server) |
| `ENABLE_ENCRYPTION_AT_HOST` | `false` | VM encryption at host. Register the `Microsoft.Compute/EncryptionAtHost` feature first. |

## After deployment

1. **Sign in** at the app URL printed at the end (`azd env get-value APP_URL`) with the presenter account. Entra changes can take a few minutes to apply; if sign-in fails right away, wait and try again. A second account is refused with HTTP 403.
2. **Ask a question** about case SC-1001. A response confirms the full path: App Service, then API Management, then Azure OpenAI.
3. **Deploy the Sentinel rules** about 15 minutes later, once the first Key Vault audit event, generated by the verification, has been ingested:

   ```bash
   pwsh ./scripts/deploy-sentinel-rules.ps1
   ```

4. **Re-run the checks** before each session: `pwsh ./scripts/verify.ps1`.
5. **Open the VM** from the portal: VM, then **Connect**, then **Bastion**. Use username `labuser`, authentication type **SSH Private Key from Local File**, and the private key at `azd env get-value SSH_PRIVATE_KEY_PATH`. Don't use the `.pub` file.

All resource names are in `azd env get-values`. The [operations guide](docs/OPERATIONS-GUIDE.md) refers to them by those names, for example `<VAULT_NAME>`.

## Optional: Key Vault purge protection

Purge protection is **not** enabled by the template, so `azd down --purge` can remove everything. Enabling it is recommended for production vaults and makes a good Session 2 discussion point. You can enable it after deployment:

```bash
az keyvault update --name "$(azd env get-value VAULT_NAME)" --enable-purge-protection true
```

> [!IMPORTANT]
> Purge protection **can't be disabled** once enabled. After you enable it, `azd down` can't purge the vault: it stays soft-deleted for the 7-day retention period, and no one can permanently delete it. A soft-deleted vault isn't billed. The next `azd up` uses a new name suffix, so the retained vault doesn't block a redeployment.

## Cost and cleanup

Approximate fixed **retail** cost while the lab runs, based on Sweden Central list prices. Your prices and agreement discounts can differ.

| Resource | Approximate cost per day |
| --- | --- |
| Azure Bastion Basic | $4.56 |
| App Service S1 | $2.28 |
| API Management Developer | $1.58 |
| Lab VM Standard_B2s | $1.04 |
| NAT Gateway and two public IPs | $1.32 |
| Azure SQL Basic | $0.16 |
| **Fixed subtotal** | **about $11 per day** |

Usage-based charges come on top: model tokens, Log Analytics and Sentinel ingestion, private endpoints, storage, data transfer and disks. Expect **about $12–15 per day** for normal demonstration use. Deallocating the VM saves only its compute cost.

Remove everything when you're done:

```bash
azd down --purge --force
```

This deletes the resource group and purges the soft-deleted Key Vault, Azure OpenAI and API Management instances. Purging also releases the model quota, which a soft-deleted Azure OpenAI account keeps holding. The `postdown` hook then deletes both app registrations, removes them from the Entra recycle bin and clears their IDs, so the next `azd up` starts clean.

## Troubleshooting

| Symptom | Cause and fix |
| --- | --- |
| `Azure CLI isn't signed in` or a tenant mismatch | Run `az login --tenant <tenant-id>` with the same account as `azd auth login`. |
| Pre-check: model quota | Choose another region, lower `AI_MODEL_CAPACITY`, purge soft-deleted AI resources (`azd down --purge`), or request quota. |
| Pre-check: Azure SQL restricted | Your subscription can't create SQL servers in that region. Run `azd env set AZURE_LOCATION <region>`. |
| `Couldn't create app registration` | Your account can't register applications in this tenant. Ask an administrator for the Application Developer role. |
| Sign-in shows a consent or approval prompt | Consent to `User.Read`, or ask an administrator to grant consent for the `sc500-signin-…` app. |
| Sign-in fails right after deployment | Entra and App Service authentication changes take a few minutes. Wait, then retry in a private window. |
| The app shows `The AI gateway rejected the request (HTTP 401)` | The role assignment is still propagating. Wait five minutes and restart the app: `az webapp restart -g <rg> -n <app>`. |
| `deploy-sentinel-rules.ps1` finds no events | Run `pwsh ./scripts/verify.ps1` to generate one, then wait 10–15 minutes. |
| Redeploy fails with a name conflict after a manual deletion | Clear the suffix to get new names: `azd env set RESOURCE_SUFFIX ""`, then run `azd up` again. |

## Repository structure

```text
├── azure.yaml                 azd project: one App Service service and four hooks
├── infra/
│   ├── main.bicep             subscription-scope entry point
│   ├── main.parameters.json   maps azd environment values to parameters
│   ├── modules/               network, data, AI gateway, app, compute, monitoring
│   ├── sentinel-rules.bicep   analytic rules, deployed after the first audit event
│   └── hooks/                 preprovision, postprovision, postdeploy, postdown (PowerShell 7)
├── scripts/                   verify.ps1, deploy-sentinel-rules.ps1, shared helpers
├── src/                       Contoso Support Copilot (FastAPI)
├── tests/                     unit tests (no Azure access needed)
├── docs/                      presenter manual, operations guide, security notes, architecture diagram source
├── demoguide/                 catalog demo guide and screenshots
└── prereqs.md                 prerequisites summary for the catalog
```

## Run the tests locally

```bash
python -m venv .venv
# Windows: .venv\Scripts\Activate.ps1   macOS/Linux: source .venv/bin/activate
pip install -r requirements-dev.txt
python -m pytest -q
```

To run the app against an Azure OpenAI deployment you can reach, copy `src/.env.sample` to `src/.env`, fill in the values, and from `src/` run `uvicorn main:app --env-file .env`. The app has no authentication of its own; in Azure, App Service authentication protects it.

## License

[MIT](LICENSE)
