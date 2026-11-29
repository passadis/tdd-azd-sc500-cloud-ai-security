# SC-500 lab operations guide

This is a companion to the [presenter manual](PRESENTER-MANUAL.md). The manual tells the story session by session. This guide explains what each lab service does, how to reach it, and which operations to run, with the expected result.

Where to run each operation:

- **Portal**: Azure portal or Microsoft Entra admin center on your laptop.
- **Laptop**: Azure CLI on your laptop. It is **outside** the private network.
- **VM**: a shell on the lab VM through Bastion. It is **inside** the private network.

Results marked *(verified)* were observed in the author's reference deployment of this design on 2026-11-26. Private IP addresses are examples; yours can differ. Unmarked results describe documented platform behaviour.

### Find your resource names

Every `<NAME>` placeholder in this guide is a value in your azd environment. From the template folder, run:

```bash
azd env get-values
```

For example, `<VAULT_NAME>` is `VAULT_NAME` and `<APP_URL>` is `APP_URL`. The Entra app registrations are named `sc500-signin-<env>-<suffix>` and `sc500-gateway-api-<env>-<suffix>`, where `<env>` is your azd environment name and `<suffix>` is `RESOURCE_SUFFIX`.

## 1. Access cheat sheet

| What | How |
| --- | --- |
| Support app | `<APP_URL>`. Sign in as the presenter (`PRESENTER_UPN`). |
| Lab VM shell | Portal → `<VM_NAME>` → **Connect** → **Bastion**. **Username `labuser`**. Authentication type **SSH Private Key from Local File**, then select the **private** key file at `SSH_PRIVATE_KEY_PATH` (`.azure/<env>/sc500-vm-key`, not the `.pub` file). |
| Signed-in CLI on the VM | `az login --use-device-code` and complete the code in your laptop browser. The presenter has the vault and SQL roles; the VM's own identity has none. |
| Logs | Portal → `<WORKSPACE_NAME>` → **Logs**. Ingestion lags 2–15 minutes. |
| Sentinel | Portal → Microsoft Sentinel → `<WORKSPACE_NAME>` (or the Defender portal if your tenant uses it). |

Notes:

- **Don't** choose *SSH Private Key from Azure Key Vault* in Bastion. That option needs *List Secrets* on a vault that stores the key, and the private key deliberately lives only on your laptop.
- The Basic Bastion SKU supports the browser session only. Native-client `az network bastion ssh` requires Standard.
- If Conditional Access blocks the device-code flow in your tenant, use only the VM-identity operations below. They need no sign-in.
- **The Key Vault, Storage and SQL data blades fail in the portal and laptop CLI.** This is expected. Section 3.2 explains why and turns it into a demonstration.

## 2. Service catalog

| Service | Resource | What it does in this lab | Sessions |
| --- | --- | --- | --- |
| Resource group | `<AZURE_RESOURCE_GROUP>` | Lifecycle, cost and RBAC boundary for every lab resource. | 1, 6 |
| Support app (App Service) | `<APP_NAME>`, plan `asp-…` | Hosts the fictional Contoso Support Copilot on the internet. | 4, 5 |
| App Service authentication | `authsettingsV2` on the app | Blocks everyone except the presenter before any app code runs. | 1, 4 |
| App identity (user-assigned) | `<APP_IDENTITY_NAME>` | The app's workload identity: signs in to Entra with no secret, calls the gateway and sends telemetry. | 1, 4, 5 |
| Sign-in app registration | Entra app `sc500-signin-<env>-<suffix>` | Defines the app to Entra; its federated credential replaces a client secret. | 1 |
| Gateway API registration | Entra app `sc500-gateway-api-<env>-<suffix>` | Defines the AI gateway as a protected API and its `Gateway.Invoke` app role. | 1, 5 |
| API Management | `<APIM_NAME>` | Internal AI gateway that checks who is calling before it forwards to the model. | 5 |
| Azure OpenAI | `<AI_NAME>`, deployment `support-assistant` | `gpt-4.1-mini` in the region's data zone (EU or US) by default, with keys disabled and private access only. | 5 |
| Key Vault | `<VAULT_NAME>` | Private, RBAC-only secret store with 7-day soft delete (purge protection is optional); holds the `demo-canary` trap secret. | 2, 7, 8 |
| Storage | `<STORAGE_NAME>`, container `synthetic-evidence` | Private blob store that accepts only Entra tokens (no account keys). | 2 |
| SQL | `<SQL_SERVER_NAME>` / `sqldb-…` | Private, Entra-only database whose logins are audited. | 2, 7 |
| Virtual network | `<VNET_NAME>` (`10.222.0.0/16`) | Private network for the app integration, VM, gateway and private endpoints. | 3 |
| Private endpoints and DNS | `pe-*`, `privatelink.*` zones | Give each data/AI service a private IP and make its normal name resolve to it inside the VNet. | 3 |
| NSGs | `nsg-…` (VM), `nsg-apim-…` | Subnet firewalls; the APIM NSG admits only the app and VM subnets. | 3 |
| NAT Gateway | `nat-…`, `pip-nat-…` | One predictable outbound IP for the VM and app; NAT translates but doesn't filter. | 3 |
| Bastion | `bas-…`, `pip-bas-…` | Browser SSH to the VM without exposing port 22. | 4 |
| Lab VM | `<VM_NAME>` | Analyst workstation *inside* the network: tests DNS and private access and generates audit events. | 3, 4, 7 |
| VM identity (system-assigned) | on the VM | Deliberately powerless identity whose attempts produce real denials. | 2, 5, 7 |
| Log Analytics | `<WORKSPACE_NAME>` | Central log store for every lab service (90-day retention). | 7, 8 |
| Microsoft Sentinel | on the workspace | SIEM; two lab rules turn vault events into incidents. | 7, 8 |
| Application Insights | `<INSIGHTS_NAME>` | Request traces and outcome logs from the app, with key-less ingestion. | 4, 7 |

