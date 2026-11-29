param location string
param tags object
param name string
param publisherName string
param publisherEmail string
param subnetId string
param networkId string
param aiName string
param aiEndpoint string
param modelDeploymentName string
param gatewayAppId string
param callerClientId string
param workspaceId string

resource ai 'Microsoft.CognitiveServices/accounts@2024-10-01' existing = {
  name: aiName
}

resource apiManagement 'Microsoft.ApiManagement/service@2024-05-01' = {
  name: name
  location: location
  tags: tags
  sku: {
    name: 'Developer'
    capacity: 1
  }
  identity: {
    type: 'SystemAssigned'
  }
  properties: {
    publisherName: publisherName
    publisherEmail: publisherEmail
    customProperties: {
      'Microsoft.WindowsAzure.ApiManagement.Gateway.Security.Protocols.Tls10': 'false'
      'Microsoft.WindowsAzure.ApiManagement.Gateway.Security.Protocols.Tls11': 'false'
      'Microsoft.WindowsAzure.ApiManagement.Gateway.Security.Backend.Protocols.Tls10': 'false'
      'Microsoft.WindowsAzure.ApiManagement.Gateway.Security.Backend.Protocols.Tls11': 'false'
    }
    virtualNetworkType: 'Internal'
    virtualNetworkConfiguration: {
      subnetResourceId: subnetId
    }
  }
}

resource aiUser 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  scope: ai
  name: guid(ai.id, apiManagement.id, '5e0bd9bd-7b93-4f28-af87-19fc36ad61bd')
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', '5e0bd9bd-7b93-4f28-af87-19fc36ad61bd')
    principalId: apiManagement.identity.principalId
    principalType: 'ServicePrincipal'
  }
}

resource gatewayApi 'Microsoft.ApiManagement/service/apis@2024-05-01' = {
  parent: apiManagement
  name: 'support-openai'
  properties: {
    displayName: 'Support OpenAI'
    apiType: 'http'
    path: 'openai'
    protocols: [
      'https'
    ]
    serviceUrl: '${aiEndpoint}openai'
    subscriptionRequired: false
  }
}

resource gatewayPolicy 'Microsoft.ApiManagement/service/apis/policies@2024-05-01' = {
  parent: gatewayApi
  name: 'policy'
  properties: {
    format: 'rawxml'
    value: replace(replace(replace(loadTextContent('./gateway-policy.xml'), '__TENANT_ID__', tenant().tenantId), '__GATEWAY_APP_ID__', gatewayAppId), '__CALLER_CLIENT_ID__', callerClientId)
  }
}

resource chatCompletion 'Microsoft.ApiManagement/service/apis/operations@2024-05-01' = {
  parent: gatewayApi
  name: 'chat-completions'
  properties: {
    displayName: 'Chat completions'
    method: 'POST'
    urlTemplate: '/deployments/${modelDeploymentName}/chat/completions'
    templateParameters: []
    responses: []
  }
  dependsOn: [
    gatewayPolicy
  ]
}

resource gatewayZone 'Microsoft.Network/privateDnsZones@2024-06-01' = {
  name: '${name}.azure-api.net'
  location: 'global'
  tags: tags
}

resource gatewayLink 'Microsoft.Network/privateDnsZones/virtualNetworkLinks@2024-06-01' = {
  parent: gatewayZone
  name: 'lab-network'
  location: 'global'
  tags: tags
  properties: {
    registrationEnabled: false
    virtualNetwork: {
      id: networkId
    }
  }
}

resource gatewayRecord 'Microsoft.Network/privateDnsZones/A@2024-06-01' = {
  parent: gatewayZone
  name: '@'
  properties: {
    ttl: 300
    aRecords: [
      {
        ipv4Address: apiManagement.properties.privateIPAddresses[0]
      }
    ]
  }
}

resource gatewayDiagnostics 'Microsoft.Insights/diagnosticSettings@2021-05-01-preview' = {
  scope: apiManagement
  name: 'send-gateway-logs-to-workspace'
  properties: {
    workspaceId: workspaceId
    logAnalyticsDestinationType: 'Dedicated'
    logs: [
      {
        category: 'GatewayLogs'
        enabled: true
      }
    ]
  }
}

output name string = apiManagement.name
output privateIp string = apiManagement.properties.privateIPAddresses[0]
