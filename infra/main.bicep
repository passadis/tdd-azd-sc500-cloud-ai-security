targetScope = 'subscription'

@minLength(1)
@maxLength(40)
@description('azd environment name; used for the resource group name and the azd-env-name tag.')
param environmentName string

// Regions that offer gpt-4.1-mini 2025-04-14 as DataZoneStandard. EU regions process in the EU data zone, US regions in the US data zone.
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

param apimPublisherName string = 'Contoso SC-500 Lab'

param vmAdminUsername string = 'labuser'

@description('Opt-in: requires the Microsoft.Compute/EncryptionAtHost subscription feature to be registered.')
param enableEncryptionAtHost bool = false

@description('Opt-in: enables Microsoft Defender for SQL on the lab SQL server only. Billed per server.')
param enableSqlDefender bool = false

@secure()
@description('Synthetic canary secret value; regenerated on each deployment unless supplied.')
param canarySecretValue string = newGuid()

param createdAt string = utcNow()

var resourceToken = toLower(uniqueString(subscription().id, environmentName, location, resourceSuffix))
var names = {
  resourceGroup: 'rg-${environmentName}'
  app: 'app-sc500-${resourceToken}'
  appPlan: 'asp-sc500-${resourceToken}'
  identity: 'id-sc500-${resourceToken}'
  vault: 'kv-sc500-${resourceToken}'
  storage: 'stsc500${resourceToken}'
  sqlServer: 'sql-sc500-${resourceToken}'
  sqlDatabase: 'sqldb-sc500'
  network: 'vnet-sc500-${resourceToken}'
  nsg: 'nsg-vm-sc500-${resourceToken}'
  apimNsg: 'nsg-apim-sc500-${resourceToken}'
  natGateway: 'nat-sc500-${resourceToken}'
  natPublicIp: 'pip-nat-sc500-${resourceToken}'
  vm: 'vm-sc500-${take(resourceToken, 6)}'
  bastion: 'bas-sc500-${resourceToken}'
  bastionPublicIp: 'pip-bas-sc500-${resourceToken}'
  apim: 'apim-sc500-${resourceToken}'
  ai: 'ai-sc500-${resourceToken}'
  modelDeployment: 'support-assistant'
  workspace: 'log-sc500-${resourceToken}'
  insights: 'appi-sc500-${resourceToken}'
}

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
  name: names.resourceGroup
  location: location
  tags: tags
}

module network './modules/network.bicep' = {
  name: 'network'
  scope: resourceGroup
  params: {
    location: location
    tags: tags
    networkName: names.network
    nsgName: names.nsg
    natGatewayName: names.natGateway
    natPublicIpName: names.natPublicIp
    apimNsgName: names.apimNsg
  }
}

module monitoring './modules/monitoring.bicep' = {
  name: 'monitoring'
  scope: resourceGroup
  params: {
    location: location
    tags: tags
    workspaceName: names.workspace
    insightsName: names.insights
  }
}

module data './modules/data.bicep' = {
  name: 'data'
  scope: resourceGroup
  params: {
    location: location
    tags: tags
    vaultName: names.vault
    storageName: names.storage
    sqlServerName: names.sqlServer
    sqlDatabaseName: names.sqlDatabase
    aiName: names.ai
    modelDeploymentName: names.modelDeployment
    aiDeploymentType: aiDeploymentType
    aiModelCapacity: aiModelCapacity
    sqlAdminObjectId: presenterObjectId
    sqlAdminName: presenterUpn
    workspaceId: monitoring.outputs.workspaceId
    enableSqlDefender: enableSqlDefender
    securityAlertEmail: apimPublisherEmail
    canarySecretValue: canarySecretValue
    // Outlives a 15-day lab block with margin.
    canarySecretExpiry: dateTimeToEpoch(dateTimeAdd(createdAt, 'P30D'))
  }
}

module vaultRole './modules/role-assignments.bicep' = {
  name: 'vault-presenter-role'
  scope: resourceGroup
  params: {
    vaultName: names.vault
    deployerObjectId: presenterObjectId
  }
  dependsOn: [
    data
  ]
}

module vaultEndpoint './modules/private-endpoint.bicep' = {
  name: 'endpoint-vault'
  scope: resourceGroup
  params: {
    location: location
    tags: tags
    endpointName: 'pe-kv-sc500-${resourceToken}'
    targetId: data.outputs.vaultId
    groupId: 'vault'
    subnetId: network.outputs.endpointSubnetId
    networkId: network.outputs.networkId
    dnsZoneName: 'privatelink.vaultcore.azure.net'
  }
}

