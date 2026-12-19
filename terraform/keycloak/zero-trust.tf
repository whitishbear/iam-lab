# Project 4: zero trust API gateway ("Northwind Expenses").
#
#   browser --cookie--> expenses-gateway --user token--> expenses-api --exchanged token (DPoP)--> payments-api
#
#   expenses-gateway  Signs the user in (code flow + PKCE) and keeps the tokens
#                     server side. The browser only gets an HttpOnly cookie.
#                     Forwards the user's access token (audience expenses-api,
#                     from the "expenses" scope) to the expenses API.
#   expenses-api      Accepts only that token. To pay an approved expense it
#                     exchanges it (RFC 8693) for a new one: audience
#                     payments-api, scope payments.write, same user, bound to
#                     its own DPoP key (RFC 9449).
#   payments-api      Moves money, so it accepts only DPoP-bound tokens.
#   finance-batch     Machine client (client credentials + DPoP) that reads payments.
#
# Step-up (RFC 9470): acr "silver" = password, "gold" = password + one-time code.
# Approving more than 1,000 needs gold, and gold expires after 5 minutes.
#
# Two Keycloak 26.6 limits shape this (see the gateway repo's docs/design.md):
#   - a DPoP-bound token can't be exchanged, so DPoP sits on the hop after the
#     exchange (the one that moves money), not on the browser's token;
#   - an exchanged token doesn't keep the user's acr, so step-up is checked on
#     the user's own token, by expenses-api.

locals {
  expenses_urls = [
    "http://localhost:3004",           # local dev
    "https://expenses.gilbertobi.com", # through the tunnel
  ]
  zt_issuer = "${trimsuffix(var.keycloak_public_url, "/")}/realms/${keycloak_realm.northwind.realm}"
}

# --- Step-up sign-in flow -------------------------------------------------------
# Level 1 (silver): username + password. Level 2 (gold): adds an OTP code.
# A user with no authenticator app is asked to set one up the first time.

resource "keycloak_authentication_flow" "step_up" {
  realm_id    = keycloak_realm.northwind.id
  alias       = "browser-step-up"
  description = "Browser sign-in with levels of authentication (project 4)."
}

resource "keycloak_authentication_execution" "step_up_cookie" {
  realm_id          = keycloak_realm.northwind.id
  parent_flow_alias = keycloak_authentication_flow.step_up.alias
  authenticator     = "auth-cookie"
  requirement       = "ALTERNATIVE"
  priority          = 10
}

resource "keycloak_authentication_subflow" "step_up_forms" {
  realm_id          = keycloak_realm.northwind.id
  parent_flow_alias = keycloak_authentication_flow.step_up.alias
  alias             = "browser-step-up-forms"
  provider_id       = "basic-flow"
  requirement       = "ALTERNATIVE"
  priority          = 20
}

# Level 1
resource "keycloak_authentication_subflow" "step_up_level1" {
  realm_id          = keycloak_realm.northwind.id
  parent_flow_alias = keycloak_authentication_subflow.step_up_forms.alias
  alias             = "browser-step-up-level-1"
  provider_id       = "basic-flow"
  requirement       = "CONDITIONAL"
  priority          = 10
}

resource "keycloak_authentication_execution" "step_up_level1_condition" {
  realm_id          = keycloak_realm.northwind.id
  parent_flow_alias = keycloak_authentication_subflow.step_up_level1.alias
  authenticator     = "conditional-level-of-authentication"
  requirement       = "REQUIRED"
  priority          = 10
}

resource "keycloak_authentication_execution_config" "step_up_level1_condition" {
  realm_id     = keycloak_realm.northwind.id
  execution_id = keycloak_authentication_execution.step_up_level1_condition.id
  alias        = "level-1-silver"
  config = {
    "loa-condition-level" = "1"
    "loa-max-age"         = "36000" # 10 hours, the length of an SSO session
  }
}

