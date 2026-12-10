-- auth_stub.sql - the minimum auth schema a restore of public needs.
--
-- Derived from production's catalog on 2026-12-06, not from memory of what
-- Supabase's auth schema looks like. Every object here exists because something
-- in public references it; nothing is here "just in case".
--
-- What public references, measured:
--   auth.uid()      1,300 times (functions, policies, views)
--   auth.role()         3 times
--   auth.users         10 references, columns used: id, email, created_at,
--                      raw_app_meta_data, encrypted_password
--   auth.sessions       2 references (revoke_user_sessions)
--   auth.refresh_tokens 1 reference  (revoke_user_sessions)
--
-- Run this BEFORE pg_restore --section=pre-data. The stub rows are inserted
-- BETWEEN --section=data and --section=post-data (see restore_sequence.md).

create schema if not exists auth;

-- The two JWT helpers public actually calls. GoTrue's real definitions read
-- request.jwt.claims; these do the same thing for the claims public uses.
create or replace function auth.uid() returns uuid
language sql stable as $$
  select coalesce(
    nullif(current_setting('request.jwt.claim.sub', true), ''),
    nullif(current_setting('request.jwt.claims', true), '')::jsonb ->> 'sub'
  )::uuid
$$;

create or replace function auth.role() returns text
language sql stable as $$
  select coalesce(
    nullif(current_setting('request.jwt.claim.role', true), ''),
    nullif(current_setting('request.jwt.claims', true), '')::jsonb ->> 'role'
  )::text
$$;

-- Only the columns public reads. Deliberately not a copy of GoTrue's table:
-- a stub that pretends to be the real thing is worse than one that is honestly
-- partial. GoTrue will not use this table; it has its own migrations.
create table if not exists auth.users (
  id                 uuid primary key,
  email              text,
  phone              text,
  created_at         timestamptz not null default now(),
  email_confirmed_at timestamptz,
  phone_confirmed_at timestamptz,
  raw_app_meta_data  jsonb not null default '{}'::jsonb,
  encrypted_password text
);

-- Referenced by revoke_user_sessions; empty is correct, sessions do not survive
-- a restore and should not.
create table if not exists auth.sessions (
  id      uuid primary key,
  user_id uuid not null references auth.users(id) on delete cascade
);
create table if not exists auth.refresh_tokens (
  id         bigserial primary key,
  session_id uuid references auth.sessions(id) on delete cascade
);
