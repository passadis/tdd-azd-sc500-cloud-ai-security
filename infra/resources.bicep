targetScope = 'resourceGroup'

// All lab resources. main.bicep creates the resource group and calls this module.

@description('Azure region for all resources.')
param location string = resourceGroup().location

@description('Tags applied to every resource.')
param tags object

@description('Unique token derived from the subscription, environment, region and resource suffix.')
param resourceToken string

@description('Model deployment type for Azure OpenAI.')
@allowed([
  'DataZoneStandard'
  'GlobalStandard'
])
param aiDeploymentType string

@minValue(1)
@description('Model capacity in thousands of tokens per minute.')
param aiModelCapacity int

@description('App Service plan SKU for the support app.')
param appServicePlanSku string
@minLength(36)
@maxLength(36)
@description('Object ID of the presenter: the only allowed app user, the SQL Entra admin and Key Vault Secrets Officer.')
param presenterObjectId string

@minLength(1)
@description('User principal name of the presenter (SQL Entra admin login name).')
param presenterUpn string

@minLength(36)
@maxLength(36)
@description('Client ID of the sign-in app registration.')
param entraClientId string

@minLength(36)
@maxLength(36)
@description('Client ID of the gateway API app registration.')
param gatewayAppId string

@minLength(1)
@description('OpenSSH public key for the lab VM.')
param sshPublicKey string

@minLength(1)
@description('API Management publisher contact email.')
param apimPublisherEmail string

@description('API Management publisher name.')
param apimPublisherName string

@description('Admin username for the lab VM (SSH key authentication only).')
param vmAdminUsername string

@description('Lab VM size.')
param vmSize string

@description('Enable encryption at host on the lab VM.')
param enableEncryptionAtHost bool

@description('Enable Microsoft Defender for SQL on the lab SQL server.')
param enableSqlDefender bool

@secure()
@description('Synthetic canary secret value stored in Key Vault for the detection demo.')
param canarySecretValue string

@description('Deployment timestamp, used for the canary secret expiry.')
param createdAt string

var abbrs = loadJsonContent('./abbreviations.json')
var names = {
  app: '${abbrs.webSitesAppService}sc500-${resourceToken}'
  appPlan: '${abbrs.webServerFarms}sc500-${resourceToken}'
  identity: '${abbrs.managedIdentityUserAssignedIdentities}sc500-${resourceToken}'
  vault: '${abbrs.keyVaultVaults}sc500-${resourceToken}'
  storage: '${abbrs.storageStorageAccounts}sc500${resourceToken}'
  sqlServer: '${abbrs.sqlServers}sc500-${resourceToken}'
  sqlDatabase: '${abbrs.sqlServersDatabases}sc500'
  network: '${abbrs.networkVirtualNetworks}sc500-${resourceToken}'
  nsg: '${abbrs.networkNetworkSecurityGroups}vm-sc500-${resourceToken}'
  apimNsg: '${abbrs.networkNetworkSecurityGroups}apim-sc500-${resourceToken}'
  natGateway: '${abbrs.networkNatGateways}sc500-${resourceToken}'
  natPublicIp: '${abbrs.networkPublicIPAddresses}nat-sc500-${resourceToken}'
  vm: '${abbrs.computeVirtualMachines}sc500-${take(resourceToken, 6)}'
  bastion: '${abbrs.networkBastionHosts}sc500-${resourceToken}'
  bastionPublicIp: '${abbrs.networkPublicIPAddresses}bas-sc500-${resourceToken}'
  apim: '${abbrs.apiManagementService}sc500-${resourceToken}'
  ai: '${abbrs.aiServicesOpenAI}sc500-${resourceToken}'
  modelDeployment: 'support-assistant'
  workspace: '${abbrs.operationalInsightsWorkspaces}sc500-${resourceToken}'
  insights: '${abbrs.insightsComponents}sc500-${resourceToken}'
}
module network './modules/network.bicep' = {
  name: 'network'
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
  params: {
    location: location
    tags: tags
    workspaceName: names.workspace
    insightsName: names.insights
  }
}

module data './modules/data.bicep' = {
  name: 'data'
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
  params: {
    location: location
    tags: tags
    endpointName: '${abbrs.networkPrivateEndpoints}kv-sc500-${resourceToken}'
    targetId: data.outputs.vaultId
    groupId: 'vault'
    subnetId: network.outputs.endpointSubnetId
    networkId: network.outputs.networkId
    dnsZoneName: 'privatelink.vaultcore.azure.net'
  }
}

module storageEndpoint './modules/private-endpoint.bicep' = {
  name: 'endpoint-storage'
  params: {
    location: location
    tags: tags
    endpointName: '${abbrs.networkPrivateEndpoints}blob-sc500-${resourceToken}'
    targetId: data.outputs.storageId
    groupId: 'blob'
    subnetId: network.outputs.endpointSubnetId
    networkId: network.outputs.networkId
    dnsZoneName: 'privatelink.blob.${environment().suffixes.storage}'
  }
}

module sqlEndpoint './modules/private-endpoint.bicep' = {
  name: 'endpoint-sql'
  params: {
    location: location
    tags: tags
    endpointName: '${abbrs.networkPrivateEndpoints}sql-sc500-${resourceToken}'
    targetId: data.outputs.sqlId
    groupId: 'sqlServer'
    subnetId: network.outputs.endpointSubnetId
    networkId: network.outputs.networkId
    dnsZoneName: 'privatelink${environment().suffixes.sqlServerHostname}'
  }
}

module aiEndpoint './modules/private-endpoint.bicep' = {
  name: 'endpoint-ai'
  params: {
    location: location
    tags: tags
    endpointName: '${abbrs.networkPrivateEndpoints}ai-sc500-${resourceToken}'
    targetId: data.outputs.aiId
    groupId: 'account'
    subnetId: network.outputs.endpointSubnetId
    networkId: network.outputs.networkId
    dnsZoneName: 'privatelink.openai.azure.com'
  }
}

module app './modules/application.bicep' = {
  name: 'application'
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
    appServicePlanSku: appServicePlanSku
  }
}

module compute './modules/compute.bicep' = {
  name: 'compute'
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
    vmSize: vmSize
    enableEncryptionAtHost: enableEncryptionAtHost
  }
}

module apiManagement './modules/api-management.bicep' = {
  name: 'api-management'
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
