# Project 2: one app, three protocols. The demo app's OIDC and SAML apps in Okta.

locals {
  one_app_urls = [
    "http://localhost:3001",         # local dev
    "https://portal.gilbertobi.com", # through the tunnel
  ]
  one_app_saml_entity_id = "https://portal.gilbertobi.com/saml/okta"
  # Okta posts to sso_url by default. The other URLs are listed as extra ACS
  # URLs that the app may ask for in its AuthnRequest.
  one_app_saml_acs = [for u in local.one_app_urls : "${u}/okta/saml/acs"]
}

# --- OIDC ---------------------------------------------------------------------

resource "okta_app_oauth" "one_app" {
  label                      = "Northwind One App (OIDC)"
  type                       = "web"
  grant_types                = ["authorization_code"]
  response_types             = ["code"]
  token_endpoint_auth_method = "client_secret_post"
  pkce_required              = true
  consent_method             = "TRUSTED"
  issuer_mode                = "ORG_URL"

  redirect_uris             = [for u in local.one_app_urls : "${u}/okta/oidc/callback"]
  post_logout_redirect_uris = [for u in local.one_app_urls : "${u}/"]

  # Sends the user's nw-* groups in the ID token. On the org authorization
  # server this needs the "groups" scope in the sign-in request.
  groups_claim {
    type        = "FILTER"
    filter_type = "REGEX"
    name        = "groups"
    value       = "nw-.*"
  }
}

# --- SAML ---------------------------------------------------------------------

resource "okta_app_saml" "one_app" {
  label         = "Northwind One App (SAML)"
  sso_url       = local.one_app_saml_acs[0]
  recipient     = local.one_app_saml_acs[0]
  destination   = local.one_app_saml_acs[0]
  acs_endpoints = slice(local.one_app_saml_acs, 1, length(local.one_app_saml_acs))
  audience      = local.one_app_saml_entity_id

  subject_name_id_template = "$${user.email}"
  subject_name_id_format   = "urn:oasis:names:tc:SAML:1.1:nameid-format:emailAddress"

  response_signed         = true
  assertion_signed        = true
  signature_algorithm     = "RSA_SHA256"
  digest_algorithm        = "SHA256"
  honor_force_authn       = true
  authn_context_class_ref = "urn:oasis:names:tc:SAML:2.0:ac:classes:PasswordProtectedTransport"

  attribute_statements {
    name      = "email"
    namespace = "urn:oasis:names:tc:SAML:2.0:attrname-format:basic"
    values    = ["user.email"]
  }
  attribute_statements {
    name      = "firstName"
    namespace = "urn:oasis:names:tc:SAML:2.0:attrname-format:basic"
    values    = ["user.firstName"]
  }
  attribute_statements {
    name      = "lastName"
    namespace = "urn:oasis:names:tc:SAML:2.0:attrname-format:basic"
    values    = ["user.lastName"]
  }
  attribute_statements {
    type         = "GROUP"
    name         = "groups"
    namespace    = "urn:oasis:names:tc:SAML:2.0:attrname-format:basic"
    filter_type  = "REGEX"
    filter_value = "nw-.*"
  }
}

# --- Who may sign in --------------------------------------------------------------

# Every pilot user is in nw-role-employee, so that one group unlocks both apps.
resource "okta_app_group_assignments" "one_app_oidc" {
  app_id = okta_app_oauth.one_app.id
  group {
    id = okta_group.role["employee"].id
  }
}

resource "okta_app_group_assignments" "one_app_saml" {
  app_id = okta_app_saml.one_app.id
  group {
    id = okta_group.role["employee"].id
  }
}

# --- Values for the app's .env ----------------------------------------------------

# metadata_url on okta_app_saml is the admin API address (needs an API token),
# so the app gets the public metadata address, built from the entity key (exk...).
output "one_app_env" {
  description = "Paste into the one-app-three-protocols .env (Okta part)."
  sensitive   = true
  value       = <<-EOT
    OKTA_OIDC_ISSUER=https://${var.okta_org_name}.${var.okta_base_url}
    OKTA_OIDC_CLIENT_ID=${okta_app_oauth.one_app.client_id}
    OKTA_OIDC_CLIENT_SECRET=${okta_app_oauth.one_app.client_secret}
    OKTA_SAML_METADATA_URL=https://${var.okta_org_name}.${var.okta_base_url}/app/${okta_app_saml.one_app.entity_key}/sso/saml/metadata
    OKTA_SAML_ENTITY_ID=${local.one_app_saml_entity_id}
  EOT
}
