# Project 3: OAuth attack and defend playground.
# Two clients for the same demo app at app.gilbertobi.com:
#   - "vulnerable": misconfigured on purpose, used to show each attack.
#   - "hardened":   the fixed version, used to show each defence.

variable "playground_vulnerable_enabled" {
  description = "Turn the deliberately vulnerable client on only while recording a demo."
  type        = bool
  default     = false
}

locals {
  playground_url = "https://app.gilbertobi.com"
  playground_dev = "http://localhost:3000"
}

resource "keycloak_openid_client" "playground_vulnerable" {
  realm_id    = keycloak_realm.northwind.id
  client_id   = "playground-vulnerable"
  name        = "OAuth Playground (vulnerable)"
  description = "Deliberately misconfigured. Lab use only."
  enabled     = var.playground_vulnerable_enabled

  access_type = "PUBLIC"

  standard_flow_enabled        = true
  implicit_flow_enabled        = true # attack: tokens in the URL fragment
  direct_access_grants_enabled = true # attack: password grant (ROPC)
  pkce_code_challenge_method   = ""   # attack: code interception / injection

  # attack: wildcard redirect lets a stolen code land on any path
  valid_redirect_uris = [
    "${local.playground_url}/*",
    "${local.playground_dev}/*",
  ]
  web_origins = ["*"] # attack: any site can call the token endpoint from a browser
}

resource "keycloak_openid_client" "playground_hardened" {
  realm_id    = keycloak_realm.northwind.id
  client_id   = "playground-hardened"
  name        = "OAuth Playground (hardened)"
  description = "Same app, configured per the OAuth 2.0 Security BCP (RFC 9700)."

  access_type = "CONFIDENTIAL"

  standard_flow_enabled        = true
  implicit_flow_enabled        = false
  direct_access_grants_enabled = false
  pkce_code_challenge_method   = "S256"

  valid_redirect_uris = [
    "${local.playground_url}/callback",
    "${local.playground_dev}/callback",
  ]
  valid_post_logout_redirect_uris = [
    "${local.playground_url}/",
    "${local.playground_dev}/",
  ]
  web_origins = [] # server-side app: no browser CORS to Keycloak

  access_token_lifespan = "300"
}

output "playground_hardened_client_secret" {
  value     = keycloak_openid_client.playground_hardened.client_secret
  sensitive = true
}
