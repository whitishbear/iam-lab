resource "keycloak_realm" "northwind" {
  realm        = "northwind"
  display_name = "Northwind"
  enabled      = true

  login_with_email_allowed = true
  duplicate_emails_allowed = false
  reset_password_allowed   = true

  # Public through the tunnel, so slow down password guessing.
  security_defenses {
    brute_force_detection {
      permanent_lockout                = false
      max_login_failures               = 5
      wait_increment_seconds           = 60
      quick_login_check_milli_seconds  = 1000
      minimum_quick_login_wait_seconds = 60
      max_failure_wait_seconds         = 900
      failure_reset_time_seconds       = 43200
    }
  }
}