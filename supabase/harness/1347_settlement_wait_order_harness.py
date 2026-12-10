#!/usr/bin/env python3
"""Exercise installed 1347 with real sessions, not extracted/rebuilt SQL.

Run after the full-chain bootstrap. Pass only the disposable stack's literal
127.0.0.1 URL, with callbacks stopped. Makes and drops a private clone. Requires
psycopg2. No writes to the template.

The clone needs a source with no other session attached, and the Supabase image
attaches two of its own at postmaster start (pg_cron's launcher and pg_net's
worker). They reconnect within a second of being terminated, so this closes the
source to new connections for the length of the copy instead: datallowconn=false,
the two sessions ended once, CREATE DATABASE ... TEMPLATE, then the source is
reopened in a finally whatever happens. A source that cannot be quieted is
reported as "the runner could not give me a clean database" - never as a finding
about lock order.

    HARNESS_CONFIRM_DISPOSABLE=yes python3 \
      supabase/harness/1347_settlement_wait_order_harness.py \
      postgresql://postgres:postgres@127.0.0.1:54322/postgres
"""
import concurrent.futures
from contextlib import ExitStack
import os
import re
import sys
import time
from urllib.parse import urlsplit
from uuid import uuid4

import psycopg2
from psycopg2 import sql


def execute(db, query, args=()):
    with db.cursor() as cursor:
        cursor.execute(query, args)
        return cursor.fetchall() if cursor.description else None


def check(value, message):
    if not value:
        raise RuntimeError(message)


def fixture(db):
    names = ('merchant_user', 'captain_user', 'holder_user', 'customer',
             'merchant', 'captain', 'holder', 'locked_order', 'handoff_order', 'obligation')
    ids = {name: str(uuid4()) for name in names}
    ids['holder'], ids['captain'] = sorted((ids['holder'], ids['captain']))
    for name in names[:4]:
        value = ids[name]
        execute(db, 'INSERT INTO auth.users(id,email) VALUES (%s,%s)',
                (value, value + '@qa.invalid'))
    execute(db, '''INSERT INTO public.merchants(id,owner_user_id,name,type,status)
                  VALUES (%(merchant)s,%(merchant_user)s,'wait-order fixture','restaurant','active')''', ids)
    execute(db, '''INSERT INTO public.drivers(id,user_id,full_name) VALUES
                  (%(captain)s,%(captain_user)s,'scanner'),(%(holder)s,%(holder_user)s,'former holder')''', ids)
    execute(db, '''INSERT INTO public.driver_insurance_accounts(driver_id,balance) VALUES
                  (%(captain)s,100),(%(holder)s,100)
                  ON CONFLICT (driver_id) DO UPDATE SET balance=100''', ids)
    execute(db, '''INSERT INTO public.orders
                (id,user_id,merchant_id,driver_id,status,payment_status,payment_method,subtotal,delivery_fee,total_amount)
                VALUES (%(locked_order)s,%(customer)s,%(merchant)s,%(captain)s,'delivered','pending','cash',100,15,115),
                       (%(handoff_order)s,%(customer)s,%(merchant)s,%(captain)s,'delivered','pending','cash',100,15,115)''', ids)
    execute(db, '''INSERT INTO public.driver_obligations(id,order_id,merchant_id,driver_id,kind,amount,owed_to,due_at)
                  VALUES (%(obligation)s,%(locked_order)s,%(merchant)s,%(captain)s,'goods',100,'merchant',now())''', ids)
    execute(db, '''INSERT INTO public.driver_insurance_reservations(order_id,driver_id,amount,status)
                  VALUES (%(locked_order)s,%(holder)s,10,'released')''', ids)
    execute(db, '''INSERT INTO public.direct_handoffs(order_id,merchant_id,driver_id,amount,state)
                  VALUES (%(handoff_order)s,%(merchant)s,%(captain)s,100,'pending')''', ids)
    execute(db, '''INSERT INTO public.driver_insurance_reservations(order_id,driver_id,amount,status)
                  VALUES (%(handoff_order)s,%(captain)s,0,'released')''', ids)
    ids['token'] = uuid4().hex
    execute(db, '''INSERT INTO public.merchant_remittance_tokens(merchant_id,token,amount,expires_at,created_by)
                  VALUES (%(merchant)s,%(token)s,100,now()+interval '10 minutes',%(merchant_user)s)''', ids)
    db.commit()
    return ids


