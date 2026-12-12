# Northwind Lab: IAM lab

The shared identity lab behind my IAM portfolio. One reproducible environment (local IdP, databases, public subdomains, and cloud IdP config as code) that six portfolio projects build on, so each project can focus on one identity problem instead of re-creating infrastructure.

Write-ups: [blog.gilbertobi.com](https://blog.gilbertobi.com)

"Northwind" is a fictional company. Every user, group, and app in this lab is synthetic test data.

> Status: early build. See the [roadmap](#roadmap).

## What this lab powers

| # | Project | What it shows | Protocols / standards |
|---|---------|---------------|-----------------------|
| 1 | OAuth attack and defend | Common OAuth/OIDC flaws (redirect URI abuse, missing PKCE, token leakage, mix-up) exploited, then fixed | OAuth 2.0, OIDC, PKCE |
| 2 | One app, three protocols | A single app signing in through SAML and OIDC across Keycloak, Okta, and Entra ID | SAML 2.0, OIDC |
| 3 | Joiner, mover, leaver with a custom SCIM server | HR-driven lifecycle with my own SCIM 2.0 service as the provisioning target | SCIM 2.0 |
| 4 | Zero trust API gateway | Token validation, scopes, and policy decisions at the edge | OAuth 2.0, JWT, policy as code |
| 5 | Access review bot | Periodic certification of who has access to what, with evidence | Governance, reporting |
| 6 | Non-human identity (NHI) monitoring | Continuous monitoring of service accounts, client credentials, and API keys | OAuth client credentials, secrets hygiene |

Each project lives in its own repository and depends on this one.

## Architecture

```
                    Internet
                       |
           Cloudflare (DNS + Tunnel)
   sso.gilbertobi.com   app.gilbertobi.com   ...
                       |
               cloudflared (container)
                       |
  ---------------- Docker Compose -----------------
  |   Keycloak  <---->  Postgres                   |
  |   (local IdP)      (Keycloak DB + lab data)    |
  |   project services (added per project)         |
  --------------------------------------------------

  Terraform  ---> Okta Integrator Free (cloud IdP #2)
             ---> Entra ID Free       (cloud IdP #3)
             ---> Keycloak realm config
```

- **Keycloak** is the self-hosted IdP and the place to break things safely.
- **Okta Integrator Free** and **Microsoft Entra ID Free** are the cloud IdPs, so every pattern is shown against more than one vendor.
- **Cloudflare Tunnel** exposes local services on real HTTPS subdomains without opening ports or paying for hosting. Real HTTPS matters: SAML ACS URLs, OIDC redirect URIs, and SCIM endpoints all need a stable public URL.

## Stack

| Layer | Tool | Notes |
|-------|------|-------|
| Containers | Docker Compose | One `compose.yaml`, profiles per project |
| Local IdP | Keycloak (official image) | Realm `northwind`, config managed by Terraform |
| Database | Postgres | Keycloak storage plus lab data |
| Ingress | Cloudflare Tunnel (`cloudflared`) | Subdomains of `gilbertobi.com` |
| IaC | Terraform | Providers: `okta/okta`, `hashicorp/azuread`, `keycloak/keycloak` |
| Test users | Synthetic seed data | Mail routed through Cloudflare Email Routing |

### Planned subdomains

| Subdomain | Service |
|-----------|---------|
| `sso.gilbertobi.com` | Keycloak |
| `app.gilbertobi.com` | Demo relying party (projects 1 and 2) |
| `scim.gilbertobi.com` | Custom SCIM server (project 3) |
| `api.gilbertobi.com` | Zero trust gateway (project 4) |

Subdomains are added only when the project that needs them is built.

## Repository layout

Target layout, built out as the roadmap progresses.

```
iam-lab/
├── compose.yaml              # Keycloak, Postgres, cloudflared
├── .env.example              # Placeholders only
├── keycloak/
│   └── themes/               # Optional custom login theme
├── postgres/
│   └── init/                 # DB init scripts
├── cloudflare/
│   └── config.example.yml    # Tunnel ingress rules (no credentials)
├── terraform/
│   ├── keycloak/             # Realm, clients, groups
│   ├── okta/                 # Apps, groups, authorization server
│   ├── entra/                # App registrations, groups
│   └── modules/              # Shared Northwind users and groups
├── seed/
│   └── northwind-users.csv   # Synthetic users and departments
├── scripts/                  # up, down, reset, seed helpers
└── docs/
    ├── setup.md
    ├── decisions/            # Architecture decision records
    └── threat-model.md
```

## Getting started

Prerequisites: Docker Desktop, Terraform 1.x, a Cloudflare account with a domain, an Okta Integrator Free org, and an Entra ID Free tenant.

```bash
git clone https://github.com/whitishbear/iam-lab.git
cd iam-lab
cp .env.example .env          # fill in your own values locally
# PowerShell: Copy-Item .env.example .env
docker compose up -d
cd terraform/keycloak && terraform init && terraform apply
```

Full steps, including creating the tunnel and Terraform API credentials, will be in `docs/setup.md`.

## Near-zero cost policy

This lab is designed to run for **$0/month** apart from the domain.

- Only free tiers: Okta Integrator Free, Entra ID Free, Cloudflare Free (DNS, Tunnel, Email Routing), and local Docker.
- No paid licences. Features that need Entra ID P1/P2 (Conditional Access, access reviews, sign-in activity) are documented as gaps or rebuilt in open source, never bought.
- No cloud compute running 24/7. The stack runs on my machine and stops when I stop it.
- Any cloud trial credit used for a project gets a budget alert and a teardown script before first use.
- Known free-tier limits are respected, for example Okta Integrator Free allows 10 active users, so Northwind's seed set stays small.

## Secrets policy

- **No secrets in Git.** Not in code, Terraform state, screenshots, or docs.
- `.env`, `*.tfvars`, Terraform state, and tunnel credentials are git-ignored. Only `.env.example` (placeholders only) is committed.
- No tenant URLs, org IDs, or tenant IDs are committed. They are supplied through environment variables.
- Terraform state stays local and git-ignored for now.
- API tokens are scoped to the minimum needed and rotated after each project milestone.
- Secret scanning: GitHub secret scanning and push protection are on. A `gitleaks` pre-commit hook is planned.
- If a secret is ever committed, it is revoked first, then removed from history.

## Roadmap

- [ ] **Lab**: Compose stack, Keycloak realm via Terraform, Cloudflare Tunnel on `sso.gilbertobi.com`
- [ ] Okta and Entra baseline in Terraform (Northwind groups, test users, one OIDC app each)
- [ ] Project 1: OAuth attack and defend
- [ ] Project 2: One app, three protocols
- [ ] Project 3: JML with a custom SCIM server
- [ ] Project 4: Zero trust API gateway
- [ ] Project 5: Access review bot
- [ ] Project 6: NHI monitoring
- [ ] Write-ups for each project on my blog: [blog.gilbertobi.com](https://blog.gilbertobi.com)

## License

[MIT](LICENSE)
