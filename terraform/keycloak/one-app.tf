# Project 2: one app, three protocols.
# The same demo app signs in to Keycloak twice: once with OIDC, once with SAML.
# Okta and Entra ID get the same pair in terraform/okta and terraform/entra.

locals {
  one_app_urls = [
    "http://localhost:3001",         # local dev
    "https://portal.gilbertobi.com", # through the tunnel
  ]
  # The SAML entity ID is a name, not a URL the browser visits. It stays the
  # same wherever the app runs, so each IdP has one SAML client.
  one_app_saml_entity_id = "https://portal.gilbertobi.com/saml/keycloak"
}

# --- OIDC ---------------------------------------------------------------------

resource "keycloak_openid_client" "one_app" {
  realm_id    = keycloak_realm.northwind.id
  client_id   = "one-app-oidc"
  name        = "One App (OIDC)"
  description = "Project 2 demo app, OpenID Connect sign-in."

  access_type                  = "CONFIDENTIAL"
  standard_flow_enabled        = true
  implicit_flow_enabled        = false
  direct_access_grants_enabled = false
  pkce_code_challenge_method   = "S256"

  valid_redirect_uris             = [for u in local.one_app_urls : "${u}/keycloak/oidc/callback"]
  valid_post_logout_redirect_uris = [for u in local.one_app_urls : "${u}/"]
  web_origins                     = []
}

# Department groups as a flat "groups" claim, e.g. ["EPD"].
resource "keycloak_openid_group_membership_protocol_mapper" "one_app_groups" {
  realm_id   = keycloak_realm.northwind.id
  client_id  = keycloak_openid_client.one_app.id
  name       = "groups"
  claim_name = "groups"
  full_path  = false
}

# Realm roles as a flat "roles" claim, e.g. ["employee", "manager"].
resource "keycloak_openid_user_realm_role_protocol_mapper" "one_app_roles" {
  realm_id    = keycloak_realm.northwind.id
  client_id   = keycloak_openid_client.one_app.id
  name        = "roles"
  claim_name  = "roles"
  multivalued = true
}

# --- SAML ---------------------------------------------------------------------

resource "keycloak_saml_client" "one_app" {
  realm_id    = keycloak_realm.northwind.id
  client_id   = local.one_app_saml_entity_id
  name        = "One App (SAML)"
  description = "Project 2 demo app, SAML 2.0 sign-in."

  # Keycloak signs the whole response and the assertion inside it.
  sign_documents  = true
  sign_assertions = true
  # The app does not sign its AuthnRequests (no SP key in this lab).
  # Keycloak still only posts to an ACS URL listed below.
  client_signature_required = false
  encrypt_assertions        = false

  name_id_format          = "email"
  force_name_id_format    = true
  force_post_binding      = true
  include_authn_statement = true
  front_channel_logout    = false

  valid_redirect_uris = [for u in local.one_app_urls : "${u}/keycloak/saml/acs"]
}

resource "keycloak_saml_user_property_protocol_mapper" "one_app" {
  for_each = {
    email     = "email"
    firstName = "firstName"
    lastName  = "lastName"
  }
  realm_id                   = keycloak_realm.northwind.id
  client_id                  = keycloak_saml_client.one_app.id
  name                       = each.key
  user_property              = each.value
  saml_attribute_name        = each.key
  saml_attribute_name_format = "Basic"
}

resource "keycloak_generic_protocol_mapper" "one_app_saml_groups" {
  realm_id        = keycloak_realm.northwind.id
  client_id       = keycloak_saml_client.one_app.id
  name            = "groups"
  protocol        = "saml"
  protocol_mapper = "saml-group-membership-mapper"
  config = {
    "attribute.name"       = "groups"
    "attribute.nameformat" = "Basic"
    "friendly.name"        = "groups"
    "full.path"            = "false"
    "single"               = "true"
  }
}

# One "roles" attribute holding every role. Keycloak's built-in "role_list"
# scope sends one "Role" attribute per role instead, which node-saml collapses
# to the last value, and Keycloak applies only one role list mapper per client.
# So the client drops that scope and uses this mapper.
resource "keycloak_saml_client_default_scopes" "one_app" {
  realm_id       = keycloak_realm.northwind.id
  client_id      = keycloak_saml_client.one_app.id
  default_scopes = []
}

resource "keycloak_generic_protocol_mapper" "one_app_saml_roles" {
  realm_id        = keycloak_realm.northwind.id
  client_id       = keycloak_saml_client.one_app.id
  name            = "roles"
  protocol        = "saml"
  protocol_mapper = "saml-role-list-mapper"
  config = {
    "attribute.name"       = "roles"
    "attribute.nameformat" = "Basic"
    "friendly.name"        = "roles"
    "single"               = "true"
  }
}

# --- Values for the app's .env --------------------------------------------------

output "one_app_env" {
  description = "Paste into the one-app-three-protocols .env (Keycloak part)."
  sensitive   = true
  value       = <<-EOT
    KEYCLOAK_OIDC_ISSUER=${trimsuffix(var.keycloak_public_url, "/")}/realms/${keycloak_realm.northwind.realm}
    KEYCLOAK_OIDC_CLIENT_ID=${keycloak_openid_client.one_app.client_id}
    KEYCLOAK_OIDC_CLIENT_SECRET=${keycloak_openid_client.one_app.client_secret}
    KEYCLOAK_SAML_METADATA_URL=${trimsuffix(var.keycloak_public_url, "/")}/realms/${keycloak_realm.northwind.realm}/protocol/saml/descriptor
    KEYCLOAK_SAML_ENTITY_ID=${keycloak_saml_client.one_app.client_id}
  EOT
}

variable "keycloak_public_url" {
  description = "Keycloak's public address, as apps and browsers see it (KC_HOSTNAME)."
  type        = string
  default     = "https://sso.gilbertobi.com"
}
