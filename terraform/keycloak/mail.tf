# Project 1: outbound mail for welcome (set-password) emails.
#
# Brevo free plan: SMTP relay smtp-relay.brevo.com:587, 300 emails a day.
# gilbertobi.com is already an authenticated sender domain in Brevo (DKIM
# brevo1/brevo2 and SPF include:spf.brevo.com in Cloudflare DNS), and Cloudflare
# Email Routing catches <username>@gilbertobi.com, so every Northwind email
# lands in one inbox.

variable "brevo_smtp_login" {
  description = "Brevo SMTP login (Brevo > SMTP & API > SMTP). Leave empty to skip SMTP."
  type        = string
  default     = ""
}

variable "brevo_smtp_key" {
  description = "Brevo SMTP key. Write-only: sent to Keycloak, never stored in state."
  type        = string
  sensitive   = true
  ephemeral   = true
  default     = null
}

variable "brevo_smtp_key_version" {
  description = "Bump this after rotating the Brevo SMTP key, to push the new one."
  type        = string
  default     = "1"
}

variable "mail_from" {
  description = "Sender address. Its domain must be authenticated in Brevo."
  type        = string
  default     = "northwind-it@gilbertobi.com"
}

# Keycloak's built-in "execute actions" email, reworded as a welcome email.
# The JML sync sends it to every joiner with the action UPDATE_PASSWORD.
# Placeholders: {0} link, {2} realm name, {3} actions, {4} link lifetime.
resource "keycloak_realm_localization" "welcome_email" {
  realm_id = keycloak_realm.northwind.id
  locale   = "en"
  texts = {
    executeActionsSubject  = "Set up your Northwind account"
    executeActionsBody     = "Welcome to {2}.\n\nYour account is ready. To finish setting it up ({3}), open this link:\n\n{0}\n\nThe link works for {4}. If you did not expect this email, ignore it and nothing will change."
    executeActionsBodyHtml = "<p>Welcome to {2}.</p><p>Your account is ready. To finish setting it up ({3}), open the link below.</p><p><a href=\"{0}\">Set up my account</a></p><p>The link works for {4}. If you did not expect this email, ignore it and nothing will change.</p>"
  }
}
