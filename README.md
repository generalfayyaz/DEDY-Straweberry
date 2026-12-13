# Dedy Strobery Manager

Dedy Strobery Manager (DSM) is a web-based operations tool for a strawberry farming and distribution business. It supports day-to-day farmer, harvest, inventory, sales, payment, payroll, and reporting workflows.

## Features

- Supabase Auth login, active application profiles, and a shared responsive navigation shell.
- Farmer records and operational harvest recording.
- Stock opening balance, stock movements, and inventory adjustments.
- Farmer payment obligations derived from recorded harvests, with partial payments, FIFO allocation, and authorized reversals.
- Sales drafts and confirmed handoffs that affect stock.
- Employee salary history and monthly payroll.
- Reports for harvests, completed sales, actual farmer payments, payroll payments, and reversals.
- Database-side validation, row-level security (RLS), controlled RPCs, and audit records for important changes.

## User roles and permissions

- **Bu Tuti** has the manager profile and the business-authorized manager capabilities, including correction of unpaid harvests, farmer payment reversals, credit-sale approval, and employee salary changes.
- **Pak Dedi** has a separate, limited profile. He is not a general manager; he can act only where a specific capability is granted, such as a required second approval for a harvest default-price change or payroll correction authorization.
- User profiles and capabilities must be provisioned by a trusted administrator. Hiding a page or button is not an authorization boundary; the database enforces sensitive operations.

## Technology

- Vanilla HTML, CSS, and JavaScript.
- Supabase JavaScript client and Supabase Auth.
- PostgreSQL with Supabase migrations, RLS, RPCs, and audit logging.
- Node.js, npm, ESLint, and Node's built-in test runner.

## Repository structure

```text
frontend/
  assets/                 Shared shell, styles, Supabase client, and utilities
  pages/                  Login and application modules
supabase/
  config.jsonc            Local Supabase configuration
  migrations/             Ordered PostgreSQL migrations
  tests/                  Database audit checks
scripts/
  build.js                Copies the frontend to dist/
tests/
  project.test.js         Project regression tests
docs/
  business/               Business decision checklist
  database/               Database plans and audit reports
  design/                 Design system
```

## Prerequisites

- Node.js and npm.
- Docker Desktop for the local Supabase stack.
- Supabase CLI with support for `supabase/config.jsonc`.
- Python is optional if using the static-server command below.

## Local installation and development

Run these commands from the repository root in PowerShell:

```powershell
npm.cmd ci
supabase start
supabase migration up --local
py -m http.server 3000 --directory frontend
```

Open `http://127.0.0.1:3000/pages/login/index.html`. The local frontend client is configured for the local Supabase endpoint, and the local Auth site URL uses `http://127.0.0.1:3000`. If Python is unavailable, serve the `frontend/` directory with another local static HTTP server on that origin.

`supabase migration up --local` applies pending local migrations; it does not reset the local database. Do not link this project to a hosted Supabase project for local development. The migrations contain schema and authorization logic, not production credentials or initial business records. Record the opening stock from the physical count at go-live.

## Environment configuration

The current static frontend does **not** load `.env` files or environment variables. Its local Supabase URL and publishable browser key are configured in `frontend/assets/supabase-client.js`; setting variables alone will not reconfigure the frontend.

Placeholders for a future environment-aware setup (not consumed by the current frontend):

```text
SUPABASE_URL=<local-or-approved-project-url>
SUPABASE_PUBLISHABLE_KEY=<publishable-browser-key>
SUPABASE_SERVICE_ROLE_KEY=<server-only-secret; never expose to browser code>
```

Never put a service-role key, database password, or personal access token in frontend code, a public repository, or a browser-delivered environment file. Use only a publishable/anon key in browser code and rely on RLS.

## Tests, lint, and build

```powershell
npm.cmd test
npm.cmd run lint
npm.cmd run build
git diff --check
```

The build copies `frontend/` into `dist/` and deletes/recreates an existing `dist/` directory. Preserve that directory before running the build if it contains work that must not be overwritten.

## Security notes

- Authentication checks in the frontend improve navigation flow but do not replace database authorization.
- RLS is enabled and forced for application tables; direct browser table writes are restricted in favor of authorized RPCs.
- Important financial and stock changes are recorded in the database audit log.
- Keep local Supabase runtime files and credentials out of version control; `.gitignore` and `supabase/.gitignore` exclude environment files and local runtime state.
- Do not use hosted database commands such as `supabase db push` as part of local development.

## Known limitations

- This repository has not been verified as deployed to a hosted Supabase project.
- Credit settlement, post-payment harvest financial adjustments, and corrections to already-paid payroll are not available in the current database implementation. Do not substitute generic historical transactions for an operational harvest or settlement workflow.
- Initial stock must be entered from the physical stock count; no opening balance is seeded.
- The static database audit checks catalog and authorization structure, but it does not replace authenticated workflow testing as Bu Tuti, Pak Dedi, and an unauthorized user.
