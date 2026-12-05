// Edge execution tests for supabase/functions/create-admin/index.ts:
// mocked-GoTrue + recorded RPCs in a vm, same style as
// tool/edge_staff_admin_test.cjs. Covers the authorization gate regression
// (the handler used to call the non-existent unprefixed is_active_admin_uid,
// so every caller got a 403) and the owner path the comment promises
// ("active admin or the owner").
const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const { stripTypeScriptTypes } = require('node:module');
const { webcrypto } = require('node:crypto');

const FILE = 'supabase/functions/create-admin/index.ts';
const CALLER_ID = '00000000-0000-4000-8000-0000000000aa';
const NEW_USER_ID = '00000000-0000-4000-8000-0000000000bb';

function loadHandler({ activeAdmin = false, owner = false } = {}) {
  let handler;
  const rpcCalls = []; // [name, args]
  const gotrue = []; // 'createUser' | 'deleteUser'
  const source = fs.readFileSync(FILE, 'utf8').replace(
    /^import \{ createClient \} from .*;\r?\n/m, '',
  );
  const context = {
    Request, Response, URL, TextEncoder, crypto: webcrypto,
    Deno: {
      env: { get: (key) => ({
        SUPABASE_URL: 'https://example.invalid',
        SUPABASE_SERVICE_ROLE_KEY: 'test-service-key',
      })[key] },
      serve: (callback) => { handler = callback; },
    },
    createClient: () => ({
      auth: {
        getUser: async (token) =>
          token
            ? { data: { user: { id: CALLER_ID } }, error: null }
            : { data: { user: null }, error: { message: 'session missing' } },
        admin: {
          createUser: async () => {
            gotrue.push('createUser');
            return { data: { user: { id: NEW_USER_ID } }, error: null };
          },
          deleteUser: async () => {
            gotrue.push('deleteUser');
            return { error: null };
          },
        },
      },
      rpc: async (name, args) => {
        rpcCalls.push([name, args]);
        if (name === '_is_active_admin_uid') return { data: activeAdmin, error: null };
        if (name === '_is_owner_uid') return { data: owner, error: null };
        if (name === '_admin_exec_create') return { data: null, error: null };
        return { data: null, error: { message: 'unknown rpc ' + name } };
      },
    }),
  };
  vm.runInNewContext(stripTypeScriptTypes(source), vm.createContext(context));
  return { handler, rpcCalls, gotrue };
}

function post(body) {
  return new Request('https://example.invalid/create-admin', {
    method: 'POST',
    headers: {
      Authorization: 'Bearer test-token',
      'Content-Type': 'application/json',
    },
    body: JSON.stringify(body),
  });
}

const VALID = {
  email: 'new.admin@example.com',
  password: 'password123',
  full_name: 'New Admin',
};

test('active admin is authorized and the real helper names are called', async () => {
  const { handler, rpcCalls, gotrue } = loadHandler({ activeAdmin: true });
  const res = await handler(post(VALID));
  assert.equal(res.status, 200);
  const body = await res.json();
  assert.equal(body.adminId, NEW_USER_ID);
  assert.deepEqual(gotrue, ['createUser']);
  const names = rpcCalls.map(([n]) => n);
  // Regression: the unprefixed is_active_admin_uid does not exist on prod.
  assert.ok(!names.includes('is_active_admin_uid'));
  assert.ok(names.includes('_is_active_admin_uid'));
  assert.ok(names.includes('_is_owner_uid'));
  assert.ok(names.includes('_admin_exec_create'));
  const promote = rpcCalls.find(([n]) => n === '_admin_exec_create');
  assert.equal(promote[1].p_actor, CALLER_ID);
  assert.equal(promote[1].p_user_id, NEW_USER_ID);
});

test('owner who is not an active admin is authorized (owner path)', async () => {
  const { handler, gotrue } = loadHandler({ activeAdmin: false, owner: true });
  const res = await handler(post(VALID));
  assert.equal(res.status, 200);
  assert.deepEqual(gotrue, ['createUser']);
});

test('neither admin nor owner gets 403 and no side effects', async () => {
  const { handler, rpcCalls, gotrue } = loadHandler({ activeAdmin: false, owner: false });
  const res = await handler(post(VALID));
  assert.equal(res.status, 403);
  assert.deepEqual(gotrue, []);
  assert.deepEqual(rpcCalls.map(([n]) => n).filter((n) => n === '_admin_exec_create'), []);
});

const REGION = '00000000-0000-4000-8000-0000000000cc';

test('a region without a scope is refused before any identity is created', async () => {
  const { handler, rpcCalls, gotrue } = loadHandler({ activeAdmin: true });
  const res = await handler(post({ ...VALID, region_id: REGION }));
  assert.equal(res.status, 400);
  assert.match((await res.json()).error, /scope is required/);
  assert.deepEqual(gotrue, []);
  assert.deepEqual(rpcCalls.filter(([n]) => n === '_admin_exec_create'), []);
});

test('an unknown scope value is refused, not defaulted', async () => {
  const { handler, gotrue } = loadHandler({ activeAdmin: true });
  for (const scope of ['', 'everything', 'DESCENDANTS']) {
    const res = await handler(post({ ...VALID, region_id: REGION, scope }));
    assert.equal(res.status, 400, `scope=${JSON.stringify(scope)}`);
  }
  assert.deepEqual(gotrue, []);
});

test('an explicit scope is passed through unchanged', async () => {
  for (const scope of ['self', 'descendants']) {
    const { handler, rpcCalls } = loadHandler({ activeAdmin: true });
    const res = await handler(post({ ...VALID, region_id: REGION, scope }));
    assert.equal(res.status, 200);
    const promote = rpcCalls.find(([n]) => n === '_admin_exec_create');
    assert.equal(promote[1].p_scope, scope);
    assert.equal(promote[1].p_region_id, REGION);
  }
});

test('no region and no scope still creates the admin, with no scope sent', async () => {
  const { handler, rpcCalls } = loadHandler({ activeAdmin: true });
  const res = await handler(post(VALID));
  assert.equal(res.status, 200);
  const promote = rpcCalls.find(([n]) => n === '_admin_exec_create');
  assert.equal(promote[1].p_scope, null);
});