def wait_for(observer, future, waiter, blocker, label):
    deadline = time.monotonic() + 5
    while time.monotonic() < deadline:
        if future.done():
            raise RuntimeError(f'{label}: RPC completed without reaching the expected wait: {future.result()}')
        if blocker.get_backend_pid() in execute(observer, 'SELECT pg_blocking_pids(%s)',
                                                (waiter.get_backend_pid(),))[0][0]:
            return
        time.sleep(.04)
    raise RuntimeError(f'{label}: RPC never waited on the expected blocker')


def lock(db, relation, column, value, *, probe=False):
    statement = sql.SQL('SELECT 1 FROM public.{} WHERE {}=%s FOR UPDATE' + (' NOWAIT' if probe else '')).format(
        sql.Identifier(relation), sql.Identifier(column))
    check(execute(db, statement, (value,)) == [(1,)], f'{relation}: expected one fixture row')


def auth_call(db, user):
    execute(db, "SET LOCAL statement_timeout='15s'")
    execute(db, "SELECT set_config('request.jwt.claim.sub',%s,true)", (user,))
    execute(db, 'SET LOCAL ROLE authenticated')


def run(connect, ids):
    with ExitStack() as stack:
        def session():
            c = connect()
            stack.callback(c.close)
            return c
        order, account, call, probe, observer = (session() for _ in range(5))
        observer.autocommit = True
        with concurrent.futures.ThreadPoolExecutor(max_workers=1) as pool:
            # Full QR path: block the order, then the released prior holder's
            # account. Observe the next resource is still free at each barrier.
            lock(order, 'orders', 'id', ids['locked_order'])
            lock(account, 'driver_insurance_accounts', 'driver_id', ids['holder'])
            auth_call(call, ids['captain_user'])
            future = pool.submit(execute, call, 'SELECT public.captain_confirm_remittance_qr(%s)', (ids['token'],))
            try:
                wait_for(observer, future, call, order, 'QR order-before-obligation')
                lock(probe, 'driver_obligations', 'id', ids['obligation'], probe=True)
                probe.rollback()
                order.rollback()
                wait_for(observer, future, call, account, 'QR released holder before scanner')
                lock(probe, 'driver_insurance_accounts', 'driver_id', ids['captain'], probe=True)
                probe.rollback()
            finally:
                order.rollback()
                account.rollback()
                probe.rollback()
            value = future.result(timeout=5)[0][0]
            check(value.get('ok') is True, f'QR failed after releasing the ordered locks: {value}')
            execute(call, 'RESET ROLE')
            check(execute(call, 'SELECT status,settled_amount FROM public.driver_obligations WHERE id=%s',
                          (ids['obligation'],)) == [('settled', 100)], 'QR did not settle the expected row for 100')
            call.rollback()
            print('PASS: QR waited for the order, then the released holder, then settled 100')

            # A merchant confirmation arrives while the captain's opposite
            # confirmation is uncommitted. It must refresh after the order wait.
            lock(order, 'orders', 'id', ids['handoff_order'])
            execute(order, """UPDATE public.direct_handoffs SET state='driver_confirmed',driver_confirmed_at=now()
                           WHERE order_id=%s""", (ids['handoff_order'],))
            lock(account, 'driver_insurance_accounts', 'driver_id', ids['captain'])
            auth_call(call, ids['merchant_user'])
            future = pool.submit(execute, call, 'SELECT public.confirm_handoff(%s)', (ids['handoff_order'],))
            try:
                wait_for(observer, future, call, order, 'handoff blocked by order')
                order.commit()
                wait_for(observer, future, call, account, 'handoff refresh before account')
                for relation in ('driver_insurance_reservations', 'direct_handoffs'):
                    lock(probe, relation, 'order_id', ids['handoff_order'], probe=True)
                probe.rollback()
            finally:
                order.rollback()
                account.rollback()
                probe.rollback()
            value = future.result(timeout=5)[0][0]
            check(value.get('ok') is True, f'handoff was refused after lock release: {value}')
            execute(call, 'RESET ROLE')
            check(execute(call, 'SELECT state FROM public.direct_handoffs WHERE order_id=%s',
                          (ids['handoff_order'],)) == [('both_confirmed',)], 'handoff did not confirm both sides')
            call.rollback()
            print('PASS: handoff refreshed after waiting for the order and left reservation and handoff rows free while waiting for the account')


