# Project 2: one app, three protocols. The demo app in Entra ID, as two
# enterprise apps: one for OIDC (plus Microsoft Graph for the OAuth demo) and
# one for SAML. Entra ID Free covers all of it.

locals {
  one_app_urls = [
    "http://localhost:3001",         # local dev
    "https://portal.gilbertobi.com", # through the tunnel
  ]
  # Entra only accepts identifier URIs on a verified domain, which this is.
  one_app_saml_entity_id = "https://portal.gilbertobi.com/saml/entra"

  role_descriptions = {
    employee         = "Every Northwind employee"
    manager          = "People manager"
    hr-admin         = "HR administrator"
    it-admin         = "IT administrator"
    finance-approver = "Approves spend"
  }

  # One entry per user and role, e.g. "carol.nguyen/finance-approver".
  role_assignments = merge([
    for u, d in local.users : { for r in d.roles : "${u}/${r}" => { user = u, role = r } }
  ]...)
}

# Microsoft Graph, read only: the OIDC app asks for its User.Read permission.
data "azuread_service_principal" "msgraph" {
  client_id = "00000003-0000-0000-c000-000000000000"
}

# Adds "department" from the user's profile to tokens, and makes the SAML
# NameID the UPN in email format (the default is an opaque per-app ID).
resource "azuread_claims_mapping_policy" "one_app" {
  display_name = "Northwind One App claims"
  definition = [jsonencode({
    ClaimsMappingPolicy = {
      Version              = 1
      IncludeBasicClaimSet = "true"
      ClaimsSchema = [
        {
          Source           = "user"
          ID               = "userprincipalname"
          SamlClaimType    = "http://schemas.xmlsoap.org/ws/2005/05/identity/claims/nameidentifier"
          SamlNameIdFormat = "urn:oasis:names:tc:SAML:1.1:nameid-format:emailAddress"
        },
        {
          Source        = "user"
          ID            = "department"
          SamlClaimType = "department"
          JwtClaimType  = "department"
        },
      ]
    }
  })]
}

# --- OIDC ---------------------------------------------------------------------

resource "azuread_application" "one_app_oidc" {
  display_name     = "Northwind One App (OIDC)"
  sign_in_audience = "AzureADMyOrg"
  owners           = [data.azuread_client_config.current.object_id]

  # Group object IDs in the "groups" claim. Names would need P1.
  group_membership_claims = ["SecurityGroup"]

  web {
    # Entra also checks post_logout_redirect_uri against this list.
    redirect_uris = concat(
      [for u in local.one_app_urls : "${u}/entra/oidc/callback"],
      [for u in local.one_app_urls : "${u}/"],
    )
    implicit_grant {
      access_token_issuance_enabled = false
      id_token_issuance_enabled     = false
    }
  }

  api {
    # Lets tokens carry the claims mapping policy's "department" claim.
    mapped_claims_enabled          = true
    requested_access_token_version = 2
  }

  optional_claims {
    id_token {
      name = "email"
    }
    id_token {
      name = "given_name"
    }
    id_token {
      name = "family_name"
    }
  }

  dynamic "app_role" {
    for_each = local.role_descriptions
    content {
      id                   = uuidv5("url", "https://portal.gilbertobi.com/oidc/roles/${app_role.key}")
      value                = app_role.key
      display_name         = app_role.key
      description          = app_role.value
      allowed_member_types = ["User"]
    }
  }

  required_resource_access {
    resource_app_id = data.azuread_service_principal.msgraph.client_id
    resource_access {
      id   = data.azuread_service_principal.msgraph.oauth2_permission_scope_ids["User.Read"]
      type = "Scope"
    }
  }
}

resource "azuread_service_principal" "one_app_oidc" {
  client_id                    = azuread_application.one_app_oidc.client_id
  app_role_assignment_required = true # only assigned users may sign in
  owners                       = [data.azuread_client_config.current.object_id]
}

# 90-day rotation, 100-day lifetime (project 6's long-lived-secret check
# allows 180 at most; Entra's default is 2 years).
resource "time_rotating" "one_app_oidc_secret" {
  rotation_days = 90
}

resource "azuread_application_password" "one_app_oidc" {
  application_id = azuread_application.one_app_oidc.id
  display_name   = "one-app local .env"
  end_date       = timeadd(time_rotating.one_app_oidc_secret.id, "2400h") # 100 days
  rotate_when_changed = {
    rotation = time_rotating.one_app_oidc_secret.id
  }
}

