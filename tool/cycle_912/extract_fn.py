# Print the LAST definition (by migration order) of public.<name>(...) from supabase/migrations.
import sys,glob,re,os
repo=os.environ.get('REPO','.')
name=sys.argv[1]
sig=sys.argv[2] if len(sys.argv)>2 else ''
best=None
for f in sorted(glob.glob(repo+'/supabase/migrations/*.sql')):
    t=open(f).read()
    for m in re.finditer(r'CREATE OR REPLACE FUNCTION public\.'+re.escape(name)+r'\('+re.escape(sig),t):
        e=t.find('$function$',t.find('$function$',m.start())+10)
        if e<0: continue
        best=(f,t[m.start():e+len('$function$')]+';\n')
if not best: sys.exit('no definition of '+name)
sys.stderr.write(name+' <- '+os.path.basename(best[0])+'\n')
print(best[1])
