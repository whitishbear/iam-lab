resource "keycloak_realm" "northwind" {
  realm        = "northwind"
  display_name = "Northwind"
  enabled      = true

  login_with_email_allowed = true
  duplicate_emails_allowed = false
  reset_password_allowed   = true

  # How long the link in a welcome (set-password) email works.
  action_token_generated_by_admin_lifespan = "72h"

  # Outbound mail through Brevo's free SMTP relay (300 emails a day).
  # Skipped until brevo_smtp_login is set, so the realm still applies without it.
  dynamic "smtp_server" {
    for_each = var.brevo_smtp_login == "" ? [] : [1]
    content {
      host              = "smtp-relay.brevo.com"
      port              = "587"
      starttls          = true
      from              = var.mail_from
      from_display_name = "Northwind IT"

      auth {
        username            = var.brevo_smtp_login
        password_wo         = var.brevo_smtp_key
        password_wo_version = var.brevo_smtp_key_version
      }
    }
  }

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
