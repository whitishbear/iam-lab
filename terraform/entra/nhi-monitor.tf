# Project 6: NHI monitor, read only in Entra ID.
#
# Application.Read.All lets the monitor list every app registration and
# service principal, their client secrets and certificates (dates and hints,
# never the values), their owners, and the API permissions granted to them.
# That is the whole machine-identity picture of the tenant, on Entra ID Free.
#
# What Free can't give: when a service principal last signed in
# (servicePrincipalSignInActivities needs P1), so "dormant" is Keycloak and
# Okta only.
#
# No write permission on purpose. The monitor will flag your own "terraform"
# app registration as critical: Application.ReadWrite.All plus
# AppRoleAssignment.ReadWrite.All let an app grant itself any permission,
# which is a path to Global Administrator. That finding is the point.

resource "azuread_application" "nhi_monitor" {
  display_name     = "nhi-monitor (Northwind lab)"
  sign_in_audience = "AzureADMyOrg"
  owners           = [data.azuread_client_config.current.object_id]

  required_resource_access {
    resource_app_id = data.azuread_service_principal.msgraph.client_id # from one-app.tf
    resource_access {
      id   = data.azuread_service_principal.msgraph.app_role_ids["Application.Read.All"]
      type = "Role"
    }
  }
}

resource "azuread_service_principal" "nhi_monitor" {
  client_id = azuread_application.nhi_monitor.client_id
  owners    = [data.azuread_client_config.current.object_id]
}

# Admin consent.
resource "azuread_app_role_assignment" "nhi_monitor" {
  app_role_id         = data.azuread_service_principal.msgraph.app_role_ids["Application.Read.All"]
  principal_object_id = azuread_service_principal.nhi_monitor.object_id
  resource_object_id  = data.azuread_service_principal.msgraph.object_id
}

# 90 days, so the monitor's own secret shows up in its "expiring" check
# before it breaks.
resource "time_rotating" "nhi_monitor_secret" {
  rotation_days = 90
}

resource "azuread_application_password" "nhi_monitor" {
  application_id = azuread_application.nhi_monitor.id
  display_name   = "nhi-monitor local .env"
  end_date       = timeadd(time_rotating.nhi_monitor_secret.id, "2400h") # 100 days
  rotate_when_changed = {
    rotation = time_rotating.nhi_monitor_secret.id
  }
}

# Settings for the nhi-monitor app's .env:
#   terraform output -raw nhi_monitor_entra_env
output "nhi_monitor_entra_env" {
  sensitive = true
  value     = <<-EOT
    ENTRA_TENANT_ID=${data.azuread_client_config.current.tenant_id}
    ENTRA_MONITOR_CLIENT_ID=${azuread_application.nhi_monitor.client_id}
    ENTRA_MONITOR_CLIENT_SECRET=${azuread_application_password.nhi_monitor.value}
  EOT
}
