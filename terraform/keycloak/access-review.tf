# Project 5: access review bot.
#
# Two clients, so the web page that reviewers sign in to holds no admin rights:
#
#   access-review      Reviewers (managers and role owners) sign in here
#                      (code flow + PKCE) to keep or revoke access.
#   access-review-bot  Machine client (client credentials, no user). It reads
#                      users, roles, groups and sign-in events, and carries out
#                      the revokes a reviewer decided.
#
# Entra ID Free has no access reviews and no last sign-in date (signInActivity
# needs P1), so the bot keeps its own evidence: Keycloak's sign-in events say
# when each person last signed in, and admin events say who granted a role by
# hand and when.

locals {
  review_urls = [
    "http://localhost:3007",         # local dev
    "https://review.gilbertobi.com", # through the tunnel
  ]
}

# --- Evidence: sign-in and admin events -------------------------------------
# Kept for 400 days, so a quarterly review can always look back 90 days and a
# yearly audit can see a full year. CLIENT_LOGIN (machine sign-ins) and
# CLIENT_LOGIN_ERROR (a wrong or old client secret) are for project 6.

resource "keycloak_realm_events" "northwind" {
  realm_id = keycloak_realm.northwind.id

  events_enabled    = true
  events_expiration = 34560000 # seconds = 400 days
  enabled_event_types = [
    "LOGIN",
    "LOGIN_ERROR",
    "CLIENT_LOGIN",
    "CLIENT_LOGIN_ERROR", # project 6: old or stolen secrets being tried
    "LOGOUT",
  ]

  admin_events_enabled         = true
  admin_events_details_enabled = true # the roles granted, not just "something changed"

  events_listeners = ["jboss-logging"]
}

# --- Reviewers' sign-in ------------------------------------------------------

resource "keycloak_openid_client" "access_review" {
  realm_id    = keycloak_realm.northwind.id
  client_id   = "access-review"
  name        = "Northwind access review"
  description = "Project 5: reviewers sign in to keep or revoke access."

  access_type                  = "CONFIDENTIAL"
  standard_flow_enabled        = true
  implicit_flow_enabled        = false
  direct_access_grants_enabled = false
  pkce_code_challenge_method   = "S256"

  valid_redirect_uris             = [for u in local.review_urls : "${u}/callback"]
  valid_post_logout_redirect_uris = [for u in local.review_urls : "${u}/"]
  web_origins                     = []

  access_token_lifespan = "300"
}

# --- The bot -----------------------------------------------------------------

resource "keycloak_openid_client" "access_review_bot" {
  realm_id    = keycloak_realm.northwind.id
  client_id   = "access-review-bot"
  name        = "Access review bot (project 5)"
  description = "Machine client: collects access and evidence, carries out revokes. No user sign-in."

  access_type                  = "CONFIDENTIAL"
  service_accounts_enabled     = true
  standard_flow_enabled        = false
  implicit_flow_enabled        = false
  direct_access_grants_enabled = false

  access_token_lifespan = "300"
}

# view-users:   users, groups, role mappings
# view-events:  sign-in events and admin events (the evidence)
# manage-users: remove a role or a group, disable an account (only after a
#               reviewer said revoke and you typed yes)
resource "keycloak_openid_client_service_account_role" "access_review_bot" {
  for_each                = toset(["view-users", "view-events", "manage-users"])
  realm_id                = keycloak_realm.northwind.id
  service_account_user_id = keycloak_openid_client.access_review_bot.service_account_user_id
  client_id               = data.keycloak_openid_client.realm_management.id # from jml.tf
  role                    = each.value
}

resource "keycloak_client_scope_assignments" "access_review_bot" {
  realm_id        = keycloak_realm.northwind.id
  client_id       = keycloak_openid_client.access_review_bot.id
  default_scopes  = ["basic"]
  optional_scopes = []
}

# Settings for the access-review-bot app's .env:
#   terraform output -raw access_review_env
output "access_review_env" {
  sensitive = true
  value     = <<-EOT
    KEYCLOAK_ISSUER=${trimsuffix(var.keycloak_public_url, "/")}/realms/${keycloak_realm.northwind.realm}
    KEYCLOAK_ADMIN_URL=${trimsuffix(var.keycloak_public_url, "/")}/admin/realms/${keycloak_realm.northwind.realm}
    REVIEW_CLIENT_ID=${keycloak_openid_client.access_review.client_id}
    REVIEW_CLIENT_SECRET=${keycloak_openid_client.access_review.client_secret}
    BOT_CLIENT_ID=${keycloak_openid_client.access_review_bot.client_id}
    BOT_CLIENT_SECRET=${keycloak_openid_client.access_review_bot.client_secret}
  EOT
}