## 3. Operations by service

### 3.1 Identity and access

| Operation | Where | How | Expected result |
| --- | --- | --- | --- |
| Allowed sign-in | Browser | Open the app and sign in as the presenter. | Three synthetic cases appear. |
| Refused sign-in | Browser (private window) | Sign in with a second test account. | Refused after sign-in (HTTP 403). Entra authenticated the user, but App Service authentication **authorized** only the presenter. |
| No secrets anywhere | Entra admin center | App registrations → `sc500-signin-<env>-<suffix>` → **Certificates & secrets**. | No client secrets. **Federated credentials** shows one entry whose subject is the `<APP_IDENTITY_NAME>` principal ID. |
| Protected API | Entra admin center | `sc500-gateway-api-<env>-<suffix>` → **App roles** and **Expose an API**. | `Gateway.Invoke` (Applications); identifier `api://<gateway-app-id>`. |
| Assignment required | Entra admin center | Enterprise applications → `sc500-gateway-api-<env>-<suffix>` → **Properties** / **Users and groups**. | *Assignment required = Yes*; only `<APP_IDENTITY_NAME>` is assigned. |
| Least privilege | Portal | `<APP_IDENTITY_NAME>` → **Azure role assignments**. | Only *Monitoring Metrics Publisher* on `appi-…`, with no model, vault or data roles. |
| Authorization log | Portal → Logs | `AppServiceAuthenticationLogs \| project TimeGenerated, StatusCode, Details, Message` | Populates after sign-ins. |

### 3.2 Key Vault: network before RBAC

| Operation | Where | How | Expected result |
| --- | --- | --- | --- |
| Configuration | Portal | Vault → **Networking**, **Access configuration**, **Properties**, **Access control (IAM)**. | Public access disabled, Azure RBAC, 7-day soft delete, purge protection off unless you enabled it. The presenter is *Key Vault Secrets Officer*. |
| Denied by network | Laptop | `az keyvault secret list --vault-name <VAULT_NAME>` (or open **Secrets** in the portal). | *(verified)* `Forbidden: Connection is not an approved private link…`. Your role is never evaluated. |
| Why | Laptop vs VM | Laptop: `Resolve-DnsName <VAULT_NAME>.vault.azure.net`. VM: `dig +short <VAULT_NAME>.vault.azure.net`. | *(verified)* The laptop resolves public addresses; the VM resolves `privatelink…` → a `10.222.2.x` private address. |
| Allowed by network and RBAC | VM (after `az login`) | `az keyvault secret list --vault-name <VAULT_NAME> -o table` | The `demo-canary` secret appears. |
| Denied by RBAC | VM | See **Recipe A** in section 4. | *(verified)* `403` → `SecretGet` / `Forbidden` audit event → **Medium** incident. |
| Canary trip | VM (after `az login`) | `az keyvault secret show --vault-name <VAULT_NAME> -n demo-canary --query "{name:name, expires:attributes.expires}"` | Succeeds; the query hides the value but still counts as a read. Within about 15 minutes, a **High** *canary secret was read* incident appears. |
| Optional: open the vault to your IP | Laptop | `az keyvault update -n <VAULT_NAME> --public-network-access Enabled --default-action Deny` then `az keyvault network-rule add -n <VAULT_NAME> --ip-address <your-ip>/32`. **Revert:** `network-rule remove` with the same IP, then `az keyvault update -n <VAULT_NAME> --public-network-access Disabled`. | The portal Secrets blade works from your laptop only. This temporarily weakens the design, so revert it in the same session. |

