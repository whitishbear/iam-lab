# Northwind Lab: IAM lab

The shared identity lab behind my IAM portfolio. One reproducible environment (local IdP, databases, public subdomains, and cloud IdP config as code) that six portfolio projects build on, so each project can focus on one identity problem instead of re-creating infrastructure.

Write-ups: [gilbertobi.com/blog](https://gilbertobi.com/blog)

"Northwind" is a fictional company. Every user, group, and app in this lab is synthetic test data.

> Status: lab core is running. Keycloak is live at `https://sso.gilbertobi.com` with the `northwind` realm managed by Terraform, and Okta and Entra ID are managed by Terraform too. See the [roadmap](#roadmap).

## What this lab powers

| # | Project | What it shows | Protocols / standards |
|---|---------|---------------|-----------------------|
| 1 | Joiner, mover, leaver with a custom SCIM server | HR-driven lifecycle with my own SCIM 2.0 service as the provisioning target | SCIM 2.0 |
| 2 | One app, three protocols | A single app signing in through SAML and OIDC across Keycloak, Okta, and Entra ID, then calling an API with OAuth | SAML 2.0, OIDC, OAuth 2.0 |
| 3 | OAuth attack and defend | Common OAuth/OIDC flaws (redirect URI abuse, missing PKCE, token leakage, mix-up) exploited, then fixed | OAuth 2.0, OIDC, PKCE |
| 4 | Zero trust API gateway | A gateway and two APIs where nothing is trusted for its network position: token exchange between services, DPoP-bound tokens for the API that moves money, step-up MFA for large approvals, and OpenFGA for who may approve what | OAuth 2.0 token exchange (RFC 8693), DPoP (RFC 9449), step-up (RFC 9470), OpenFGA, Cedar |
| 5 | Access review bot | Periodic certification of who has access to what across Keycloak, Okta and Entra ID: risk findings, manager then owner sign-off, revokes applied and verified, a hash-chained audit trail | Access governance, OIDC, Keycloak admin and event APIs, Okta API, Microsoft Graph |
| 6 | Non-human identity (NHI) monitor | Continuous discovery of every machine identity (clients, service accounts, app secrets, API tokens) across Keycloak, Okta and Entra ID, checked against a declared inventory: owners from HR, privilege tiers, secret age, last use, sign-in addresses, secrets on disk and in git history; closed-loop rotation and a kill switch | OAuth client credentials, Keycloak admin and event APIs, Okta API, Microsoft Graph, secrets hygiene |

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
             ---> Okta Integrator Free         (built: 5 pilot users)
             ---> Entra ID Free                (built: 5 pilot users)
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
| IaC | Terraform 1.17.3 | `keycloak/keycloak` 5.11, `okta/okta` 7.1, `hashicorp/azuread` 3.10. Each folder pins its providers in `.terraform.lock.hcl` |
| Identities | `hr/employees.csv` | 50 synthetic employees, the single source for users, departments and roles |
| Outbound mail | Brevo free SMTP relay | Keycloak's welcome (set-password) emails. 300 emails a day |
| Test mail | Cloudflare Email Routing | Every user is `<username>@gilbertobi.com`, caught by a catch-all |

### Subdomains

| Subdomain | Service | Status |
|-----------|---------|--------|
| `sso.gilbertobi.com` | Keycloak | Live |
| `app.gilbertobi.com` | OAuth playground (project 3) | Planned |
| `portal.gilbertobi.com` | One app, three protocols (project 2) | Planned |
| `scim.gilbertobi.com` | Custom SCIM server (project 1) | Optional, for Okta and Entra ID provisioning |
| `expenses.gilbertobi.com` | Zero trust gateway (project 4) | Planned |
| `review.gilbertobi.com` | Access review bot (project 5) | Optional |

Subdomains are added only when the project that needs them is built.

## The Northwind realm

Terraform in `terraform/keycloak/` creates:

- **Realm** `northwind`: login with email allowed, duplicate emails blocked, password reset allowed. Outbound mail through Brevo (see [Welcome emails](#welcome-emails)).
- **Brute-force protection**: an account locks after 5 failed sign-ins. The wait starts at 60 seconds, grows with each failure up to 15 minutes, and the failure count resets after 12 hours. Lockouts are never permanent.
- **Realm roles**: `employee`, `manager`, `hr-admin`, `it-admin`, `finance-approver`.
- **Groups** (one per department): EPD, Marketing, Customer Team, G&A, Sales. Every group grants `employee`.
- **Users**: one per row of `hr/employees.csv` (50 people). Each active user joins their department group and gets any extra roles from the `roles` column (separated by `;`). Department, job title and manager are stored as user attributes, declared in the realm's user profile (`user-profile.tf`), which Keycloak 24+ needs before it keeps any custom attribute.
- **OAuth playground clients** (project 3), for the demo app at `app.gilbertobi.com` and `http://localhost:3000`:
  - `playground-vulnerable`: a public client, misconfigured on purpose (implicit flow, password grant, no PKCE, wildcard redirect URIs, any web origin). It is **off by default** and is turned on only while recording a demo with `-var playground_vulnerable_enabled=true`.
  - `playground-hardened`: the same app configured per the OAuth 2.0 Security BCP (RFC 9700). Confidential client, authorization code flow only, PKCE `S256`, exact redirect URIs, 5-minute access tokens. Read its secret with `terraform output -raw playground_hardened_client_secret`.

- **One App clients** (project 2), for the demo app at `portal.gilbertobi.com` and `http://localhost:3001`: `one-app-oidc` (confidential, PKCE `S256`, flat `groups` and `roles` claims) and a SAML client with entity ID `https://portal.gilbertobi.com/saml/keycloak` (signed response and assertion, NameID = email, `groups` and `roles` attributes). `terraform output -raw one_app_env` prints the app's settings.

- **Zero trust gateway clients** (project 4), for the gateway at `expenses.gilbertobi.com` and `http://localhost:3004`: `expenses-gateway` (confidential, PKCE `S256`, signs users in through the `browser-step-up` flow), `expenses-api` (token exchange enabled), `payments-api` (audience only, no sign-in) and `finance-batch` (client credentials, DPoP required). Client scopes `expenses`, `payments.write` and `payments.read` each put one API in the token audience. The `browser-step-up` flow gives `acr=silver` for a password and `acr=gold` for password plus a one-time code (gold lasts 5 minutes); users set up an authenticator app the first time gold is asked for. `terraform output -raw zero_trust_env` prints the settings for [zero-trust-gateway](https://github.com/whitishbear/zero-trust-gateway).

- **Sign-in and admin events** (project 5): Keycloak records every sign-in (`LOGIN`, `LOGIN_ERROR`, `LOGOUT`, and `CLIENT_LOGIN` / `CLIENT_LOGIN_ERROR` for machine clients) and every admin change with its details, kept for 400 days. Entra ID Free has no last sign-in date and no access reviews, so this is the evidence the access review bot uses instead: when each person last signed in, and who granted a role by hand.

- **Access review clients** (project 5): `access-review`, where managers and role owners sign in (confidential, PKCE `S256`, no admin rights), and `access-review-bot`, a machine client with only `view-users`, `view-events` and `manage-users`. `terraform output -raw access_review_env` prints the settings for [access-review-bot](https://github.com/whitishbear/access-review-bot). In Entra ID, `terraform/entra/access-review.tf` adds a read-only app registration (`User.Read.All`, `Application.Read.All`); `terraform output -raw access_review_entra_env` prints its settings.

- **NHI monitor clients** (project 6): `nhi-monitor`, a machine client with `view-clients`, `view-users` and `view-events` that discovers every client and service account and watches machine sign-ins, and `nhi-rotator` (`manage-clients`), used only from the monitor's CLI to rotate a secret or disable a client. In Keycloak 26.6, `view-clients` returns every client secret in clear text, so the "read-only" monitor is itself a crown-jewel identity: it is declared as such, rotated every 30 days and watched like the others. The realm also records `CLIENT_LOGIN_ERROR` (a wrong or old client secret). `terraform output -raw nhi_monitor_env` and `nhi_rotator_env` print the settings for [nhi-monitor](https://github.com/whitishbear/nhi-monitor). In Entra ID, `terraform/entra/nhi-monitor.tf` adds a read-only app registration (`Application.Read.All`) whose secret Terraform replaces every 90 days.

- **JML sync client** (project 1): `jml-sync`, a machine client (client credentials) with only `view-users` and `manage-users` on the realm. Its tokens carry `aud=https://scim.gilbertobi.com` and `scope=scim` (client scope `scim`). `terraform output -raw jml_env` prints the settings for [jml-scim](https://github.com/whitishbear/jml-scim).

### Joiner, mover, leaver

`hr/employees.csv` is the HR feed. Columns: `username,first,last,dept,title,manager,roles,status`.

| Event | Edit the CSV | After `terraform apply` |
|-------|--------------|-------------------------|
| Joiner | Add a row with `status` = `active` | New user with no password and the action "update password" |
| Mover | Change `dept`, `title`, `manager` or `roles` | Groups, roles and attributes follow |
| Leaver | Set `status` to `leaver` | User disabled, all groups and extra roles removed, account kept for audit (Okta: suspended, Entra ID: sign-in blocked, for pilot users) |
| Delete | Remove the row (some time after leaving) | User deleted |

Then the [JML sync](https://github.com/whitishbear/jml-scim) copies the change to the SCIM app, emails joiners and signs leavers out.

### Welcome emails

New Keycloak users get no password. The JML sync asks Keycloak to send each joiner a welcome email: Keycloak's "execute actions" email with a set-password link, reworded in `mail.tf`. The link works for 72 hours. Resend one with `npm run welcome -- <username>` in jml-scim.

Mail goes out through Brevo's free SMTP relay (`smtp-relay.brevo.com:587`, STARTTLS) from `northwind-it@gilbertobi.com`. `gilbertobi.com` is an authenticated sender domain in Brevo (DKIM and SPF), and Cloudflare Email Routing catches every `<username>@gilbertobi.com`, so all Northwind mail lands in one inbox. The Brevo SMTP key is a write-only value: Terraform sends it to Keycloak and never stores it in state, so `TF_VAR_brevo_smtp_key` must be in `.env` for every plan. After rotating the key, bump `brevo_smtp_key_version`. Without `TF_VAR_brevo_smtp_login`, the realm applies without mail.

Users created before project 1 keep the shared temporary password they were given (they must change it at first sign-in). Send any of them a welcome email instead with `npm run welcome -- <username>`.

## Okta and Entra ID

`terraform/okta` and `terraform/entra` copy a small slice of Northwind to the cloud IdPs: the people listed in `hr/cloud-pilot.txt` (5 users), with names, departments and roles from `hr/employees.csv`.

| | Okta Integrator Free | Entra ID Free |
|---|---|---|
| Users | 5 pilot users, login `<username>@gilbertobi.com` | 5 pilot users, UPN `<username>@gilbertobi.com` |
| Departments | Groups `nw-dept-<key>` | Security groups `Northwind <name>` |
| Roles | Groups `nw-role-<role>` (Okta has no roles) | App roles on each app, assigned per user (group assignment needs P1) |
| Project 2 apps | OIDC web app + SAML app, both assigned to `nw-role-employee` | OIDC app (with Graph `User.Read`, admin consented) + SAML enterprise app, assignment required |
| Project 5 | Read with an API token | Read-only app registration `access-review-bot (Northwind lab)` |
| Project 6 | Read with an API token (Okta API tokens can't be scoped: the monitor flags its own) | Read-only app registration `nhi-monitor (Northwind lab)` |

Pilot users start with a shared temporary password (`TF_VAR_northwind_initial_password`) and must change it at first sign-in. Unlike Keycloak, the Okta and Azure AD providers have no write-only password argument, so that temporary password is stored in the local Terraform state.

Credentials, all in `.env`:

- **Okta**: `OKTA_ORG_NAME`, `OKTA_BASE_URL`, `OKTA_API_TOKEN` (Security > API > Tokens).
- **Entra ID**: an app registration `terraform` with the Microsoft Graph application permissions listed in `terraform/entra/providers.tf` and admin consent; `ARM_TENANT_ID`, `ARM_CLIENT_ID`, `ARM_CLIENT_SECRET`.

```powershell
.\scripts\load-env.ps1
terraform -chdir=terraform/okta init
terraform -chdir=terraform/okta apply
terraform -chdir=terraform/entra init
terraform -chdir=terraform/entra apply
```

Entra's SAML signing certificate is created by Terraform and then made active by `scripts/entra-activate-saml-cert.ps1`, which Terraform runs for you.

## Repository layout

Current layout. Folders are added as each project needs them.

```
iam-lab/
├── compose.yaml              # Postgres, Keycloak, cloudflared (profile "tunnel")
├── .env.example              # Placeholders only
├── hr/
│   ├── employees.csv         # Synthetic HR feed: 50 Northwind employees, with status (active/leaver)
│   └── cloud-pilot.txt       # The 5 of them copied to Okta and Entra ID
├── postgres/
│   └── init/                 # DB init scripts (empty for now)
├── scripts/
│   ├── load-env.ps1          # Loads .env into the PowerShell session for Terraform
│   └── entra-activate-saml-cert.ps1  # Run by terraform/entra
└── terraform/
    ├── keycloak/             # Realm, events, mail, user profile, roles, groups, users, project 1-6 clients and flows
    ├── okta/                 # Pilot users, groups, project 2 apps
    └── entra/                # Pilot users, groups, project 2 apps, project 5 and 6 read-only apps
```

## Getting started

Prerequisites: Windows PowerShell, Docker Desktop, Terraform 1.17 or later, and a Cloudflare account with a domain. Okta and Entra ID are optional: see [Okta and Entra ID](#okta-and-entra-id).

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
5. Optional: put your Brevo SMTP login and key in `.env` (`TF_VAR_brevo_smtp_login`, `TF_VAR_brevo_smtp_key`). Then load `.env` and apply:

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
- Known free-tier limits are respected. For example, Okta Integrator Free allows 10 active users, so only the 5 people in `hr/cloud-pilot.txt` are copied to Okta (and to Entra ID, to keep both the same).

## Secrets policy

- **No secrets in Git.** Not in code, Terraform state, screenshots, or docs.
- `.env` (which holds the tunnel token, the Terraform client secret, the Brevo SMTP key and the pilot users' starting password), `*.tfvars`, and Terraform state are git-ignored. Only `.env.example` (placeholders only) is committed.
- No tenant URLs, org IDs, or tenant IDs are committed. They are supplied through environment variables.
- Terraform state stays local and git-ignored for now.
- API tokens are scoped to the minimum needed and rotated after each project milestone.
- Secret scanning: GitHub secret scanning and push protection are on. The NHI monitor (project 6) also scans every local repo, including its git history and untracked files, for exact copies of the lab's real secrets.
- Every machine credential has an owner and a declared home in the NHI monitor's inventory; a copy anywhere else is a finding.
- If a secret is ever committed, it is revoked first, then removed from history.

## Roadmap

- [x] **Lab**: Compose stack (Postgres 17, Keycloak 26.6.3), Cloudflare Tunnel on `sso.gilbertobi.com`, `northwind` realm in Terraform with 50 users from an HR CSV
- [x] Okta and Entra baseline in Terraform (pilot users, department groups, roles)
- [x] Project 3: OAuth attack and defend ([oauth-playground](https://github.com/whitishbear/oauth-playground))
- [x] Project 2: One app, three protocols ([one-app-three-protocols](https://github.com/whitishbear/one-app-three-protocols))
- [x] Project 1: JML with a custom SCIM server ([jml-scim](https://github.com/whitishbear/jml-scim))
- [x] Project 4: Zero trust API gateway ([zero-trust-gateway](https://github.com/whitishbear/zero-trust-gateway))
- [x] Project 5: Access review bot ([access-review-bot](https://github.com/whitishbear/access-review-bot))
- [x] Project 6: NHI monitor ([nhi-monitor](https://github.com/whitishbear/nhi-monitor))
- [ ] Write-ups for each project on my blog: [gilbertobi.com/blog](https://gilbertobi.com/blog)

## License

[MIT](LICENSE)
