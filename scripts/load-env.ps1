Get-Content "$PSScriptRoot\..\.env" | Where-Object { $_ -match '^\s*[^#].*=' } | ForEach-Object {
  $name, $value = $_ -split '=', 2
  Set-Item "env:$($name.Trim())" $value.Trim()
}

# terraform/okta also needs the org name as a Terraform variable (to build the
# OIDC issuer URL for the app's .env).
if ($env:OKTA_ORG_NAME) { $env:TF_VAR_okta_org_name = $env:OKTA_ORG_NAME }
if ($env:OKTA_BASE_URL) { $env:TF_VAR_okta_base_url = $env:OKTA_BASE_URL }
