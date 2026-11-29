// Deployed by scripts/deploy-sentinel-rules.ps1 after the first Key Vault AuditEvent has reached the workspace:
// Sentinel validates rule queries against existing tables, so this cannot ship with main.bicep.
param workspaceName string
param canarySecretName string = 'demo-canary'

resource workspace 'Microsoft.OperationalInsights/workspaces@2023-09-01' existing = {
  name: workspaceName
}

var vaultEvents = '''
AzureDiagnostics
| where ResourceProvider == "MICROSOFT.KEYVAULT" and Category == "AuditEvent"
| extend CallerObjectId = tostring(column_ifexists("identity_claim_oid_g", "")),
         CallerUpn = tostring(column_ifexists("identity_claim_upn_s", "")),
         RequestUri = tostring(column_ifexists("requestUri_s", column_ifexists("id_s", ""))),
         StatusCode = toint(column_ifexists("httpStatusCode_d", 0))
'''

var groupingConfiguration = {
  enabled: true
  reopenClosedIncident: false
  lookbackDuration: 'PT1H'
  matchingMethod: 'AllEntities'
  groupByEntities: []
  groupByAlertDetails: []
  groupByCustomDetails: []
}

var entityMappings = [
  {
    entityType: 'Account'
    fieldMappings: [
      {
        identifier: 'AadUserId'
        columnName: 'CallerObjectId'
      }
    ]
  }
  {
    entityType: 'IP'
    fieldMappings: [
      {
        identifier: 'Address'
        columnName: 'CallerIPAddress'
      }
    ]
  }
  {
    entityType: 'AzureResource'
    fieldMappings: [
      {
        identifier: 'ResourceId'
        columnName: 'ResourceId'
      }
    ]
  }
]

resource forbiddenVaultAccess 'Microsoft.SecurityInsights/alertRules@2025-09-01' = {
  scope: workspace
  name: guid(workspace.id, 'sc500-kv-forbidden')
  kind: 'Scheduled'
  properties: {
    displayName: 'SC-500 lab: denied Key Vault data-plane access'
    description: 'A principal attempted a Key Vault operation and received 403 Forbidden. In the lab, the VM managed identity deliberately has no vault role.'
    severity: 'Medium'
    enabled: true
    query: '${vaultEvents}| where StatusCode == 403 or ResultSignature == "Forbidden"\n| summarize Attempts = count(), Operations = make_set(OperationName), FirstSeen = min(TimeGenerated), LastSeen = max(TimeGenerated) by ResourceId, CallerObjectId, CallerUpn, CallerIPAddress'
    queryFrequency: 'PT5M'
    queryPeriod: 'PT15M'
    triggerOperator: 'GreaterThan'
    triggerThreshold: 0
    suppressionDuration: 'PT1H'
    suppressionEnabled: false
    tactics: [
      'CredentialAccess'
      'Discovery'
    ]
    entityMappings: entityMappings
    incidentConfiguration: {
      createIncident: true
      groupingConfiguration: groupingConfiguration
    }
  }
}

resource canarySecretRead 'Microsoft.SecurityInsights/alertRules@2025-09-01' = {
  scope: workspace
  name: guid(workspace.id, 'sc500-kv-canary-read')
  kind: 'Scheduled'
  properties: {
    displayName: 'SC-500 lab: canary secret was read'
    description: 'The synthetic ${canarySecretName} secret was successfully read. Legitimate workloads never read it, so any read warrants triage.'
    severity: 'High'
    enabled: true
    query: '${vaultEvents}| where OperationName == "SecretGet" and StatusCode == 200 and RequestUri has "/secrets/${canarySecretName}"\n| summarize Reads = count(), FirstSeen = min(TimeGenerated), LastSeen = max(TimeGenerated) by ResourceId, CallerObjectId, CallerUpn, CallerIPAddress'
    queryFrequency: 'PT5M'
    queryPeriod: 'PT15M'
    triggerOperator: 'GreaterThan'
    triggerThreshold: 0
    suppressionDuration: 'PT1H'
    suppressionEnabled: false
    tactics: [
      'CredentialAccess'
    ]
    entityMappings: entityMappings
    incidentConfiguration: {
      createIncident: true
      groupingConfiguration: groupingConfiguration
    }
  }
}
