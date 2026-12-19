terraform {
  required_providers {
    azuread = {
      source  = "hashicorp/azuread"
      version = "~> 3.10"
    }
    time = {
      source  = "hashicorp/time"
      version = "~> 0.13"
    }
  }
}

# Reads ARM_TENANT_ID, ARM_CLIENT_ID and ARM_CLIENT_SECRET from the environment
# (load them with scripts/load-env.ps1). That app registration ("terraform")
# needs these Microsoft Graph application permissions, with admin consent:
#   Application.ReadWrite.All, AppRoleAssignment.ReadWrite.All,
#   DelegatedPermissionGrant.ReadWrite.All, Group.ReadWrite.All,
#   User.ReadWrite.All, Policy.Read.All, Policy.ReadWrite.ApplicationConfiguration
provider "azuread" {}

data "azuread_client_config" "current" {}