resource "keycloak_authentication_execution" "step_up_password" {
  realm_id          = keycloak_realm.northwind.id
  parent_flow_alias = keycloak_authentication_subflow.step_up_level1.alias
  authenticator     = "auth-username-password-form"
  requirement       = "REQUIRED"
  priority          = 20
}

# Level 2
resource "keycloak_authentication_subflow" "step_up_level2" {
  realm_id          = keycloak_realm.northwind.id
  parent_flow_alias = keycloak_authentication_subflow.step_up_forms.alias
  alias             = "browser-step-up-level-2"
  provider_id       = "basic-flow"
  requirement       = "CONDITIONAL"
  priority          = 20
}

resource "keycloak_authentication_execution" "step_up_level2_condition" {
  realm_id          = keycloak_realm.northwind.id
  parent_flow_alias = keycloak_authentication_subflow.step_up_level2.alias
  authenticator     = "conditional-level-of-authentication"
  requirement       = "REQUIRED"
  priority          = 10
}

resource "keycloak_authentication_execution_config" "step_up_level2_condition" {
  realm_id     = keycloak_realm.northwind.id
  execution_id = keycloak_authentication_execution.step_up_level2_condition.id
  alias        = "level-2-gold"
  config = {
    "loa-condition-level" = "2"
    "loa-max-age"         = "300" # gold lasts 5 minutes, then the code is asked again
  }
}

resource "keycloak_authentication_execution" "step_up_otp" {
  realm_id          = keycloak_realm.northwind.id
  parent_flow_alias = keycloak_authentication_subflow.step_up_level2.alias
  authenticator     = "auth-otp-form"
  requirement       = "REQUIRED"
  priority          = 20
}

# --- Client scopes: one per API, each adds its API to the token audience -------

resource "keycloak_openid_client_scope" "expenses" {
  realm_id               = keycloak_realm.northwind.id
  name                   = "expenses"
  description            = "Call the Northwind Expenses API."
  include_in_token_scope = true
}

resource "keycloak_openid_audience_protocol_mapper" "expenses" {
  realm_id                 = keycloak_realm.northwind.id
  client_scope_id          = keycloak_openid_client_scope.expenses.id
  name                     = "expenses-api-audience"
  included_client_audience = keycloak_openid_client.expenses_api.client_id
  add_to_id_token          = false
  add_to_access_token      = true
}

resource "keycloak_openid_client_scope" "payments_write" {
  realm_id               = keycloak_realm.northwind.id
  name                   = "payments.write"
  description            = "Schedule a payment for an approved expense."
  include_in_token_scope = true
}

resource "keycloak_openid_audience_protocol_mapper" "payments_write" {
  realm_id                 = keycloak_realm.northwind.id
  client_scope_id          = keycloak_openid_client_scope.payments_write.id
  name                     = "payments-api-audience"
  included_client_audience = keycloak_openid_client.payments_api.client_id
  add_to_id_token          = false
  add_to_access_token      = true
}

resource "keycloak_openid_client_scope" "payments_read" {
  realm_id               = keycloak_realm.northwind.id
  name                   = "payments.read"
  description            = "List scheduled payments."
  include_in_token_scope = true
}

resource "keycloak_openid_audience_protocol_mapper" "payments_read" {
  realm_id                 = keycloak_realm.northwind.id
  client_scope_id          = keycloak_openid_client_scope.payments_read.id
  name                     = "payments-api-audience"
  included_client_audience = keycloak_openid_client.payments_api.client_id
  add_to_id_token          = false
  add_to_access_token      = true
}

# --- Clients -------------------------------------------------------------------

