import sys,re
import os
W=os.environ.get('REPO','.')+'/'
mig=open(W+'supabase/migrations/1116_refusal_debt_and_reversal.sql').read().split('\n')
rb=open(W+'supabase/rollback/1116_refusal_debt_and_reversal_rollback.sql').read().split('\n')
b533=open(W+'supabase/migrations/533_merchant_commission_wallet.sql').read().split('\n')
def L(a,b,n): return '\n'.join(n[a-1:b])+'\n'
def find(n,pat,start=0):
    for i,l in enumerate(n):
        if i>=start and pat in l: return i+1
    raise SystemExit('missing '+pat)
out=os.environ.get('OUT','/tmp/cyc912').rstrip('/')+'/'
mut = len(sys.argv)>1 and sys.argv[1]=='mutate'
mut2 = len(sys.argv)>1 and sys.argv[1]=='mutate2'
# base: real 533 pieces, stubbed limits
base = L(13,25,b533)+L(54,80,b533)
a=find(b533,'-- Append-only: ledger'); z=find(b533,'DROP TRIGGER IF EXISTS mwc_append_only')
base += L(a,z-1,b533)
base += "CREATE FUNCTION public._mwallet_limits(p_merchant uuid, OUT o_grace_hours integer, OUT o_debt_cap numeric) LANGUAGE plpgsql AS $$ BEGIN o_grace_hours:=12; o_debt_cap:=500; END $$;\n"
a=find(b533,'CREATE OR REPLACE FUNCTION public._merchant_lock_state'); z=find(b533,'REVOKE ALL ON FUNCTION public._mwallet_post')
base += L(a,z,b533)
# 749's real patch of _mwallet_post (P-MWALLET2), so the pre-image is the real one.
b749=open(W+'supabase/migrations/749_settlement_fix.sql').read().split('\n')
a=find(b749,'-- P-MWALLET2'); z=find(b749,'-- P-DISPATCH')
base += ("ALTER TABLE public.merchant_commission_accounts ADD COLUMN IF NOT EXISTS grace_hours_at_start integer;\n"
 "CREATE FUNCTION public._resolve_grace_hours(t text, e uuid, r uuid) RETURNS integer LANGUAGE sql AS $$ SELECT 12 $$;\n"
 "CREATE FUNCTION public._merchant_region(m uuid) RETURNS uuid LANGUAGE sql AS $$ SELECT NULL::uuid $$;\n") + L(a,z-1,b749)
open(out+'01_base.sql','w').write(base)
# up: real 912 text
a=find(mig,"the merchant's fee is a named kind"); z=find(mig,'$re912$;')
up = L(a,z,mig)
a=find(mig,'the refusal fee is not debt for the lock'); z=find(mig,'REVOKE ALL ON FUNCTION public._merchant_lock_state')
up += L(a,z,mig)
# the up text defines _mwallet_post then re912 then lock state: first-apply needs re912 as no-op
if mut2:
    k="WHEN v_cbal >= COALESCE(v_buf, 0) THEN NULL ELSE grace_started_at"
    assert k in up
    up=up.replace(k,"WHEN v_new >= COALESCE(v_buf, 0) THEN NULL ELSE grace_started_at")
open(out+'02_up.sql','w').write(up)
# rollback: restore 533 bodies + money block slice
a=find(rb,'CREATE OR REPLACE FUNCTION public._mwallet_post'); z=find(rb,'REVOKE ALL ON FUNCTION public._merchant_lock_state')
r = L(a,z,rb)
a=find(rb,'DO $rb912$'); z=find(rb,'  -- The debt table stays with its rows')
r += L(a,z-1,rb)+"END\n$rb912$;\n"
if mut:
    k="        OR l.id IN (SELECT c.ledger_id FROM public._912_cancellation_rows c)\n"
    assert k in r
    r=r.replace(k,"")
open(out+'03_rollback.sql','w').write(r)
a=find(mig,'DO $re912$'); z=find(mig,'$re912$;')
open(out+'04_re912.sql','w').write(L(a,z,mig))
# item 9: the retained customer_delivery_debts table. The real A0 acceptance block and
# the real CREATE TABLE slice, run against a table that holds a row.
a=find(mig,"  IF to_regclass('public.customer_delivery_debts') IS NOT NULL THEN")
z=find(mig,"customer_delivery_debts retained",a)+1
open(out+'r_blk.sql','w').write("DO $a0$ DECLARE v_missing text; BEGIN\n"+L(a,z+1,mig)+"END $a0$;\n")
a=find(mig,"CREATE TABLE IF NOT EXISTS public.customer_delivery_debts")
z=find(mig,"GRANT SELECT, INSERT, UPDATE ON public.customer_delivery_debts",a)
open(out+'r_tbl.sql','w').write(L(a,z,mig))
# items 3 and 4: the dispute read path and the checkout-block read, real function text on stub tables.
a=find(mig,"CREATE OR REPLACE FUNCTION public.get_my_order_block()")
z=find(mig,"an admin settles the debt against a transfer he saw",a)
d=L(a,z-1,mig)
a=find(mig,"CREATE OR REPLACE FUNCTION public.merchant_dispute_refusal_fee(")
z=find(mig,"───── grants",a)
d+=L(a,z-1,mig)
open(out+'d_fns.sql','w').write(d)

# the REAL permission and scope helpers (latest definition of each across the migrations)
import subprocess
real=''
for n in ['_is_owner_uid','_is_active_admin_uid','is_admin','_admin_covers_region','has_financial_permission','_admin_scope_allows']:
    real+=subprocess.check_output([sys.executable,os.path.dirname(os.path.abspath(__file__))+'/extract_fn.py',n],env=dict(os.environ,REPO=W.rstrip('/'))).decode()+'\n'
open(out+'d_real.sql','w').write(real)

# 970: real wallet_pay and _ensure_wallet text for the stage that runs the real 970 file
real=''
for n,sg in [('_ensure_wallet',''),('wallet_pay','p_user_id uuid')]:
    real+=subprocess.check_output([sys.executable,os.path.dirname(os.path.abspath(__file__))+'/extract_fn.py',n,sg],env=dict(os.environ,REPO=W.rstrip('/'))).decode()+'\n'
open(out+'p_real.sql','w').write(real)
import shutil
shutil.copy(W+'supabase/migrations/1117_pay_my_delivery_debt.sql',out+'p_970.sql')
shutil.copy(W+'supabase/rollback/1117_pay_my_delivery_debt_rollback.sql',out+'p_970_rb.sql')
