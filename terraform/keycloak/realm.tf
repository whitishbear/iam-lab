resource "keycloak_realm" "northwind" {
  realm        = "northwind"
  display_name = "Northwind"
  enabled      = true

  login_with_email_allowed = true
  duplicate_emails_allowed = false
  reset_password_allowed   = true
}