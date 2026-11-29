# Demo guide screenshots

The [demo guide](../demoguide.md) references these files. Capture them from a test deployment and save them here with exactly these names. `architecture.png` is generated from [docs/architecture/architecture.py](../../docs/architecture/architecture.py).

| File | Where to capture | What must be visible |
| --- | --- | --- |
| `architecture.png` | Generated | Architecture diagram |
| `resource-group-overview.png` | Portal > resource group > **Overview** | The full resource list |
| `vnet-subnets.png` | Portal > virtual network > **Subnets** | The five subnets, with NSGs and NAT Gateway |
| `signin-app-federated-credential.png` | Entra admin center > App registrations > sc500-signin-… > **Certificates & secrets** > **Federated credentials** | One federated credential and no client secrets |
| `app-support-copilot.png` | The app URL, signed in as the presenter | The three synthetic cases and an answer for SC-1001 |
| `keyvault-networking.png` | Portal > Key Vault > **Networking** | Public network access disabled and the private endpoint |
| `apim-gateway-policy.png` | Portal > API Management > **APIs** > *Support OpenAI* > inbound policy editor | `validate-azure-ad-token` and `authentication-managed-identity` |
| `sentinel-incident.png` | Microsoft Sentinel > **Incidents** | The *SC-500 lab: denied Key Vault data-plane access* incident |

Before saving, crop or blur tenant names, user principal names, email addresses and subscription IDs. Use PNG, roughly 1400–1600 pixels wide.