# Admin consent for the sign-in scopes and Graph User.Read, so pilot users
# don't get a consent prompt.
resource "azuread_service_principal_delegated_permission_grant" "one_app_oidc" {
  service_principal_object_id          = azuread_service_principal.one_app_oidc.object_id
  resource_service_principal_object_id = data.azuread_service_principal.msgraph.object_id
  claim_values                         = ["openid", "profile", "email", "User.Read"]
}

resource "azuread_service_principal_claims_mapping_policy_assignment" "one_app_oidc" {
  service_principal_id     = azuread_service_principal.one_app_oidc.id
  claims_mapping_policy_id = azuread_claims_mapping_policy.one_app.id
}

resource "azuread_app_role_assignment" "one_app_oidc" {
  for_each            = local.role_assignments
  app_role_id         = azuread_service_principal.one_app_oidc.app_role_ids[each.value.role]
  principal_object_id = azuread_user.pilot[each.value.user].object_id
  resource_object_id  = azuread_service_principal.one_app_oidc.object_id
}

# --- SAML ---------------------------------------------------------------------

resource "azuread_application" "one_app_saml" {
  display_name     = "Northwind One App (SAML)"
  sign_in_audience = "AzureADMyOrg"
  owners           = [data.azuread_client_config.current.object_id]
  identifier_uris  = [local.one_app_saml_entity_id]

  group_membership_claims = ["SecurityGroup"]

  web {
    redirect_uris = [for u in local.one_app_urls : "${u}/entra/saml/acs"] # ACS (reply) URLs
  }

  dynamic "app_role" {
    for_each = local.role_descriptions
    content {
      id                   = uuidv5("url", "https://portal.gilbertobi.com/saml/roles/${app_role.key}")
      value                = app_role.key
      display_name         = app_role.key
      description          = app_role.value
      allowed_member_types = ["User"]
    }
  }
}

resource "azuread_service_principal" "one_app_saml" {
  client_id                     = azuread_application.one_app_saml.client_id
  preferred_single_sign_on_mode = "saml"
  app_role_assignment_required  = true
  owners                        = [data.azuread_client_config.current.object_id]

  feature_tags {
    enterprise            = true
    custom_single_sign_on = true
  }
}

resource "azuread_service_principal_token_signing_certificate" "one_app_saml" {
  service_principal_id = azuread_service_principal.one_app_saml.id
  display_name         = "CN=Northwind One App SAML"
}

# The provider creates the certificate but cannot mark it as the one Entra
# signs with, so a small script sets preferredTokenSigningKeyThumbprint
# through Microsoft Graph, with the same ARM_* credentials.
resource "terraform_data" "one_app_saml_activate_cert" {
  triggers_replace = [azuread_service_principal_token_signing_certificate.one_app_saml.thumbprint]

  provisioner "local-exec" {
    interpreter = ["powershell", "-NoProfile", "-ExecutionPolicy", "Bypass", "-Command"]
    command     = "& '${abspath("${path.module}/../../scripts/entra-activate-saml-cert.ps1")}' -ServicePrincipalId '${azuread_service_principal.one_app_saml.object_id}' -Thumbprint '${azuread_service_principal_token_signing_certificate.one_app_saml.thumbprint}'"
  }
}

resource "azuread_service_principal_claims_mapping_policy_assignment" "one_app_saml" {
  service_principal_id     = azuread_service_principal.one_app_saml.id
  claims_mapping_policy_id = azuread_claims_mapping_policy.one_app.id
}

resource "azuread_app_role_assignment" "one_app_saml" {
  for_each            = local.role_assignments
  app_role_id         = azuread_service_principal.one_app_saml.app_role_ids[each.value.role]
  principal_object_id = azuread_user.pilot[each.value.user].object_id
  resource_object_id  = azuread_service_principal.one_app_saml.object_id
}

# --- Values for the app's .env --------------------------------------------------

output "one_app_env" {
  description = "Paste into the one-app-three-protocols .env (Entra ID part)."
  sensitive   = true
  value       = <<-EOT
    ENTRA_OIDC_ISSUER=https://login.microsoftonline.com/${data.azuread_client_config.current.tenant_id}/v2.0
    ENTRA_OIDC_CLIENT_ID=${azuread_application.one_app_oidc.client_id}
    ENTRA_OIDC_CLIENT_SECRET=${azuread_application_password.one_app_oidc.value}
    ENTRA_SAML_METADATA_URL=https://login.microsoftonline.com/${data.azuread_client_config.current.tenant_id}/federationmetadata/2007-06/federationmetadata.xml?appid=${azuread_application.one_app_saml.client_id}
    ENTRA_SAML_ENTITY_ID=${local.one_app_saml_entity_id}
  EOT
}
