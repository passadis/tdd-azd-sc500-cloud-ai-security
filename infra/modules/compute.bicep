param location string
param tags object
param vmName string
param bastionName string
param bastionPublicIpName string
param vmSubnetId string
param bastionSubnetId string
param sshPublicKey string
param adminUsername string
param vmSize string
@description('Requires the subscription feature Microsoft.Compute/EncryptionAtHost to be registered first.')
param enableEncryptionAtHost bool

// v6 and v7 sizes only expose NVMe disks; older generations use SCSI.
var useNvme = endsWith(vmSize, '_v6') || endsWith(vmSize, '_v7')

var cloudInit = '''
#cloud-config
package_update: true
packages:
  - dnsutils
  - curl
  - jq
runcmd:
  # Azure guest patching can hold the apt lock during first boot, so wait for it and retry.
  - [bash, -c, 'for i in $(seq 1 10); do curl -sL https://aka.ms/InstallAzureCLIDeb | bash && break; sleep 30; done; command -v az']
  - curl -sSL -o /tmp/pmp.deb https://packages.microsoft.com/config/ubuntu/22.04/packages-microsoft-prod.deb
  - [bash, -c, 'for i in $(seq 1 20); do apt-get -o DPkg::Lock::Timeout=120 install -y -qq /tmp/pmp.deb && apt-get -o DPkg::Lock::Timeout=120 update -qq && apt-get -o DPkg::Lock::Timeout=120 install -y -qq sqlcmd && break; sleep 15; done; command -v sqlcmd']
'''

resource publicIp 'Microsoft.Network/publicIPAddresses@2024-05-01' = {
  name: bastionPublicIpName
  location: location
  tags: tags
  sku: {
    name: 'Standard'
  }
  properties: {
    publicIPAllocationMethod: 'Static'
  }
}

resource bastion 'Microsoft.Network/bastionHosts@2024-05-01' = {
  name: bastionName
  location: location
  tags: tags
  sku: {
    name: 'Basic'
  }
  properties: {
    ipConfigurations: [
      {
        name: 'configuration'
        properties: {
          subnet: {
            id: bastionSubnetId
          }
          publicIPAddress: {
            id: publicIp.id
          }
        }
      }
    ]
  }
}

resource nic 'Microsoft.Network/networkInterfaces@2024-05-01' = {
  name: '${vmName}-nic'
  location: location
  tags: tags
  properties: {
    enableAcceleratedNetworking: true
    ipConfigurations: [
      {
        name: 'internal'
        properties: {
          subnet: {
            id: vmSubnetId
          }
          privateIPAllocationMethod: 'Dynamic'
        }
      }
    ]
  }
}

resource vm 'Microsoft.Compute/virtualMachines@2024-07-01' = {
  name: vmName
  location: location
  tags: tags
  // Intentionally granted no data-plane roles: its vault reads produce genuine Forbidden audit events.
  identity: {
    type: 'SystemAssigned'
  }
  properties: {
    hardwareProfile: {
      vmSize: vmSize
    }
    // encryptionAtHost is rejected (even when false) unless the subscription feature is registered, so emit it only when enabled.
    securityProfile: union({
      securityType: 'TrustedLaunch'
      uefiSettings: {
        secureBootEnabled: true
        vTpmEnabled: true
      }
    }, enableEncryptionAtHost ? { encryptionAtHost: true } : {})
    osProfile: {
      computerName: vmName
      adminUsername: adminUsername
      customData: base64(cloudInit)
      linuxConfiguration: {
        disablePasswordAuthentication: true
        ssh: {
          publicKeys: [
            {
              path: '/home/${adminUsername}/.ssh/authorized_keys'
              keyData: sshPublicKey
            }
          ]
        }
        patchSettings: {
          patchMode: 'AutomaticByPlatform'
          assessmentMode: 'AutomaticByPlatform'
        }
      }
    }
    storageProfile: union({
      imageReference: {
        publisher: 'Canonical'
        offer: '0001-com-ubuntu-server-jammy'
        sku: '22_04-lts-gen2'
        version: 'latest'
      }
      osDisk: {
        createOption: 'FromImage'
        managedDisk: {
          storageAccountType: 'Standard_LRS'
        }
      }
    }, useNvme ? { diskControllerType: 'NVMe' } : {})
    networkProfile: {
      networkInterfaces: [
        {
          id: nic.id
        }
      ]
    }
    diagnosticsProfile: {
      bootDiagnostics: {
        enabled: true
      }
    }
  }
}

output vmPrincipalId string = vm.identity.principalId