### 3.3 Storage: Owner is not data access

| Operation | Where | How | Expected result |
| --- | --- | --- | --- |
| Configuration | Portal | Storage → **Configuration**, **Networking**, **Data protection**. | Shared key access disabled, public blob access disabled, TLS 1.2, public network disabled, 7-day blob and container soft delete. |
| Denied identity | VM | See **Recipe C** in section 4. | *(verified)* `AuthorizationPermissionMismatch` (403). |
| Owner still denied | VM (after `az login`) | `az storage blob list --account-name <STORAGE_NAME> -c synthetic-evidence --auth-mode login -o table` | Fails because subscription *Owner* is management-plane only. |
| Grant data access | Laptop | `az role assignment create --assignee <your-object-id> --role "Storage Blob Data Contributor" --scope $(az storage account show -n <STORAGE_NAME> --query id -o tsv)/blobServices/default/containers/synthetic-evidence` | After 1–5 minutes, the previous command works. Upload a fictional file: `echo "Fictional evidence for SC-1001" > case.txt && az storage blob upload --account-name <STORAGE_NAME> -c synthetic-evidence -f case.txt --auth-mode login`. **Remove the role afterwards** with `az role assignment delete` and the same arguments. |
| Keys are useless | VM (after `az login`) | `az storage blob list --account-name <STORAGE_NAME> -c synthetic-evidence --auth-mode key` | Rejected with `KeyBasedAuthenticationNotPermitted`, because shared key access is disabled. |
| Evidence | Portal → Logs | `StorageBlobLogs \| project TimeGenerated, OperationName, StatusCode, StatusText, CallerIpAddress, AuthenticationType, RequesterObjectId` | *(verified)* Rows show the VM's `10.222.3.4`, `OAuth` and the denied caller's object ID. |

### 3.4 SQL: Entra-only and audited

`sqlcmd` is installed on the VM by cloud-init during provisioning. Allow a few minutes after the VM first starts.

| Operation | Where | How | Expected result |
| --- | --- | --- | --- |
| Configuration | Portal | SQL server → **Microsoft Entra ID**, **Networking**, **Auditing**, **Microsoft Defender for Cloud**. | Entra-only authentication with the presenter as admin, public access disabled, auditing to Log Analytics. Defender for SQL is off (opt-in `enableSqlDefender`). |
| Failed login | VM | `sqlcmd -S <SQL_SERVER_NAME>.database.windows.net -d <SQL_DATABASE_NAME> --authentication-method ActiveDirectoryManagedIdentity -Q "SELECT 1"` | *(verified)* `Login failed for user '<token-identified principal>'`. The VM identity has a valid token but no database user. |
| Successful login | VM (after `az login`) | Same command with `--authentication-method ActiveDirectoryAzCli -Q "SELECT SUSER_SNAME()"` | Returns the presenter UPN. Don't use `ActiveDirectoryDefault` on the VM; it picks the VM identity and fails *(verified)*. |
| Audit trail | Portal → Logs | `AzureDiagnostics \| where Category == "SQLSecurityAuditEvents" \| project TimeGenerated, action_name_s, succeeded_s, server_principal_name_s, client_ip_s \| order by TimeGenerated desc` | *(verified)* `DATABASE AUTHENTICATION FAILED`, `succeeded_s=false`, client `10.222.3.4`, about 2 minutes after the attempt. |

### 3.5 AI gateway and model

