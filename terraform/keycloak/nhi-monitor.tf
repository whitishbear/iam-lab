# Project 6: non-human identity (NHI) monitor.
#
# Machine identities outnumber people, and nobody reviews them every quarter.
# The monitor finds every client and service account in the realm, checks each
# one against a declared inventory (owner, purpose, permissions, rotation),
# and watches how they sign in, minute by minute.
#
# Two clients, so the long-running monitor holds no write rights:
#
#   nhi-monitor   Runs all the time (client credentials). Read only:
#                   view-clients  every client, its settings and its secret's age
#                   view-users    service account users and their roles
#                   view-events   CLIENT_LOGIN / CLIENT_LOGIN_ERROR (who used
#                                 which secret, when, from where)
#                 Careful: in Keycloak, view-clients also returns every client
#                 secret in clear text (tested on 26.6.3). "Read only" is not
#                 "harmless": the monitor is itself a crown-jewel NHI, and it
#                 watches itself like every other one.
#
#   nhi-rotator   Used only by the CLI, after you type yes: rotates a client
#                 secret or disables a client (kill switch). manage-clients.
#                 Its secret lives in a separate file (.env.rotator), never in
#                 the running container.

resource "keycloak_openid_client" "nhi_monitor" {
  realm_id    = keycloak_realm.northwind.id
  client_id   = "nhi-monitor"
  name        = "NHI monitor (project 6)"
  description = "Machine client: discovers and watches machine identities. Read only."

  access_type                  = "CONFIDENTIAL"
  service_accounts_enabled     = true
  standard_flow_enabled        = false
  implicit_flow_enabled        = false
  direct_access_grants_enabled = false

  access_token_lifespan = "300"
}

resource "keycloak_openid_client_service_account_role" "nhi_monitor" {
  for_each                = toset(["view-clients", "view-users", "view-events"])
  realm_id                = keycloak_realm.northwind.id
  service_account_user_id = keycloak_openid_client.nhi_monitor.service_account_user_id
  client_id               = data.keycloak_openid_client.realm_management.id # from jml.tf
  role                    = each.value
}

resource "keycloak_client_scope_assignments" "nhi_monitor" {
  realm_id        = keycloak_realm.northwind.id
  client_id       = keycloak_openid_client.nhi_monitor.id
  default_scopes  = ["basic"]
  optional_scopes = []
}

resource "keycloak_openid_client" "nhi_rotator" {
  realm_id    = keycloak_realm.northwind.id
  client_id   = "nhi-rotator"
  name        = "NHI rotator (project 6)"
  description = "Machine client: rotates client secrets and disables clients, only from the CLI after a yes."

  access_type                  = "CONFIDENTIAL"
  service_accounts_enabled     = true
  standard_flow_enabled        = false
  implicit_flow_enabled        = false
  direct_access_grants_enabled = false

  access_token_lifespan = "120" # used for one command at a time
}

resource "keycloak_openid_client_service_account_role" "nhi_rotator" {
  for_each                = toset(["manage-clients"])
  realm_id                = keycloak_realm.northwind.id
  service_account_user_id = keycloak_openid_client.nhi_rotator.service_account_user_id
  client_id               = data.keycloak_openid_client.realm_management.id
  role                    = each.value
}

resource "keycloak_client_scope_assignments" "nhi_rotator" {
  realm_id        = keycloak_realm.northwind.id
  client_id       = keycloak_openid_client.nhi_rotator.id
  default_scopes  = ["basic"]
  optional_scopes = []
}

# Rotating a secret outside Terraform is fine: Terraform reads the client
# secret back from Keycloak on the next plan, updates its state and shows
# No changes (tested). Outputs such as jml_env then carry the new secret.

# Settings for the nhi-monitor app:
#   terraform output -raw nhi_monitor_env   -> .env
#   terraform output -raw nhi_rotator_env   -> .env.rotator
output "nhi_monitor_env" {
  sensitive = true
  value     = <<-EOT
    KEYCLOAK_ISSUER=${trimsuffix(var.keycloak_public_url, "/")}/realms/${keycloak_realm.northwind.realm}
    KEYCLOAK_ADMIN_URL=${trimsuffix(var.keycloak_public_url, "/")}/admin/realms/${keycloak_realm.northwind.realm}
    MONITOR_CLIENT_ID=${keycloak_openid_client.nhi_monitor.client_id}
    MONITOR_CLIENT_SECRET=${keycloak_openid_client.nhi_monitor.client_secret}
  EOT
}

output "nhi_rotator_env" {
  sensitive = true
  value     = <<-EOT
    ROTATOR_CLIENT_ID=${keycloak_openid_client.nhi_rotator.client_id}
    ROTATOR_CLIENT_SECRET=${keycloak_openid_client.nhi_rotator.client_secret}
  EOT
}