def main():
    if len(sys.argv) != 2 or os.environ.get('HARNESS_CONFIRM_DISPOSABLE') != 'yes':
        raise SystemExit('Set HARNESS_CONFIRM_DISPOSABLE=yes and pass the disposable local stack URL')
    dsn = sys.argv[1]
    u = urlsplit(dsn)
    if u.scheme not in ('postgres', 'postgresql') or u.hostname != '127.0.0.1' or u.query or u.fragment \
            or not u.port or not re.fullmatch(r'/[a-zA-Z0-9_]+', u.path) or not u.username:
        raise SystemExit('Refusing anything except an explicit 127.0.0.1 PostgreSQL URL without overrides')
    if any(key.startswith('PG') for key in os.environ):
        raise SystemExit('Unset all PG* environment variables before running the disposable harness')
    dbname = 'qa1347_' + uuid4().hex
    # The registry check gets its own connection, and that connection is closed before
    # the clone is attempted. A session still open on the source is one of the reasons
    # CREATE DATABASE ... TEMPLATE fails with ObjectInUse, and it would be this
    # process's own - the harness refusing to run because the harness is connected.
    probe = psycopg2.connect(dsn, connect_timeout=5, options='')
    try:
        check(execute(probe, 'SELECT version FROM supabase_migrations.schema_migrations WHERE version=%s',
                      ('1347',)) == [('1347',)], 'template has not registered 1347')
    finally:
        probe.close()
    # CREATE DATABASE cannot run inside a transaction block, and the connection that
    # issues it must not be attached to the database being copied. template1 is a
    # different database, so the clone is created from a session that is not on the
    # source. What this cannot fix is a session this process does not own; the job
    # fails loudly on that instead of blaming the lock order.
    admin = psycopg2.connect(dsn, dbname='template1', connect_timeout=5, options='')
    admin.autocommit = True
    source = u.path[1:]
    created = False
    quieted = False
    try:
        # Preparation, once, not a retry. A failure here is the runner's, and it is
        # named as such: CREATE DATABASE ... TEMPLATE failing for a reason that is not
        # the lock order used to read exactly like the lock order being wrong.
        try:
            execute(admin, sql.SQL('ALTER DATABASE {} WITH ALLOW_CONNECTIONS false').format(sql.Identifier(source)))
            quieted = True
            sessions = execute(admin, sql.SQL(
                'SELECT pid, usename, coalesce(backend_type, {}) FROM pg_stat_activity '
                'WHERE datname = {} AND pid <> pg_backend_pid()').format(
                    sql.Literal('client backend'), sql.Literal(source))) or []
            for pid, usename, backend in sessions:
                print(f'ending a session on the source: pid={pid} user={usename} type={backend}')
                execute(admin, sql.SQL('SELECT pg_terminate_backend({})').format(sql.Literal(pid)))
            execute(admin, sql.SQL('CREATE DATABASE {} TEMPLATE {}').format(
                sql.Identifier(dbname), sql.Identifier(source)))
            created = True
        except psycopg2.Error as exc:
            raise SystemExit(f'the runner could not give me a clean database: {str(exc).strip()}')
        def connect():
            return psycopg2.connect(dsn, dbname=dbname, connect_timeout=5, options='')
        initial = connect()
        try:
            ids = fixture(initial)
        finally:
            initial.close()
        run(connect, ids)
    finally:
        try:
            if created:
                execute(admin, sql.SQL('DROP DATABASE {} WITH (FORCE)').format(sql.Identifier(dbname)))
        finally:
            try:
                # Reopened even when the run failed above: the source is the stack's
                # real database, and leaving it closed would break every later step.
                if quieted:
                    execute(admin, sql.SQL('ALTER DATABASE {} WITH ALLOW_CONNECTIONS true').format(sql.Identifier(source)))
            finally:
                admin.close()


if __name__ == '__main__':
    main()
