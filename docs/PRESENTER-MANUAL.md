# SC-500 presenter manual: Contoso security operations

## 1. Purpose and current status

This is a **presenter-led** demonstration, not a student lab. Over eight three-hour sessions across four weeks, use a fictional support application to explain how a security engineer protects identities, infrastructure, data and AI workloads, then investigates security events.

**Current status:** this template deploys the whole lab with `azd up` and verifies it automatically in the `postdeploy` hook. That covers sign-in enforcement, private DNS, NAT egress, gateway rejection, a real vault 403 and log ingestion. The author's reference deployment of the same design passed these checks on 2026-11-26, including Sentinel incidents. Before the first session, sign in as the presenter, confirm that a second account is refused, and get one real AI answer. Do not present a demonstration as live until its check has passed. See the [README](../README.md).

For what each service does and the exact commands and portal paths with expected results, use the [operations guide](OPERATIONS-GUIDE.md) alongside this manual.

Use the following labels throughout the course:

- **Draft:** configuration exists in code but has not been deployed and verified.
- **Existing environment:** demonstration depends on an independently approved and licensed tenant or service.
- **Discussion:** no live resource or working feature is currently provided.
- **Illustrative:** fictional scenario or sample evidence, not an actual alert or audit record.

The course audience observes your screen. Invite questions and ask participants to suggest what to investigate; do not present these steps as exercises they must perform.

## 2. Course alignment

