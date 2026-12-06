# Security Policy

## Overview

Delwaqty takes security seriously. This document outlines our security practices and how to report vulnerabilities.

## Authentication

- Supabase Auth with JWT tokens
- Role-based access control (RBAC)
- Session management with automatic expiry
- Secure token storage

## Data Protection

- All API calls use HTTPS
- Sensitive data encrypted at rest
- Environment variables for secrets (never committed)
- RLS policies on all Supabase tables

## API Security

- Rate limiting on all endpoints
- Input validation and sanitization
- CORS configured per environment
- API key rotation policy

## Client REFERENCES and TRIGGER grants

Client roles (`anon`, `authenticated`) should hold only the privileges they use. REFERENCES and TRIGGER are the two privileges no sweep in this repo ever audited: 667's default-privilege sweep, 864's relation sweep and 448's anon surface all cover INSERT, UPDATE, DELETE, TRUNCATE and MAINTAIN and stop there. A role holding REFERENCES can create a foreign key pointing at the table; a role holding TRIGGER can create a trigger on it, and on a view that means an INSTEAD OF trigger.

Migration 906 revoked both privileges from `anon` and `authenticated` on every relation the migration applier can act as owner for, in `public` and `supabase_functions`, and removed them from the applier's default ACL in `public` so a new table no longer inherits them. `supabase_functions.hooks` and `supabase_functions.migrations` are reachable because the applier is a member of `supabase_functions_admin`; the extension relations are not, because it is not a member of `supabase_admin`.

What remains is measured residue that no migration can remove. `906_references_trigger_client_surface_test.sql` asserts this list in both directions, so it fails if a name appears or drops off.

| relations | owner | grantee | measured reason it cannot be revoked |
| --- | --- | --- | --- |
| `public.geography_columns`, `public.geometry_columns` (views), `public.spatial_ref_sys` (table) | `supabase_admin` | `anon`, `authenticated` | `postgres` is not a member of `supabase_admin` (`pg_has_role` = false; `supabase_admin` is the only superuser in the image), so `REVOKE` reports no error and changes nothing. Measured: `geography_columns` stayed at 4 grant rows. |
| `net._http_response`, `net.http_request_queue` | `supabase_admin` | `PUBLIC` | Same wall. Measured: `_http_response` stayed at 2 grant rows. |
| default ACLs in `public`, `graphql`, `graphql_public`, `supabase_functions` | `supabase_admin` | `anon`, `authenticated` | `ALTER DEFAULT PRIVILEGES FOR ROLE supabase_admin ... REVOKE REFERENCES, TRIGGER ON TABLES` fails with SQLSTATE 42501 (`permission denied to change default privileges`), row count unchanged 4 to 4 in all four schemas. |

The third row is why this class of finding can return: any object created later as `supabase_admin` in those schemas inherits the two privileges again. Closing it needs a role that can act as `supabase_admin`, which the migration applier cannot.

## Mobile Security

- App Check enabled in production
- Certificate pinning for API calls
- Obfuscation enabled for release builds
- No hardcoded secrets in binary

## Reporting Vulnerabilities

If you discover a security vulnerability, please report it responsibly:
1. Do NOT open a public GitHub issue
2. Email: security@delwaqty.com (when available)
3. Include detailed reproduction steps

## Security Checklist

- [ ] Environment variables configured
- [ ] RLS policies enabled on all tables
- [ ] API keys rotated periodically
- [ ] Dependencies updated regularly
- [ ] Code signed for release builds