| Operation | Where | How | Expected result |
| --- | --- | --- | --- |
| Happy path | Browser | Select SC-1001 and ask *"What evidence should I collect first?"* | An answer through App Service → APIM → model. **Check this before the first session.** |
| Gateway policy | Portal | APIM → **APIs** → *Support OpenAI* → **All operations** → inbound policy. | `validate-azure-ad-token`: tenant, audience, the app identity as the only caller, and the `Gateway.Invoke` role. APIM then uses **its own** identity for the model. |
| Internal only | Portal | APIM → **Network**. | Internal VNet mode with a private IP; no public gateway. |
| No token | VM | `curl -s -o /dev/null -w '%{http_code}\n' -X POST -d '{}' "https://<APIM_NAME>.azure-api.net/openai/deployments/support-assistant/chat/completions?api-version=2024-10-21"` | *(verified)* `401`. |
| Wrong caller | VM | See **Recipe D** in section 4. | *(verified)* Entra issues **no token**: `AADSTS501051 … is not assigned to a role for the application 'api://…'`. Authorization fails before APIM is reached. |
| Bypass the gateway | VM | See **Recipe E** in section 4. | *(verified)* `401 PermissionDenied`: the identity lacks the `…/chat/completions/action` data action. The private network path exists, but identity blocks it. |
| Model settings | Portal | `<AI_NAME>` → **Networking**, **Keys and Endpoint**, **Model deployments**, **IAM**. | Public access disabled, local (key) auth disabled, `DataZoneStandard` (or the value of `AI_DEPLOYMENT_TYPE`). Only the APIM identity has *Cognitive Services OpenAI User*. |
| Evidence | Portal → Logs | `ApiManagementGatewayLogs \| project TimeGenerated, ResponseCode, CallerIpAddress, Url` and `AzureDiagnostics \| where ResourceProvider == "MICROSOFT.COGNITIVESERVICES"` | Gateway rows appear after the first gateway call. |

### 3.6 Network

| Operation | Where | How | Expected result |
| --- | --- | --- | --- |
| Topology | Portal | VNet → **Subnets** and **Diagram** (or Network Watcher → **Topology**). | Five subnets: Bastion, app (delegated), private endpoints, VM, APIM. |
| Private name resolution | VM | `for h in <VAULT_NAME>.vault.azure.net <STORAGE_NAME>.blob.core.windows.net <SQL_SERVER_NAME>.database.windows.net <AI_NAME>.openai.azure.com <APIM_NAME>.azure-api.net; do echo "$h $(dig +short $h \| tail -1)"; done` | *(verified)* Every name resolves to a private address: the four private endpoints in `10.222.2.0/24` and the gateway in `10.222.4.0/24`. |
| DNS plumbing | Portal | Private DNS zones → `privatelink.vaultcore.azure.net` → **Recordsets** and **Virtual network links**. | An A record for the vault linked to the lab VNet. |
| Explicit egress | VM | `curl -s https://api.ipify.org` | *(verified)* Equals the `<NAT_PUBLIC_IP_NAME>` address. |
| Effective rules | Portal | VM → **Networking** → NIC → **Effective security rules** and **Effective routes**. | Default rules on the VM subnet. Compare with `nsg-apim-…`, which allows 443 only from `10.222.1.0/24` and `10.222.3.0/24`. |
| No inbound SSH | Portal | VM → **Networking**. | No public IP on the NIC; SSH only through Bastion. |

### 3.7 VM and application hosting

| Operation | Where | How | Expected result |
| --- | --- | --- | --- |
| VM hardening | Portal | VM → **Overview** (Security type), **Disks** (Encryption at host), **Updates**. | Trusted Launch with Secure Boot and vTPM and platform-orchestrated patching. Encryption at host only if you set `ENABLE_ENCRYPTION_AT_HOST`. |
| Bastion session | Portal | See section 1. | A shell as `labuser`, with no public SSH involved. |
| App hardening | Portal | App → **Configuration** → *General settings*; **Authentication**; **Networking**; **Deployment Center**. | HTTPS only, TLS 1.2, FTP disabled, SCM basic auth disabled, VNet integration with route-all, sign-in required except `/healthz`. |
| Probe from the internet | Laptop | `curl -sI <APP_URL>/api/cases` | *(verified)* `302` to `login.microsoftonline.com`. `/healthz` returns `200` and exposes no data. |

### 3.8 Monitoring, Sentinel and Application Insights

