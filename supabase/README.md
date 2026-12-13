# Local Supabase database

The `migrations/` directory contains the ordered PostgreSQL schema, authorization, workflow, and audit migrations. `config.jsonc` is the local Supabase CLI configuration. The migrations assume the Supabase Auth schema and functions are available.

## Local setup

From the repository root, with Docker Desktop running and the Supabase CLI installed:

```powershell
supabase start
supabase migration up --local
```

The migration command applies pending local migrations. It does not reset the database or delete existing local records. Do not run `supabase db reset` against a database containing records that must be preserved, and do not link or push this project to a hosted database as part of local development.

The migrations do not seed user profiles, business transactions, or an opening stock balance. User profiles and capabilities must be provisioned through a trusted process; opening stock must come from the physical count at go-live.

## Authorization and audit

- Application tables use RLS; direct browser-side writes are restricted in favor of database RPCs.
- `dsm_function_owner` is a dedicated `NOLOGIN` role used by controlled `SECURITY DEFINER` functions.
- Harvest prices are stored per harvest; the Rp35,000/kg starting default does not recalculate existing records.
- Farmer payments support partial completion and FIFO allocation. Payment reversals require Bu Tuti's authorization and a reason.
- Database audit triggers preserve important financial, stock, and profile changes.

`tests/foundation_audit.sql` checks database catalog and authorization structure. It is not a substitute for workflow tests with authenticated Bu Tuti, Pak Dedi, and unauthorized test identities.

## Current implementation limits

Credit settlements, post-payment harvest financial adjustments, and corrections to already-paid payroll remain unavailable in the database implementation. Generic historical transactions must not be used as a substitute for operational harvest records or stock-ledger events.
