# Prerequisites - SC-500 cloud and AI security lab

Check these before running `azd up`. The `preprovision` hook verifies the Azure items and stops with a clear message if one is missing, before anything is deployed.

## Tools

Use the included dev container or GitHub Codespaces, or install:

- [Azure Developer CLI](https://learn.microsoft.com/azure/developer/azure-developer-cli/install-azd) (`azd`)
- [Azure CLI](https://learn.microsoft.com/cli/azure/install-azure-cli) (`az`); the hooks use it for Microsoft Graph and the pre-checks
- [PowerShell 7.4 or later](https://learn.microsoft.com/powershell/scripting/install/installing-powershell) (`pwsh`) on Windows, macOS or Linux
- An OpenSSH client (`ssh-keygen`), included in Windows 10/11, macOS and most Linux distributions

Sign in to both CLIs with the same account and tenant:

```bash
azd auth login
az login          # add --tenant <tenant-id> if you have several
```

## Azure subscription

- **Owner**, or **Contributor** plus **User Access Administrator**, on the subscription. The deployment creates role assignments.
- Quota for **10 units of `gpt-4.1-mini`** (`DataZoneStandard`, or `GlobalStandard` if you choose it) in the selected region.
- Permission to create **Azure SQL** servers in that region. Availability depends on the subscription type. In the author's test subscription, SQL creation was restricted in several regions (for example West Europe and East US) but available in Sweden Central, France Central, Spain Central, West US 3 and Central US.
- 2 free **B-series vCPUs** for the lab VM.
- Supported regions: `swedencentral` (default), `francecentral`, `germanywestcentral`, `italynorth`, `polandcentral`, `spaincentral`, `westeurope`, `eastus`, `eastus2`, `westus`, `westus3`, `northcentralus`, `southcentralus`, `centralus`.

## Microsoft Entra ID

- Your account must be allowed to **register applications** (the default user setting, or the Application Developer role). The hooks create two single-tenant app registrations and delete them on `azd down`.
- On the first sign-in, the app asks for consent to *Sign you in and read your profile* (`User.Read`). If your tenant blocks user consent, an administrator must grant it for the `sc500-signin-…` app.
- Use a demo or test tenant where you are allowed to show identity configuration. A second test account is useful to show a refused sign-in.

## Cost and time

- About **40 minutes** to deploy, mostly for API Management.
- About **$13 per day** while running (retail, Sweden Central). Remove everything with `azd down --purge --force`.

See the [README](https://github.com/passadis/tdd-azd-sc500-cloud-ai-security/blob/main/README.md) for the full deployment steps and troubleshooting.