The [SC-500 study guide](https://learn.microsoft.com/en-us/credentials/certifications/resources/study-guides/sc-500) lists four skills areas. The percentages below are exam weights, not a promise of complete exam coverage:

| Exam area | Weight | Main sessions |
| --- | --- | --- |
| Identity, access and governance | 20-25% | 1, 2, 6 |
| Storage, databases and networking | 25-30% | 2, 3 |
| Compute, application and AI security | 20-25% | 4, 5 |
| Security posture and monitoring | 20-25% | 6, 7, 8 |

This is a customized demonstration, not the official Microsoft lab. Azure Firewall, Virtual WAN, VPN, AKS, WAF, containers, Azure Arc and several other exam topics are discussion or existing-environment topics, not live resources in this lab. Purview, Microsoft 365, Defender, Entra Agent ID and Copilot Studio require appropriate existing environments, permissions and licensing. **Security Copilot is intentionally excluded from this lab**, although it appears in the official study guide.

## 3. The fictional business case

Contoso has an internal service desk. A presenter uses an AI-assisted support application to discuss fictional employee incidents. Security engineers are responsible for restricting access to the application, protecting its data and AI endpoint, and observing suspicious activity.

The application currently contains three synthetic cases:

| Case | Situation | Questions to explore |
| --- | --- | --- |
| SC-1001 | A finance user is blocked from a payroll application after a device compliance change. | Which sign-in, device and Conditional Access evidence would distinguish policy enforcement from an application failure? |
| SC-1002 | A user repeatedly receives an MFA registration prompt. | Which authentication method and registration details should an authorized administrator review? |
| SC-1003 | A guest access review is overdue. | Who owns the review, what access is in scope, and what happens if the deadline passes? |

For the capstone, introduce a **separate hypothetical** vault-access investigation. The assistant does not inspect the tenant, fetch sign-in logs, create an incident or make administrative changes. Its answers are suggestions based on synthetic context; verify them against authoritative evidence. Never enter real employee, customer, financial, health or credential data.

## 4. Architecture story

```mermaid
flowchart LR
    P[Presenter] -->|HTTPS and Entra sign-in| APP[Support app on App Service]
    APP -->|Managed identity and private VNet route| APIM[Internal API Management gateway]
    APIM -->|Managed identity and private endpoint| AI[Azure OpenAI: regional data zone]
    VM[Lab VM] -->|Private network and DNS| PE[Private endpoints]
    B[Bastion] --> VM
    VM --> NAT[NAT Gateway: outbound connectivity]
    APP --> NAT
    PE --> DATA[Key Vault, Storage, SQL]
    DATA -. audit and diagnostic logs .-> LOG[Log Analytics and Sentinel]
    APP -. OpenTelemetry via managed identity .-> LOG
```

The diagram shows the **intended design**; connectivity is verified after deployment by `scripts/verify.ps1`. NAT provides outbound connectivity, not destination filtering. App Service is intended to be internet reachable with sign-in required, except for its deliberately unauthenticated `/healthz` endpoint. APIM is internal and its gateway API is intended to accept only the application identity with the assigned gateway role. The app has no direct model role. By default, the model uses a `DataZoneStandard` deployment: EU regions process within the EU data zone and US regions within the US data zone, which does not guarantee processing stays in the deployment region.

Diagnostic settings send Key Vault, Blob, SQL audit, Azure OpenAI, App Service and APIM gateway logs to one Sentinel-enabled workspace. The app sends request traces through OpenTelemetry using its managed identity, because key-based ingestion is disabled. Two Sentinel analytic rules, for denied vault access and canary secret reads, are deployed with `scripts/deploy-sentinel-rules.ps1` after the first Key Vault event arrives. A real incident exists only after you generate the events and observe it.

## 5. Preparation before each presentation

### Before the first session

1. Deploy with `azd up` as described in the [README](../README.md), using a subscription and tenant you are allowed to use for demonstrations. Review the cost and the two app registrations it creates.
2. Verify the actual subscription, resource group, region, deployed resource names, login, private DNS, gateway access and model response. Do not infer success from template compilation.
3. Use a test tenant or approved test accounts. Confirm that viewing existing identity policies, sign-in records and Defender or Purview information is permitted. Hide names and sensitive information while presenting.
4. Prepare an alternative slide or a clearly labelled illustrative walkthrough for each feature that is not available. Do not fabricate an Azure portal result or present an illustration as a real incident.
5. Bookmark the resource group, the app, the selected vault, VNet, APIM, AI resource and Log Analytics workspace. Portal labels and navigation can change.
6. Prepare only fictional inputs. Confirm that any permitted demonstration account has appropriate least-privilege access and that a separate, authorized negative-test account is available.

### 15-minute presenter checklist

- Confirm the lab deployment is within the approved time and budget block.
- Open the support app and check sign-in and case listing. If the gateway is live and validated, ask a synthetic question and confirm a response.
- Confirm private DNS and outbound connectivity from the lab VM when needed. A private endpoint needs both correct DNS resolution and an authorized network path.
- For Session 7 or 8, confirm the expected audit event actually arrived in the intended Log Analytics workspace. Do not assume a diagnostic setting guarantees ingestion.
- Confirm you have an approved fallback and enough time for questions.

### Common 180-minute structure

Use the timing in each session: 20 minutes context, 35 minutes concept, 45 minutes demonstration, 10 minutes break, 40 minutes guided discussion, and 30 minutes recap. Adjust the pace, but keep the observation-first format.

## 6. Session 1: identity and access

**Goal:** explain who is requesting access, how they authenticate, and how policy and authorization affect the decision.

**Context, 20 min:** Introduce SC-1001 and the difference between the user's experience and a verified cause. Draw a chain: user -> identity -> sign-in -> Conditional Access -> application -> authorization.

**Concept, 35 min:** Contrast authentication with authorization; MFA with device compliance; user identities with app registrations, enterprise applications and managed identities. Explain Conditional Access, PIM and least privilege. Discuss RBAC scopes and role inheritance.

**Presenter demonstration, 45 min:**

1. Open the fictional support case and ask what evidence could explain the block. The case is a narrative, not a real sign-in event.
2. In an **approved test tenant**, open Microsoft Entra ID and inspect a test application's registration and enterprise application. Explain the difference between the application definition and its tenant service principal.
3. If permitted and already configured, show the selected test account's sign-in record and the Conditional Access result. Explain the time, application, result and evaluated policy; redact personal information. A missing or unrelated record is not proof of the case's fictional cause.
4. In the deployed lab, inspect App Service's identity and authentication configuration and explain the intended presenter restriction. Verify sign-in with the presenter and rejection with an authorized negative-test account.
5. Show RBAC on a lab resource, distinguishing a role assignment from a Conditional Access policy.

**Break, 10 min. Discussion, 40 min:** Ask which principal needs vault access, model access and gateway access. Explain why an application should not use the instructor's personal credentials. Discuss PIM and permissions using an existing approved environment or a diagram.

**Recap, 30 min:** Ask learners to explain the difference between an authentication failure, a Conditional Access denial and an RBAC denial. If tenant access is unavailable, use diagrams and mark all sign-in evidence illustrative.

## 7. Session 2: protect secrets and data

**Goal:** distinguish network access, identity permissions, encryption and auditing across Key Vault, Storage and SQL.

**Context, 20 min:** Contoso stores configuration and synthetic business data. A network connection alone must not grant access.

**Concept, 35 min:** Explain secrets versus keys versus certificates, data plane versus management plane, RBAC, TLS, encryption at rest, and private endpoints. Explain that the vault has seven-day soft-delete retention, which cannot be changed after creation. Purge protection is off in this template so `azd down --purge` can remove the vault; discuss why production vaults that hold encryption keys should enable it, and that enabling it is irreversible.

**Presenter demonstration, 45 min:**

1. Open the lab resource group and the Key Vault. Review networking, RBAC authorization, role assignments and the configured diagnostic setting. Do not reveal or create a secret during the presentation.
2. Inspect the vault's private endpoint and linked private DNS zone. Explain that DNS and route availability do not replace data-plane RBAC.
3. Inspect the Storage account's networking, HTTPS/TLS and shared-key settings. Explain why disabling public access or shared keys changes the usable access paths.
4. Inspect the SQL server's networking and Entra administrator configuration. The database is a separate security example; the support app does not use it.
5. Open the SQL server's **Auditing** blade. Server auditing sends `SQLSecurityAuditEvents` to the lab workspace. In Log Analytics, query `AzureDiagnostics | where Category == "SQLSecurityAuditEvents"` after you connect from the lab VM. Threat alerts require Defender for SQL, which is opt-in through `enableSqlDefender`. If it is disabled, describe the alerts rather than claiming they are active.

**Break, 10 min. Discussion, 40 min:** Compare a denied network path with a denied data-plane role. Discuss secret rotation, recovery, storage access, SQL auditing and the trade-offs of the short vault retention.

**Recap, 30 min:** Trace how a permitted principal on a permitted network reaches a vault. If the lab is not deployed, walk through the architecture diagram and clearly label it as such.

## 8. Session 3: network security

**Goal:** trace a connection from client to private endpoint and explain where DNS, routing and security rules apply.

**Context, 20 min:** The app must reach a private AI backend; the VM must have controlled administrative access and explicit outbound connectivity.

**Concept, 35 min:** Explain VNets and subnets, private endpoints, private DNS, NSGs, effective rules and service tags. Contrast NAT Gateway with an egress firewall: NAT supplies outbound translation, not URL or destination filtering.

**Presenter demonstration, 45 min:**

1. Show the unpeered lab VNet and its Bastion, app, VM, APIM and private-endpoint subnets. Explain that the address range is isolated from other workloads, not a claim that overlap is impossible.
2. Inspect a private endpoint, its target and DNS zone group. From the authorized lab VM, resolve the service's **normal hostname** and verify it resolves to the expected private address. Compare it with the endpoint's portal record; DNS alone does not prove a successful TLS or application request.
3. Review the VM and APIM NSGs and use Network Watcher effective rules when available. Explain source, destination, priority and direction.
4. Show the VM subnet's NAT association and explain why the VM itself has no public IP. Confirm outbound behavior only after deployment.
5. Discuss Azure Firewall, VPN, Virtual WAN and WAF using diagrams or already approved environments; they are not provisioned by this lab.

**Break, 10 min. Discussion, 40 min:** Trace a failed request: resolve DNS, check route and NSG, then check service authentication and authorization. Explain why resolving a private IP from a laptop outside the VNet does not give that laptop a private route.

**Recap, 30 min:** Ask participants to identify each hop from App Service to APIM to the AI private endpoint. If connectivity has not been verified, use the architecture diagram instead of claiming a live trace.

## 9. Session 4: VM and application protection

**Goal:** compare secure administration and service hardening across a VM and an App Service.

**Context, 20 min:** Contoso needs a diagnostics VM but should not expose SSH directly to the internet.

**Concept, 35 min:** Cover Bastion, SSH keys, managed identity, TLS, application authentication, OS updates, disks and defense in depth. Explain the difference between an App Service identity and a user's sign-in identity.

**Presenter demonstration, 45 min:**

1. Inspect the VM network interface and confirm it has no public IP. Show the Bastion resource and discuss the separate public IP used by Bastion.
2. Connect to the lab VM through Bastion as `labuser`, using **SSH Private Key from Local File** and the private key generated by `azd up` (`azd env get-value SSH_PRIVATE_KEY_PATH`). Do not display or share the private key. See the [operations guide](OPERATIONS-GUIDE.md#1-access-cheat-sheet).
3. Inspect App Service HTTPS and authentication settings, the identity, VNet integration and the `/healthz` exception. Confirm the exception does not expose case data.
4. Inspect the user-assigned identity's scoped permissions. Explain that the gateway has a different identity for the backend model.
5. Discuss JIT, Defender for Servers, vulnerability scanning, disk encryption, AKS, containers and WAF only where already available and approved; otherwise use a diagram.

**Break, 10 min. Discussion, 40 min:** Compare stolen credentials, exposed management ports and an overly privileged managed identity. Discuss what would be logged and who should respond.

**Recap, 30 min:** Summarize the difference between administrative connectivity and application data flow. If Bastion is unavailable, demonstrate its design without claiming an actual connection.

## 10. Session 5: secure the AI support application

**Goal:** explain the trust boundaries in an AI request and the difference between gateway authorization and backend model authorization.

**Context, 20 min:** Start with SC-1001 and ask the app for suggested checks using only synthetic information.

**Concept, 35 min:** Discuss model output as untrusted guidance, data minimization, prompt risks, managed identities, API audience, token claims and data-zone processing. Explain that a data zone is not a single-region processing guarantee.

**Presenter demonstration, 45 min:**

1. If tested, sign in to the app, select a case and submit a synthetic question. Point out that the application supplies the fictional case context and cannot modify tenant settings.
2. Trace the intended request: App Service identity -> internal APIM -> APIM identity -> private Azure OpenAI endpoint. The app requests a token for the separate gateway API, not a direct model token.
3. Review the gateway API and policy. Explain audience, permitted client identity and `Gateway.Invoke` role validation, followed by APIM's managed-identity token for the model. The intended operation is chat completions for the configured model deployment.
4. In an approved test, demonstrate that missing or unauthorized credentials fail and that the authorized application succeeds. Do not display tokens. Test wrong audience, caller and role separately before treating those controls as proven.
5. Explain that content safety, AI risk dashboards, Purview DSPM, agent governance and Foundry guardrails need additional services and validation; this lab does not claim to implement them.

**Break, 10 min. Discussion, 40 min:** Ask what happens if the answer is wrong, a prompt contains sensitive data, or the gateway policy is bypassed. Contrast a gateway policy with model safety controls and with RBAC.

**Recap, 30 min:** Have the audience identify the caller, audience, gateway identity and backend scope. If live AI is unavailable, use the policy file and label the walkthrough unverified.

## 11. Session 6: governance and posture

**Goal:** move from an individual resource setting to governance, prioritization and risk.

**Context, 20 min:** Contoso wants a consistent baseline while avoiding disruption to unrelated workloads in its shared subscription.

**Concept, 35 min:** Cover Azure Policy, initiatives, compliance state, Defender for Cloud recommendations, workload protection plans, RBAC, locks and the limits of IaC scanning. Explain that a failed scanner check needs investigation, not automatic acceptance or suppression.

**Presenter demonstration, 45 min:**

1. Show the lab resource group, tags and scope. Explain that a resource group is an organizational and lifecycle boundary, not a separate Entra tenant or complete security boundary.
2. In an already approved environment, inspect inherited Azure Policy and Defender for Cloud recommendations filtered to lab resources. Explain who owns the policy and whether it is audit or deny.
3. Show the Checkov summary: 53 passed and 30 failed checks. Use the triage table in the [security notes](SECURITY-NOTES.md) to show one example each of a scanner misattribution (site checks applied to `authsettingsV2`), a design exception (public App Service with Entra sign-in), a deliberate choice (Key Vault purge protection off for a disposable lab) and a cost-gated option (Defender for SQL).
4. Discuss SQL auditing, App Service exposure and availability/SKU trade-offs. Do not enable Defender plans, alter policies, create locks or remediate other resources during the demo.

**Break, 10 min. Discussion, 40 min:** Prioritize risks by impact, exposure, likelihood and cost. Decide what must block deployment and what requires a documented exception and explicit approval.

**Recap, 30 min:** Explain why a green compliance dashboard and a successful template build are not proof that the entire application is secure.

## 12. Session 7: collection, detection and investigation

**Goal:** distinguish event generation, ingestion, detection, incident creation and response.

**Context, 20 min:** Introduce a hypothetical unauthorized attempt to access a vault. Explain which elements are fictional.

**Concept, 35 min:** Explain diagnostic settings, Log Analytics, Sentinel onboarding, connectors, analytics rules, incidents, retention, automation and access roles. Logs may contain sensitive information and may incur charges.

**Presenter demonstration, 45 min:**

1. Open the vault's diagnostic setting and identify its target workspace and enabled audit category. State that this is configuration, not proof of ingestion.
2. Generate real events against the lab vault. First, from the lab VM through Bastion, request a vault token with the VM's managed identity and read `demo-canary`. The VM identity has no vault role, so the result is **403 Forbidden**. `scripts/verify.ps1` makes the same request through run-command. Second, if you choose to show the canary rule, read the secret as the presenter, who has the Secrets Officer role, from the VM with `az login` and then `az keyvault secret show`. Record the time and principal, and do not display the secret value.
3. Open the intended Log Analytics workspace. Confirm the available Key Vault log table and data-ingestion mode; table names and columns depend on configuration. Query that table using the portal's schema and restrict by test resource and time. Confirm the event's timestamp, operation, principal and result before showing it.
4. In Sentinel, open **Analytics** and show the two lab rules: *denied Key Vault data-plane access* and *canary secret was read*. Explain their KQL, schedule and entity mapping. After 5–15 minutes, open the generated incident and investigate its account, IP and resource entities. If no incident has appeared, say so; do not present an illustration as a live result.
5. Open Application Insights and show request traces and the `assist_completed`/`assist_failed` outcome logs. Point out that ingestion uses the app's managed identity and that prompts are not logged.

**Break, 10 min. Discussion, 40 min:** Explore the chain: operation -> diagnostic setting -> ingestion -> query -> rule -> incident -> response. Identify the owner and failure point for each stage.

**Recap, 30 min:** If events or Sentinel are unavailable, walk through an explicitly hypothetical record and diagram; do not present it as a live alert.

## 13. Session 8: capstone and review

**Goal:** combine identity, network, data and monitoring evidence into a defensible investigation.

**Context, 20 min:** Present the fictional payroll support case and a separate hypothetical vault-access attempt. Make clear they are not proven to be related.

**Concept, 35 min:** Define scope, hypothesis, timeline, evidence source, affected principal, resource and outcome. Discuss least-disruptive containment and change approval.

**Presenter demonstration, 45 min:**

1. Show the support case and ask for possible causes; distinguish hypotheses from evidence.
2. On the architecture diagram, trace the normal request path and identify each trust boundary.
3. If verified evidence exists, inspect the approved test sign-in and vault audit event, noting timestamps, actor, target and result. Otherwise use labelled illustrative evidence.
4. Ask whether the observed facts actually support the hypothesis. Explain what additional evidence is needed.
5. Propose, but do not execute, scoped remediation and an owner. Avoid tenant-wide policy or subscription-wide changes.

**Break, 10 min. Discussion, 40 min:** Ask the audience to propose next steps for identity, data access, network controls and monitoring. Revisit costs and the limitations of a short-lived lab.

**Recap, 30 min:** Map the investigation back to the four exam areas. Explicitly identify topics not demonstrated, including Security Copilot and other out-of-scope services.

## 14. Troubleshooting and fallback

| Symptom | First checks | Fallback |
| --- | --- | --- |
| Sign-in fails | Approved redirect URI and federation, test account, authorization, tenant and App Service auth settings. Do not weaken authentication to make the demo work. | Explain the sign-in flow using the deployed configuration. |
| App loads but AI fails | Gateway API registration/role assignment, token audience, gateway DNS, APIM policy, private endpoint DNS, model RBAC and quota. Avoid exposing tokens or sensitive payloads. | Show the synthetic cases and trace the unverified architecture. |
| Private hostname resolves publicly or not at all | Check the correct private DNS zone, VNet link, record, resolver and client network. | Show the intended DNS chain and explain why a public address is not proof of private access. |
| VM has no outbound connectivity | Check subnet NAT association, public IP, effective routes and NSG. NAT is not an application filter. | Discuss the expected egress path without running a live network test. |
| Audit event is missing | Check event generation, diagnostic category, workspace, time range, available table and ingestion delay. | Use an explicitly hypothetical event and discuss the collection pipeline. |
| Defender, Purview or identity feature is unavailable | Check permissions, license and existing approval; don't activate tenant or subscription features to repair a presentation. | Discuss the feature with Microsoft Learn documentation. |

## 15. References

- [SC-500T00 course](https://learn.microsoft.com/en-us/training/courses/sc-500t00)
- [SC-500 exam study guide](https://learn.microsoft.com/en-us/credentials/certifications/resources/study-guides/sc-500)
- [Private endpoints](https://learn.microsoft.com/en-us/azure/private-link/private-endpoint-overview)
- [API Management internal VNet](https://learn.microsoft.com/en-us/azure/api-management/api-management-using-with-internal-vnet)
- [Microsoft Sentinel overview](https://learn.microsoft.com/en-us/azure/sentinel/overview)
- [Deployment instructions](../README.md), [operations guide](OPERATIONS-GUIDE.md) and [security notes](SECURITY-NOTES.md)
