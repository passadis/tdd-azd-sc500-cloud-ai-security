# Security notes and scanner triage

This lab is deliberately secure by default: private endpoints with public access disabled on every data and AI service, Entra-only authentication everywhere, no keys or client secrets, an internal API Management gateway that validates the caller, and audit logs for every service in one Sentinel workspace. A few controls are intentionally relaxed for a short-lived, single-presenter demonstration. Each is listed here so you can discuss it in Session 6.

## Checkov results

Command: `checkov -d infra --framework bicep --skip-download --compact --quiet` (Checkov 3.4.11).

Result: **53 passed, 30 failed.** No suppressions are added to the code, so every finding stays visible for discussion.

| Check | Resource | Classification | Explanation |
| --- | --- | --- | --- |
| CKV_AZURE_110, CKV_AZURE_42 | Key Vault | **Design choice** | Purge protection is off so that `azd down --purge` removes the vault completely. Soft delete (7 days) still protects against accidental deletion. See [Optional: Key Vault purge protection](../README.md#optional-key-vault-purge-protection). |
| CKV_AZURE_13, 63, 65, 66, 80, 88, 222 | `sites/config.auth` | **Scanner misattribution** | Site-level checks are applied to the `authsettingsV2` resource. The site itself passes 63, 65 and 66, and `authsettingsV2` *is* the authentication configuration. Rule 80 targets .NET Framework and rule 88 targets Azure Files, which the app doesn't use. |
| CKV_AZURE_151 | VM | **Not applicable** | Windows-only rule; the VM runs Linux. |
| CKV_AZURE_43 | Storage | **Not applicable** | The generated name satisfies the naming rules. Checkov evaluates the expression, not the value. |
| CKV_AZURE_23 (database, master) | SQL databases | **Scanner misattribution** | Server-level `auditingSettings` covers all databases. The server-level check passes. |
| CKV_AZURE_131 | `canarySecretValue` | **Scanner limitation** | The default is `newGuid()`, generated per deployment and never hardcoded. |
| CKV_AZURE_36 | Storage | **Stricter by design** | `bypass: None` rejects trusted-service exceptions; access is only through the private endpoint. |
| CKV_AZURE_222 | Web app | **Design exception** | The presenter's browser must reach the app. Every path except `/healthz` requires Entra sign-in, restricted to the presenter's object ID. |
| CKV_AZURE_174 | API Management | **Design exception** | Internal VNet mode gives the gateway only a private IP. `publicNetworkAccess` governs the private-endpoint model, which this design doesn't use. |
| CKV_AZURE_17 | Web app | **Design exception** | Interactive browser sign-in uses Entra rather than client certificates. |
| CKV_AZURE_24 | SQL server | **Design exception** | Audit data is kept for 90 days in the workspace. Longer retention is billed and unnecessary for a short lab. |
| CKV_AZURE_25, 26, 27 | SQL | **Cost-gated option** | Threat detection and alert email require Defender for SQL. Enable with `azd env set ENABLE_SQL_DEFENDER true` (billed per server). |
| CKV_AZURE_97 | VM | **Opt-in** | Encryption at host requires the `Microsoft.Compute/EncryptionAtHost` subscription feature. Register it, then `azd env set ENABLE_ENCRYPTION_AT_HOST true`. |
| CKV_AZURE_50 | VM | **Design exception** | Platform patching and assessment use Azure-managed VM extensions. |
| CKV_AZURE_206, 212, 225, 229 | Storage, App Service, SQL | **Cost exception** | Zone redundancy, replication and multi-instance failover are unnecessary for a single-presenter lab. |

## Tags

Every resource, including the resource group, carries the Trainer Demo Deploy standard tags `Environment`, `ManagedBy`, `Project` and `SecurityControl: Ignore`, plus `azd-env-name`. In some organizations, `SecurityControl: Ignore` exempts resources from automated security remediation that would otherwise change the lab during a demo. Remove it if your organization doesn't use it or doesn't allow it.

## Tenant footprint

`azd up` creates two single-tenant app registrations (and their service principals) named `sc500-signin-<env>-<suffix>` and `sc500-gateway-api-<env>-<suffix>`. The signed-in user is added as owner. Nothing tenant-wide is changed: no admin consent, Conditional Access, authentication-method or policy settings. `azd down` deletes both registrations and removes them from the Entra recycle bin.

The sign-in app requests the Microsoft Graph `User.Read` delegated permission (the portal default). If your tenant blocks user consent, an administrator must grant consent once for that app.

## Data handling

- All support cases are synthetic. Never enter real personal, customer or credential data.
- The app logs request metadata and outcomes only; questions and answers are not logged.
- Azure OpenAI diagnostic categories `Audit` and `RequestResponse` are enabled. `RequestResponse` records request metadata, not prompt content.
- The generated SSH private key is stored only on the machine that ran `azd up`, under `.azure/<env>/`, which is git-ignored.
