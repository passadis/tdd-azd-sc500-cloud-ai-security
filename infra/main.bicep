targetScope = 'subscription'

@minLength(1)
@maxLength(40)
@description('azd environment name; used for the resource group name and the azd-env-name tag.')
param environmentName string

// Regions that offer gpt-4.1-mini 2025-04-14 as DataZoneStandard. EU regions process in the EU data zone, US regions in the US data zone.
@description('Azure region for all resources.')
@allowed([
  'swedencentral'
  'francecentral'
  'germanywestcentral'
  'italynorth'
  'polandcentral'
  'spaincentral'
  'westeurope'
  'eastus'
  'eastus2'
  'westus'
  'westus3'
  'northcentralus'
  'southcentralus'
  'centralus'
])
@metadata({
  azd: {
    type: 'location'
    default: 'swedencentral'
  }
})
param location string

@description('Random suffix created by the preprovision hook and cleared by postdown, so a redeployment never collides with soft-deleted names.')
param resourceSuffix string = ''

@description('DataZoneStandard keeps processing inside the region\'s data zone (EU or US). GlobalStandard may process in any Azure region.')
@allowed([
  'DataZoneStandard'
  'GlobalStandard'
])
param aiDeploymentType string = 'DataZoneStandard'

@minValue(1)
@description('Model capacity in thousands of tokens per minute.')
param aiModelCapacity int = 10

@description('App Service plan SKU. Premium v3 is the default because legacy Basic/Standard plan creation has been observed to fail with "No available instances to satisfy this request".')
@allowed([
  'P0v3'
  'P1v3'
  'B1'
  'B2'
  'B3'
  'S1'
  'S2'
  'S3'
])
param appServicePlanSku string = 'P0v3'

@description('Lab VM size. Current-generation 2-vCPU sizes only; v6 and v7 sizes use the NVMe disk controller.')
@allowed([
  'Standard_D2als_v6'
  'Standard_D2as_v6'
  'Standard_D2s_v6'
  'Standard_D2als_v7'
  'Standard_D2as_v7'
  'Standard_D2as_v5'
  'Standard_D2s_v5'
  'Standard_B2as_v2'
  'Standard_B2s_v2'
])
param vmSize string = 'Standard_D2als_v6'

// The parameters below are filled by the preprovision hook. 'azd up' resolves parameters before hooks run,
// so they need empty defaults to avoid prompts. The application module's length checks still reject empty IDs.
@description('Object ID of the presenter. Becomes the only allowed app user, the SQL Entra admin and Key Vault Secrets Officer.')
param presenterObjectId string = ''

@description('User principal name of the presenter (SQL Entra admin login name).')
param presenterUpn string = ''

@description('Client ID of the sign-in app registration created by the preprovision hook.')
param entraClientId string = ''

@description('Client ID of the gateway API app registration created by the preprovision hook.')
param gatewayAppId string = ''

@description('OpenSSH public key for the lab VM. The preprovision hook generates a key pair under .azure/<env>/.')
param sshPublicKey string = ''

@description('API Management publisher contact email; the preprovision hook defaults it to the signed-in user.')
param apimPublisherEmail string = ''

@description('API Management publisher name.')
param apimPublisherName string = 'Contoso SC-500 Lab'

@description('Admin username for the lab VM (SSH key authentication only).')
param vmAdminUsername string = 'labuser'

@description('Opt-in: requires the Microsoft.Compute/EncryptionAtHost subscription feature to be registered.')
param enableEncryptionAtHost bool = false

@description('Opt-in: enables Microsoft Defender for SQL on the lab SQL server only. Billed per server.')
param enableSqlDefender bool = false

@secure()
@description('Synthetic canary secret for the detection demo, never used as a credential. A new value on each deployment is intended.')
param canarySecretValue string = newGuid()

@description('Deployment timestamp for the created-at tag and the canary secret expiry.')
param createdAt string = utcNow()

var abbrs = loadJsonContent('./abbreviations.json')
var resourceToken = toLower(uniqueString(subscription().id, environmentName, location, resourceSuffix))

// Environment, ManagedBy, Project and SecurityControl follow the Trainer Demo Deploy tagging convention.
var tags = {
  'azd-env-name': environmentName
  Environment: environmentName
  ManagedBy: 'azd'
  Project: 'tdd-azd-sc500-cloud-ai-security'
  SecurityControl: 'Ignore'
  purpose: 'sc500-presenter-lab'
  lifecycle: 'temporary'
  'created-at': createdAt
}

resource resourceGroup 'Microsoft.Resources/resourceGroups@2024-03-01' = {
  name: '${abbrs.resourcesResourceGroups}${environmentName}'
  location: location
  tags: tags
}

module resources './resources.bicep' = {
  name: 'resources'
  scope: resourceGroup
  params: {
    location: location
    tags: tags
    resourceToken: resourceToken
    aiDeploymentType: aiDeploymentType
    aiModelCapacity: aiModelCapacity
    appServicePlanSku: appServicePlanSku
    presenterObjectId: presenterObjectId
    presenterUpn: presenterUpn
    entraClientId: entraClientId
    gatewayAppId: gatewayAppId
    sshPublicKey: sshPublicKey
    apimPublisherEmail: apimPublisherEmail
    apimPublisherName: apimPublisherName
    vmAdminUsername: vmAdminUsername
    vmSize: vmSize
    enableEncryptionAtHost: enableEncryptionAtHost
    enableSqlDefender: enableSqlDefender
    canarySecretValue: canarySecretValue
    createdAt: createdAt
  }
}

// Outputs are saved to the azd environment (.azure/<env>/.env); the hooks and scripts read them by these names.
output AZURE_LOCATION string = location
output AZURE_TENANT_ID string = tenant().tenantId
output AZURE_RESOURCE_GROUP string = resourceGroup.name
output APP_NAME string = resources.outputs.APP_NAME
output APP_URL string = resources.outputs.APP_URL
output APP_IDENTITY_NAME string = resources.outputs.APP_IDENTITY_NAME
output APP_IDENTITY_PRINCIPAL_ID string = resources.outputs.APP_IDENTITY_PRINCIPAL_ID
output APP_IDENTITY_CLIENT_ID string = resources.outputs.APP_IDENTITY_CLIENT_ID
output APIM_NAME string = resources.outputs.APIM_NAME
output GATEWAY_PRIVATE_IP string = resources.outputs.GATEWAY_PRIVATE_IP
output AI_NAME string = resources.outputs.AI_NAME
output AI_MODEL_DEPLOYMENT string = resources.outputs.AI_MODEL_DEPLOYMENT
output VAULT_NAME string = resources.outputs.VAULT_NAME
output STORAGE_NAME string = resources.outputs.STORAGE_NAME
output SQL_SERVER_NAME string = resources.outputs.SQL_SERVER_NAME
output SQL_DATABASE_NAME string = resources.outputs.SQL_DATABASE_NAME
output VNET_NAME string = resources.outputs.VNET_NAME
output NAT_PUBLIC_IP_NAME string = resources.outputs.NAT_PUBLIC_IP_NAME
output VM_NAME string = resources.outputs.VM_NAME
output VM_ADMIN_USERNAME string = resources.outputs.VM_ADMIN_USERNAME
output VM_PRINCIPAL_ID string = resources.outputs.VM_PRINCIPAL_ID
output WORKSPACE_NAME string = resources.outputs.WORKSPACE_NAME
output INSIGHTS_NAME string = resources.outputs.INSIGHTS_NAME