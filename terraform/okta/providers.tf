terraform {
  required_providers {
    okta = {
      source  = "okta/okta"
      version = "~> 7.1"
    }
  }
}

# Reads OKTA_ORG_NAME, OKTA_BASE_URL and OKTA_API_TOKEN from the environment
# (load them with scripts/load-env.ps1).
provider "okta" {}

variable "okta_org_name" {
  description = "Okta org name, e.g. integrator-1234567 (load-env.ps1 copies it from OKTA_ORG_NAME)."
  type        = string
}

variable "okta_base_url" {
  description = "Okta base domain (load-env.ps1 copies it from OKTA_BASE_URL)."
  type        = string
  default     = "okta.com"
}
