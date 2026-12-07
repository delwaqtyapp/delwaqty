#!/bin/bash
set -u
cd /tmp/w971
python3 extract.py || exit 1
P="psql postgresql://postgres:@/postgres?host=/tmp/pgsyn -X"
$P -c "DROP DATABASE IF EXISTS rt2;" >/dev/null 2>&1
$P -c "CREATE DATABASE rt2;" >/dev/null 2>&1
R="psql postgresql://postgres:@/rt2?host=/tmp/pgsyn -X"
$R -f /tmp/harness.sql >/dev/null 2>&1
BEFORE=$($R -tAc "SELECT md5(prosrc) FROM pg_proc WHERE oid='public._pos_return_commission(uuid,numeric,numeric,numeric)'::regprocedure")
$R -f /tmp/m.sql >/dev/null 2>&1; echo "forward_exit=$?"
AFTER_FWD=$($R -tAc "SELECT md5(prosrc) FROM pg_proc WHERE oid='public._pos_return_commission(uuid,numeric,numeric,numeric,uuid)'::regprocedure")
$R -f /tmp/r.sql >/dev/null 2>&1; echo "rollback_exit=$?"
AFTER=$($R -tAc "SELECT md5(prosrc) FROM pg_proc WHERE oid='public._pos_return_commission(uuid,numeric,numeric,numeric)'::regprocedure")
echo "before=$BEFORE"
echo "after =$AFTER"
if [ "$BEFORE" = "$AFTER" ]; then echo "ROUND TRIP: identical"; else echo "ROUND TRIP: DIFFERS"; fi
$R -f /tmp/m.sql >/dev/null 2>&1; echo "forward2_exit=$?"
$R -tAc "SELECT position('pos_sale_return' in prosrc)>0 AND position('p_return_id IS NULL' in prosrc)>0 FROM pg_proc WHERE oid='public._pos_return_commission(uuid,numeric,numeric,numeric,uuid)'::regprocedure" 2>&1 | tail -2