resource "keycloak_openid_client" "expenses_gateway" {
  realm_id    = keycloak_realm.northwind.id
  client_id   = "expenses-gateway"
  name        = "Northwind Expenses (gateway)"
  description = "Project 4 edge: signs users in and keeps the tokens server side."

  access_type                  = "CONFIDENTIAL"
  standard_flow_enabled        = true
  implicit_flow_enabled        = false
  direct_access_grants_enabled = false
  pkce_code_challenge_method   = "S256"

  valid_redirect_uris             = [for u in local.expenses_urls : "${u}/callback"]
  valid_post_logout_redirect_uris = [for u in local.expenses_urls : "${u}/"]
  web_origins                     = []

  access_token_lifespan = "300"

  authentication_flow_binding_overrides {
    browser_id = keycloak_authentication_flow.step_up.id
  }

  extra_config = {
    "acr.loa.map" = jsonencode({ silver = "1", gold = "2" })
  }
}

resource "keycloak_openid_client" "expenses_api" {
  realm_id    = keycloak_realm.northwind.id
  client_id   = "expenses-api"
  name        = "Northwind Expenses API"
  description = "Project 4: resource server. Exchanges tokens to call payments-api."

  access_type                  = "CONFIDENTIAL"
  standard_flow_enabled        = false
  implicit_flow_enabled        = false
  direct_access_grants_enabled = false

  standard_token_exchange_enabled = true
  access_token_lifespan           = "300"
}

resource "keycloak_openid_client" "payments_api" {
  realm_id    = keycloak_realm.northwind.id
  client_id   = "payments-api"
  name        = "Northwind Payments API"
  description = "Project 4: resource server only. Exists so tokens can name it as audience."

  access_type                  = "CONFIDENTIAL"
  standard_flow_enabled        = false
  implicit_flow_enabled        = false
  direct_access_grants_enabled = false
}

resource "keycloak_openid_client" "finance_batch" {
  realm_id    = keycloak_realm.northwind.id
  client_id   = "finance-batch"
  name        = "Finance batch job"
  description = "Project 4 machine client: reads payments with client credentials + DPoP."

  access_type                  = "CONFIDENTIAL"
  service_accounts_enabled     = true
  standard_flow_enabled        = false
  implicit_flow_enabled        = false
  direct_access_grants_enabled = false

  require_dpop_bound_tokens = true
  access_token_lifespan     = "300"
}

# Which scopes each client may ask for.
resource "keycloak_openid_client_optional_scopes" "expenses_gateway" {
  realm_id        = keycloak_realm.northwind.id
  client_id       = keycloak_openid_client.expenses_gateway.id
  optional_scopes = [keycloak_openid_client_scope.expenses.name]
}

resource "keycloak_openid_client_optional_scopes" "expenses_api" {
  realm_id        = keycloak_realm.northwind.id
  client_id       = keycloak_openid_client.expenses_api.id
  optional_scopes = [keycloak_openid_client_scope.payments_write.name]
}

resource "keycloak_client_scope_assignments" "finance_batch" {
  realm_id  = keycloak_realm.northwind.id
  client_id = keycloak_openid_client.finance_batch.id
  default_scopes = [
    "basic", # sub claim
    keycloak_openid_client_scope.payments_read.name,
  ]
  optional_scopes = []
}

# --- Values for the zero-trust-gateway .env -------------------------------------

output "zero_trust_env" {
  description = "Paste into the zero-trust-gateway .env (Keycloak part)."
  sensitive   = true
  value       = <<-EOT
    KEYCLOAK_ISSUER=${local.zt_issuer}
    GATEWAY_CLIENT_ID=${keycloak_openid_client.expenses_gateway.client_id}
    GATEWAY_CLIENT_SECRET=${keycloak_openid_client.expenses_gateway.client_secret}
    EXPENSES_CLIENT_ID=${keycloak_openid_client.expenses_api.client_id}
    EXPENSES_CLIENT_SECRET=${keycloak_openid_client.expenses_api.client_secret}
    PAYMENTS_AUDIENCE=${keycloak_openid_client.payments_api.client_id}
    FINANCE_BATCH_CLIENT_ID=${keycloak_openid_client.finance_batch.client_id}
    FINANCE_BATCH_CLIENT_SECRET=${keycloak_openid_client.finance_batch.client_secret}
  EOT
}
