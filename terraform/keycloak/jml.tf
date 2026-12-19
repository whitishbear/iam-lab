# Project 1: joiner, mover, leaver with a custom SCIM server.
#
# jml-sync is a machine client (OAuth 2.0 client credentials, no user). It:
#   - reads Northwind users, groups and roles from Keycloak's admin API,
#   - emails joiners a set-password link and signs leavers out everywhere,
#   - calls the SCIM server with an access token that carries
#     aud = https://scim.gilbertobi.com and scope = scim.
# The SCIM server accepts only tokens with that audience and scope.

locals {
  scim_audience = "https://scim.gilbertobi.com"
}

resource "keycloak_openid_client" "jml_sync" {
  realm_id    = keycloak_realm.northwind.id
  client_id   = "jml-sync"
  name        = "JML sync (project 1)"
  description = "Machine client: Keycloak to SCIM provisioning. No user sign-in."

  access_type                  = "CONFIDENTIAL"
  service_accounts_enabled     = true
  standard_flow_enabled        = false
  implicit_flow_enabled        = false
  direct_access_grants_enabled = false

  access_token_lifespan = "300"
}

# Only what the sync needs from the admin API: read users, groups and roles;
# send the welcome email; sign a leaver out.
# The realm id goes through terraform_data so that an unrelated realm change
# (for example SMTP settings) doesn't defer this lookup and replace the roles.
resource "terraform_data" "realm_id" {
  input = keycloak_realm.northwind.id
}

data "keycloak_openid_client" "realm_management" {
  realm_id  = terraform_data.realm_id.output
  client_id = "realm-management"
}

resource "keycloak_openid_client_service_account_role" "jml_sync" {
  for_each                = toset(["view-users", "manage-users"])
  realm_id                = keycloak_realm.northwind.id
  service_account_user_id = keycloak_openid_client.jml_sync.service_account_user_id
  client_id               = data.keycloak_openid_client.realm_management.id
  role                    = each.value
}

# The "scim" scope, given to jml-sync by default, puts the SCIM server in the
# token's audience.
resource "keycloak_openid_client_scope" "scim" {
  realm_id               = keycloak_realm.northwind.id
  name                   = "scim"
  description            = "Provision users and groups to the Northwind SCIM server."
  include_in_token_scope = true
}

resource "keycloak_openid_audience_protocol_mapper" "scim" {
  realm_id                 = keycloak_realm.northwind.id
  client_scope_id          = keycloak_openid_client_scope.scim.id
  name                     = "scim-audience"
  included_custom_audience = local.scim_audience
  add_to_id_token          = false
  add_to_access_token      = true
}

resource "keycloak_client_scope_assignments" "jml_sync" {
  realm_id  = keycloak_realm.northwind.id
  client_id = keycloak_openid_client.jml_sync.id
  default_scopes = [
    "basic", # sub claim
    keycloak_openid_client_scope.scim.name,
  ]
  optional_scopes = []
}

# Settings for the jml-scim app's .env:
#   terraform output -raw jml_env
output "jml_env" {
  sensitive = true
  value     = <<-EOT
    KEYCLOAK_ISSUER=${trimsuffix(var.keycloak_public_url, "/")}/realms/${keycloak_realm.northwind.realm}
    KEYCLOAK_ADMIN_URL=${trimsuffix(var.keycloak_public_url, "/")}/admin/realms/${keycloak_realm.northwind.realm}
    JML_CLIENT_ID=${keycloak_openid_client.jml_sync.client_id}
    JML_CLIENT_SECRET=${keycloak_openid_client.jml_sync.client_secret}
    SCIM_AUDIENCE=${local.scim_audience}
  EOT
}
