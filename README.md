# Northwind Lab: IAM lab

The shared identity lab behind my IAM portfolio. One reproducible environment (local IdP, databases, public subdomains, and cloud IdP config as code) that six portfolio projects build on, so each project can focus on one identity problem instead of re-creating infrastructure.

Write-ups: [gilbertobi.com/blog](https://gilbertobi.com/blog)

"Northwind" is a fictional company. Every user, group, and app in this lab is synthetic test data.

> Status: lab core is running. Keycloak is live at `https://sso.gilbertobi.com` with the `northwind` realm managed by Terraform. Okta and Entra ID come next. See the [roadmap](#roadmap).

## What this lab powers

| # | Project | What it shows | Protocols / standards |
|---|---------|---------------|-----------------------|
| 1 | Joiner, mover, leaver with a custom SCIM server | HR-driven lifecycle with my own SCIM 2.0 service as the provisioning target | SCIM 2.0 |
| 2 | One app, three protocols | A single app signing in through SAML and OIDC across Keycloak, Okta, and Entra ID | SAML 2.0, OIDC |
| 3 | OAuth attack and defend | Common OAuth/OIDC flaws (redirect URI abuse, missing PKCE, token leakage, mix-up) exploited, then fixed | OAuth 2.0, OIDC, PKCE |
| 4 | Zero trust API gateway | Token validation, scopes, and policy decisions at the edge | OAuth 2.0, JWT, policy as code |
| 5 | Access review bot | Periodic certification of who has access to what, with evidence | Governance, reporting |
| 6 | Non-human identity (NHI) monitoring | Continuous monitoring of service accounts, client credentials, and API keys | OAuth client credentials, secrets hygiene |

Each project lives in its own repository and depends on this one.

Build order: 3, 2, 1, 4, 5, 6.

## Architecture

```
                    Internet
                       |
           Cloudflare (DNS + Tunnel "northwind-lab")
   sso.gilbertobi.com   (more subdomains added per project)
                       |
          cloudflared (container, profile "tunnel")
                       |
  ---------------- Docker Compose -----------------
  |   Keycloak 26.6.3  <---->  Postgres 17         |
  |   (local IdP,             (Keycloak database)  |
  |    production mode)                            |
  |   project services (added per project)         |
  --------------------------------------------------

  Terraform  ---> Keycloak realm "northwind"   (built)
             ---> Okta Integrator Free         (planned)
             ---> Entra ID Free                (planned)
```

- **Keycloak** is the self-hosted IdP and the place to break things safely.
- **Okta Integrator Free** and **Microsoft Entra ID Free** are the cloud IdPs, so every pattern is shown against more than one vendor.
- **Cloudflare Tunnel** exposes local services on real HTTPS subdomains without opening ports or paying for hosting. Real HTTPS matters: SAML ACS URLs, OIDC redirect URIs, and SCIM endpoints all need a stable public URL.

## Stack

| Layer | Tool | Notes |
|-------|------|-------|
| Containers | Docker Compose | One `compose.yaml`. `cloudflared` runs only with `--profile tunnel` |
| Local IdP | Keycloak 26.6.3 (`quay.io/keycloak/keycloak`) | Production mode (`start`), HTTP inside the stack, TLS ends at Cloudflare. Bound to `127.0.0.1:8080` |
| Database | Postgres 17 | Keycloak storage, with a healthcheck Keycloak waits on |
| Ingress | Cloudflare Tunnel (`cloudflared`) | Remotely managed tunnel `northwind-lab`, token in `.env` |
| IaC | Terraform 1.17.3 | `keycloak/keycloak` provider 5.11 (pinned in `.terraform.lock.hcl`). `okta/okta` and `hashicorp/azuread` planned |
| Identities | `hr/employees.csv` | 50 synthetic employees, the single source for users, departments and roles |
| Test mail | Cloudflare Email Routing | Every user is `<username>@gilbertobi.com`, caught by a catch-all |

### Subdomains

| Subdomain | Service | Status |
|-----------|---------|--------|
| `sso.gilbertobi.com` | Keycloak | Live |
| `app.gilbertobi.com` | Demo relying party (projects 2 and 3) | Planned |
| `scim.gilbertobi.com` | Custom SCIM server (project 1) | Planned |
| `api.gilbertobi.com` | Zero trust gateway (project 4) | Planned |

Subdomains are added only when the project that needs them is built.

## The Northwind realm

Terraform in `terraform/keycloak/` creates:

- **Realm** `northwind`: login with email allowed, duplicate emails blocked, password reset allowed.
- **Brute-force protection**: an account locks after 5 failed sign-ins. The wait starts at 60 seconds, grows with each failure up to 15 minutes, and the failure count resets after 12 hours. Lockouts are never permanent.
- **Realm roles**: `employee`, `manager`, `hr-admin`, `it-admin`, `finance-approver`.
- **Groups** (one per department): EPD, Marketing, Customer Team, G&A, Sales. Every group grants `employee`.
- **Users**: one per row of `hr/employees.csv` (50 people). Each user joins their department group and gets any extra roles from the `roles` column (separated by `;`).
- **OAuth playground clients** (project 3), for the demo app at `app.gilbertobi.com` and `http://localhost:3000`:
  - `playground-vulnerable`: a public client, misconfigured on purpose (implicit flow, password grant, no PKCE, wildcard redirect URIs, any web origin). It is **off by default** and is turned on only while recording a demo with `-var playground_vulnerable_enabled=true`.
  - `playground-hardened`: the same app configured per the OAuth 2.0 Security BCP (RFC 9700). Confidential client, authorization code flow only, PKCE `S256`, exact redirect URIs, 5-minute access tokens. Read its secret with `terraform output -raw playground_hardened_client_secret`.

To hire, move or remove someone, edit the CSV and run `terraform apply`. The CSV columns are `username,first,last,dept,title,manager,roles`.

### First sign-in

Every user starts with the same temporary password, taken from `TF_VAR_northwind_initial_password` in `.env`. Terraform sends it as a write-only value, so it never lands in state. Users must change it at first sign-in. To push a new starting password to every existing user, change the value and bump `northwind_initial_password_version`.

Set-password email links, sent through Brevo SMTP, are planned for project 1 and will replace the shared starting password.

## Repository layout

Current layout. Folders are added as each project needs them.

```
iam-lab/
├── compose.yaml              # Postgres, Keycloak, cloudflared (profile "tunnel")
├── .env.example              # Placeholders only
├── hr/
│   └── employees.csv         # Synthetic HR feed: 50 Northwind employees
├── postgres/
│   └── init/                 # DB init scripts (empty for now)
├── scripts/
│   └── load-env.ps1          # Loads .env into the PowerShell session for Terraform
└── terraform/
    └── keycloak/             # Realm, roles, groups, users, OAuth playground clients
```

## Getting started

Prerequisites: Windows PowerShell, Docker Desktop, Terraform 1.17 or later, and a Cloudflare account with a domain. Okta and Entra ID are only needed once their Terraform is added.

```powershell
git clone https://github.com/whitishbear/iam-lab.git
cd iam-lab
Copy-Item .env.example .env   # then fill in your own values
```

1. In Cloudflare Zero Trust, create a tunnel, put its token in `CLOUDFLARE_TUNNEL_TOKEN`, and add a public hostname `sso.<your domain>` pointing to `http://keycloak:8080` (leave Path empty). Set `KC_HOSTNAME=https://sso.<your domain>`.
2. Start the stack:

   ```powershell
   docker compose --profile tunnel up -d
   ```

   Without `--profile tunnel`, Keycloak still runs locally on `http://localhost:8080`.
3. Sign in to the admin console with the bootstrap admin. Create a permanent admin, then delete the temporary one.
4. In the `master` realm, create a confidential client `terraform` with only **Service accounts** enabled. Give its service account the `admin` role. Put its secret in `KEYCLOAK_CLIENT_SECRET`.
5. Set `TF_VAR_northwind_initial_password` in `.env`, then load `.env` and apply:

   ```powershell
   .\scripts\load-env.ps1
   terraform -chdir=terraform/keycloak init
   terraform -chdir=terraform/keycloak apply
   ```

Stop everything with `docker compose --profile tunnel down`. Data stays in the `pgdata` volume.

## Near-zero cost policy

This lab is designed to run for **$0/month** apart from the domain.

- Only free tiers: Okta Integrator Free, Entra ID Free, Cloudflare Free (DNS, Tunnel, Email Routing), and local Docker.
- No paid licences. Features that need Entra ID P1/P2 (Conditional Access, access reviews, sign-in activity) are documented as gaps or rebuilt in open source, never bought.
- No cloud compute running 24/7. The stack runs on my machine and stops when I stop it.
- Any cloud trial credit used for a project gets a budget alert and a teardown script before first use.
- Known free-tier limits are respected. For example, Okta Integrator Free allows 10 active users, so only a 10-person subset of the 50 Northwind employees will be pushed to Okta.

## Secrets policy

- **No secrets in Git.** Not in code, Terraform state, screenshots, or docs.
- `.env` (which holds the tunnel token, the Terraform client secret and the users' starting password), `*.tfvars`, and Terraform state are git-ignored. Only `.env.example` (placeholders only) is committed.
- No tenant URLs, org IDs, or tenant IDs are committed. They are supplied through environment variables.
- Terraform state stays local and git-ignored for now.
- API tokens are scoped to the minimum needed and rotated after each project milestone.
- Secret scanning: GitHub secret scanning and push protection are on. A `gitleaks` pre-commit hook is planned.
- If a secret is ever committed, it is revoked first, then removed from history.

## Roadmap

- [x] **Lab**: Compose stack (Postgres 17, Keycloak 26.6.3), Cloudflare Tunnel on `sso.gilbertobi.com`, `northwind` realm in Terraform with 50 users from an HR CSV
- [ ] Okta and Entra baseline in Terraform (Northwind groups, test users, one OIDC app each)
- [ ] Project 3: OAuth attack and defend (Keycloak clients done, demo app next)
- [ ] Project 2: One app, three protocols
- [ ] Project 1: JML with a custom SCIM server
- [ ] Project 4: Zero trust API gateway
- [ ] Project 5: Access review bot
- [ ] Project 6: NHI monitoring
- [ ] Write-ups for each project on my blog: [gilbertobi.com/blog](https://gilbertobi.com/blog)

## License

[MIT](LICENSE)
