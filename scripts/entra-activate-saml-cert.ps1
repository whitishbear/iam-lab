# Makes a SAML token signing certificate the one Entra ID signs with, by setting
# preferredTokenSigningKeyThumbprint on the service principal. Terraform runs
# this after it creates the certificate (terraform/entra/one-app.tf), because
# the azuread provider has no argument for it.
#
# Uses the same app registration as Terraform: ARM_TENANT_ID, ARM_CLIENT_ID and
# ARM_CLIENT_SECRET from .env (scripts/load-env.ps1).
param(
  [Parameter(Mandatory)] [string] $ServicePrincipalId,
  [Parameter(Mandatory)] [string] $Thumbprint
)
$ErrorActionPreference = 'Stop'

foreach ($name in 'ARM_TENANT_ID', 'ARM_CLIENT_ID', 'ARM_CLIENT_SECRET') {
  if (-not [Environment]::GetEnvironmentVariable($name)) { throw "$name is not set. Run .\scripts\load-env.ps1 first." }
}

$token = Invoke-RestMethod -Method Post `
  -Uri "https://login.microsoftonline.com/$env:ARM_TENANT_ID/oauth2/v2.0/token" `
  -Body @{
    grant_type    = 'client_credentials'
    client_id     = $env:ARM_CLIENT_ID
    client_secret = $env:ARM_CLIENT_SECRET
    scope         = 'https://graph.microsoft.com/.default'
  }

$body = @{ preferredTokenSigningKeyThumbprint = $Thumbprint } | ConvertTo-Json
Invoke-RestMethod -Method Patch `
  -Uri "https://graph.microsoft.com/v1.0/servicePrincipals/$ServicePrincipalId" `
  -Headers @{ Authorization = "Bearer $($token.access_token)" } `
  -ContentType 'application/json' -Body $body | Out-Null

Write-Host "SAML signing certificate $Thumbprint is now active on $ServicePrincipalId"