| Operation | Where | How | Expected result |
| --- | --- | --- | --- |
| What is collected | Portal → Logs | `union withsource=T * \| where TimeGenerated > ago(24h) \| summarize count() by T` | Tables for App Service, Key Vault and SQL (`AzureDiagnostics`), `StorageBlobLogs`, `App*` and APIM. |
| Vault audit | Portal → Logs | `AzureDiagnostics \| where ResourceProvider == "MICROSOFT.KEYVAULT" \| project TimeGenerated, OperationName, ResultSignature, httpStatusCode_d, CallerIPAddress, identity_claim_oid_g \| order by TimeGenerated desc` | *(verified)* `SecretGet` / `Forbidden` / `403` from `10.222.3.4`. |
| Detection rules | Sentinel | **Analytics** → *SC-500 lab: …* rules. | Scheduled every 5 minutes over a 15-minute window, with account, IP and Azure resource entity mappings. |
| Incident triage | Sentinel | **Incidents** → open the incident, then **Entities**, **Timeline** and **Investigate**. Assign it to yourself, add a comment, and close it as *True positive – suspicious activity* or *Benign positive*. | *(verified)* Incident #1, *denied Key Vault data-plane access*, was created from the verification run. |
| App telemetry | App Insights | **Transaction search** / **Logs**: `AppRequests \| project TimeGenerated, Name, ResultCode, DurationMs` and `AppTraces \| where Message startswith "assist_"` | Requests and `assist_completed` / `assist_failed` outcomes. Questions and answers are never logged. |
| Posture | Defender for Cloud | **Recommendations** filtered to `<AZURE_RESOURCE_GROUP>`; **Regulatory compliance**. | Findings from the inherited initiatives. Don't enable plans or remediate outside the lab. |

## 4. Event recipes (generate, find, detect)

Run these on the VM. The VM identity needs no sign-in.

```bash
# helper: token for the VM's own (powerless) identity
tok() { curl -s -H Metadata:true "http://169.254.169.254/metadata/identity/oauth2/token?api-version=2018-02-01&resource=$1" | jq -r '.access_token // empty'; }

# A - denied vault read -> Sentinel "denied Key Vault data-plane access" (Medium)
curl -s -o /dev/null -w '%{http_code}\n' -H "Authorization: Bearer $(tok https://vault.azure.net)" \
  "https://<VAULT_NAME>.vault.azure.net/secrets/demo-canary?api-version=7.4"            # 403

# B - failed SQL login -> SQLSecurityAuditEvents "DATABASE AUTHENTICATION FAILED"
sqlcmd -S <SQL_SERVER_NAME>.database.windows.net -d <SQL_DATABASE_NAME> \
  --authentication-method ActiveDirectoryManagedIdentity -Q "SELECT 1"                        # Login failed

# C - denied blob list -> StorageBlobLogs 403 AuthorizationPermissionMismatch
curl -s -o /dev/null -w '%{http_code}\n' -H "Authorization: Bearer $(tok https://storage.azure.com)" -H 'x-ms-version: 2023-11-03' \
  "https://<STORAGE_NAME>.blob.core.windows.net/synthetic-evidence?restype=container&comp=list"  # 403

# D - wrong caller for the gateway: Entra refuses to issue the token (AADSTS501051)
curl -s -H Metadata:true "http://169.254.169.254/metadata/identity/oauth2/token?api-version=2018-02-01&resource=api%3A%2F%2F<gateway-app-id>" | jq -r '.error_description // "token issued"'

# E - bypass the gateway: model rejects an identity without a data role
curl -s -w '\n%{http_code}\n' -X POST -H "Authorization: Bearer $(tok https://cognitiveservices.azure.com)" -H 'Content-Type: application/json' \
  -d '{"messages":[{"role":"user","content":"hi"}]}' \
  "https://<AI_NAME>.openai.azure.com/openai/deployments/support-assistant/chat/completions?api-version=2024-10-21"  # PermissionDenied, 401
```

The canary recipe, which raises a **High** incident, requires `az login` as the presenter. It is in section 3.2. Get `<gateway-app-id>` with `azd env get-value GATEWAY_APP_ID`. `pwsh ./scripts/verify.ps1` runs recipes A and D and the gateway no-token check automatically. The Sentinel rules exist only after you run `pwsh ./scripts/deploy-sentinel-rules.ps1`.

## 5. Daily operation and cost

| Task | Command (laptop, from the template folder) |
| --- | --- |
| Pre-session check | `pwsh ./scripts/verify.ps1`, then sign in and ask one question. |
| Pause the VM between sessions | `az vm deallocate -g <AZURE_RESOURCE_GROUP> -n <VM_NAME>`. Start it again with `az vm start …`. |
| Restart the app | `az webapp restart -g <AZURE_RESOURCE_GROUP> -n <APP_NAME>` |
| Redeploy the app code | `azd deploy` |
| Remove the lab | `azd down --purge --force`. This deletes the resource group, purges soft-deleted resources and removes the two app registrations. |

Deallocating the VM saves only its compute cost. Bastion, APIM Developer, the App Service plan, NAT Gateway, public IPs and private endpoints keep billing until the resource group is deleted. See the [README](../README.md#cost-and-cleanup) for costs and cleanup.
