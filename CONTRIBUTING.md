# Contributing

Thank you for helping improve the SC-500 cloud and AI security lab. This template is part of the [Microsoft Trainer Demo Deploy catalog](https://aka.ms/trainer-demo-deploy) and follows its conventions.

## Make a change

1. Fork the repository and create a branch.
2. Keep to the existing structure:
   - `infra/main.bicep` (subscription scope) creates the resource group and calls `infra/resources.bicep` (resource group scope), which calls the modules in `infra/modules/`.
   - Name new resources with `infra/abbreviations.json` plus the `resourceToken`, apply the shared `tags` (including `azd-env-name` and `SecurityControl: Ignore`), add `@description` to every parameter, and name outputs in UPPER_SNAKE_CASE.
   - Parameters that a hook fills need an empty default; `azd up` resolves parameters before hooks run.
   - Hooks live in `infra/hooks/` and are written in PowerShell 7 so they run on Windows, macOS and Linux.
3. Update the documentation that your change affects: `README.md`, `demoguide/demoguide.md` and the guides in `docs/`.

## Validate locally

```bash
az bicep build --file infra/main.bicep
python -m pytest -q
```

To refresh the scanner triage in `docs/SECURITY-NOTES.md`, run `checkov -d infra --framework bicep --compact --quiet`.

## Test the deployment

Run the full lifecycle in a test subscription:

```bash
azd init -t <your-fork>/tdd-azd-sc500-cloud-ai-security
azd up
pwsh ./scripts/verify.ps1
azd down --purge --force
```

Testing checklist:

- [ ] `azd up` completes without errors and without parameter prompts other than subscription, region and App Service plan
- [ ] All resources appear in the resource group with the expected tags
- [ ] Outputs are populated in `.azure/<env>/.env`
- [ ] `scripts/verify.ps1` passes, presenter sign-in works and an AI answer is returned
- [ ] The demo guide steps work as documented
- [ ] `azd down --purge --force` removes the resource group and both app registrations

## Submit

Open a pull request against `main` that describes the change and how you tested it. Don't include `.azure/` folders, `.env` files, SSH keys or screenshots that show tenant names, user names or subscription IDs.