module storageEndpoint './modules/private-endpoint.bicep' = {
  name: 'endpoint-storage'
  scope: resourceGroup
  params: {
    location: location
    tags: tags
    endpointName: 'pe-blob-sc500-${resourceToken}'
    targetId: data.outputs.storageId
    groupId: 'blob'
    subnetId: network.outputs.endpointSubnetId
    networkId: network.outputs.networkId
    dnsZoneName: 'privatelink.blob.${environment().suffixes.storage}'
  }
}

module sqlEndpoint './modules/private-endpoint.bicep' = {
  name: 'endpoint-sql'
  scope: resourceGroup
  params: {
    location: location
    tags: tags
    endpointName: 'pe-sql-sc500-${resourceToken}'
    targetId: data.outputs.sqlId
    groupId: 'sqlServer'
    subnetId: network.outputs.endpointSubnetId
    networkId: network.outputs.networkId
    dnsZoneName: 'privatelink${environment().suffixes.sqlServerHostname}'
  }
}

module aiEndpoint './modules/private-endpoint.bicep' = {
  name: 'endpoint-ai'
  scope: resourceGroup
  params: {
    location: location
    tags: tags
    endpointName: 'pe-ai-sc500-${resourceToken}'
    targetId: data.outputs.aiId
    groupId: 'account'
    subnetId: network.outputs.endpointSubnetId
    networkId: network.outputs.networkId
    dnsZoneName: 'privatelink.openai.azure.com'
  }
}

module app './modules/application.bicep' = {
  name: 'application'
  scope: resourceGroup
  params: {
    location: location
    tags: tags
    planName: names.appPlan
    appName: names.app
    identityName: names.identity
    subnetId: network.outputs.appSubnetId
    gatewayEndpoint: 'https://${names.apim}.azure-api.net/'
    gatewayAppId: gatewayAppId
    modelDeploymentName: data.outputs.modelName
    insightsConnectionString: monitoring.outputs.insightsConnectionString
    insightsName: names.insights
    workspaceId: monitoring.outputs.workspaceId
    entraClientId: entraClientId
    presenterObjectId: presenterObjectId
  }
}

module compute './modules/compute.bicep' = {
  name: 'compute'
  scope: resourceGroup
  params: {
    location: location
    tags: tags
    vmName: names.vm
    bastionName: names.bastion
    bastionPublicIpName: names.bastionPublicIp
    vmSubnetId: network.outputs.vmSubnetId
    bastionSubnetId: network.outputs.bastionSubnetId
    sshPublicKey: sshPublicKey
    adminUsername: vmAdminUsername
    enableEncryptionAtHost: enableEncryptionAtHost
  }
}

module apiManagement './modules/api-management.bicep' = {
  name: 'api-management'
  scope: resourceGroup
  params: {
    location: location
    tags: tags
    name: names.apim
    publisherName: apimPublisherName
    publisherEmail: apimPublisherEmail
    subnetId: network.outputs.apimSubnetId
    networkId: network.outputs.networkId
    aiName: names.ai
    aiEndpoint: data.outputs.aiEndpoint
    modelDeploymentName: data.outputs.modelName
    gatewayAppId: gatewayAppId
    callerClientId: app.outputs.identityClientId
    workspaceId: monitoring.outputs.workspaceId
  }
}

output AZURE_RESOURCE_GROUP string = resourceGroup.name
output APP_NAME string = app.outputs.appName
output APP_URL string = app.outputs.appUrl
output APP_IDENTITY_NAME string = names.identity
output APP_IDENTITY_PRINCIPAL_ID string = app.outputs.identityPrincipalId
output APP_IDENTITY_CLIENT_ID string = app.outputs.identityClientId
output APIM_NAME string = apiManagement.outputs.name
output GATEWAY_PRIVATE_IP string = apiManagement.outputs.privateIp
output AI_NAME string = names.ai
output AI_MODEL_DEPLOYMENT string = data.outputs.modelName
output VAULT_NAME string = names.vault
output STORAGE_NAME string = names.storage
output SQL_SERVER_NAME string = names.sqlServer
output SQL_DATABASE_NAME string = names.sqlDatabase
output VNET_NAME string = names.network
output NAT_PUBLIC_IP_NAME string = names.natPublicIp
output VM_NAME string = names.vm
output VM_ADMIN_USERNAME string = vmAdminUsername
output VM_PRINCIPAL_ID string = compute.outputs.vmPrincipalId
output WORKSPACE_NAME string = monitoring.outputs.workspaceName
output INSIGHTS_NAME string = names.insights
