# Project 5: access review bot, read only in Entra ID.
#
# Entra ID Free has no access reviews (that's Entra ID Governance) and no
# last sign-in date (signInActivity needs P1), so the bot does the reviews
# itself. Here it only reads:
#   User.Read.All          users and whether they are enabled
#   Application.Read.All   the "Northwind ..." apps' app roles and who holds them
# No write permission on purpose: a bot that can grant app roles is a juicy
# machine identity (project 6). Revokes in Entra come out as HR changes or
# manual steps in the campaign report.

locals {
  access_review_graph_roles = ["User.Read.All", "Application.Read.All"]
}

resource "azuread_application" "access_review" {
  # Not "Northwind ...": the bot reviews apps whose names start with that.
  display_name     = "access-review-bot (Northwind lab)"
  sign_in_audience = "AzureADMyOrg"
  owners           = [data.azuread_client_config.current.object_id]

  required_resource_access {
    resource_app_id = data.azuread_service_principal.msgraph.client_id # from one-app.tf
    dynamic "resource_access" {
      for_each = local.access_review_graph_roles
      content {
        id   = data.azuread_service_principal.msgraph.app_role_ids[resource_access.value]
        type = "Role"
      }
    }
  }
}

resource "azuread_service_principal" "access_review" {
  client_id = azuread_application.access_review.client_id
  owners    = [data.azuread_client_config.current.object_id]
}

# Admin consent for the two application permissions.
resource "azuread_app_role_assignment" "access_review" {
  for_each            = toset(local.access_review_graph_roles)
  app_role_id         = data.azuread_service_principal.msgraph.app_role_ids[each.value]
  principal_object_id = azuread_service_principal.access_review.object_id
  resource_object_id  = data.azuread_service_principal.msgraph.object_id
}

# 90-day rotation, 100-day lifetime (project 6's long-lived-secret check
# allows 180 at most; Entra's default is 2 years).
resource "time_rotating" "access_review_secret" {
  rotation_days = 90
}

resource "azuread_application_password" "access_review" {
  application_id = azuread_application.access_review.id
  display_name   = "access-review-bot local .env"
  end_date       = timeadd(time_rotating.access_review_secret.id, "2400h") # 100 days
  rotate_when_changed = {
    rotation = time_rotating.access_review_secret.id
  }
}

# Settings for the access-review-bot app's .env:
#   terraform output -raw access_review_entra_env
output "access_review_entra_env" {
  sensitive = true
  value     = <<-EOT
    ENTRA_TENANT_ID=${data.azuread_client_config.current.tenant_id}
    ENTRA_REVIEW_CLIENT_ID=${azuread_application.access_review.client_id}
    ENTRA_REVIEW_CLIENT_SECRET=${azuread_application_password.access_review.value}
  EOT
}
