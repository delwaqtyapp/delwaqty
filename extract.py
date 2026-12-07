import subprocess
fwd = open('/tmp/w971/supabase/migrations/1097_pos_return_commission_credit_when_settled.sql').read()
i = fwd.index('DO $migration$'); j = fwd.index('$migration$;', i) + len('$migration$;')
open('/tmp/m.sql', 'w').write(fwd[i:j])
rb = open('/tmp/w971/supabase/rollback/1097_pos_return_commission_credit_when_settled_rollback.sql').read()
i = rb.index('DO $rollback$'); j = rb.index('$rollback$;', i) + len('$rollback$;')
open('/tmp/r.sql', 'w').write(rb[i:j])
print('extracted')
