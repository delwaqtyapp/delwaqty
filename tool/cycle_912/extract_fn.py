# Print the LAST definition (by migration order) of public.<name>(...) from supabase/migrations.
#
# The body delimiter is whatever the definition actually opened with: most files
# use $function$, 675 uses $body$. The previous version looked only for
# $function$, so a $body$ definition was skipped and the script printed an OLDER
# body instead - a harness run then compared real output against text that is not
# the text that ran, and went green. A delimiter this script cannot find is now an
# error, never a fallback.
import sys,glob,re,os
repo=os.environ.get('REPO','.')
name=sys.argv[1]
sig=sys.argv[2] if len(sys.argv)>2 else ''
def order(p):
    m=re.match(r'(\d+)',os.path.basename(p))
    return (int(m.group(1)) if m else -1, os.path.basename(p))
best=None
for f in sorted(glob.glob(repo+'/supabase/migrations/*.sql'), key=order):
    t=open(f).read()
    for m in re.finditer(r'CREATE OR REPLACE FUNCTION public\.'+re.escape(name)+r'\('+re.escape(sig),t):
        head=t[m.start():m.start()+4000]
        d=re.search(r'\$[A-Za-z_0-9]*\$',head)
        if not d:
            sys.exit('no dollar-quoted body for '+name+' in '+os.path.basename(f))
        tag=d.group(0)
        b=t.find(tag,m.start())
        e=t.find(tag,b+len(tag))
        if e<0:
            sys.exit('unterminated '+tag+' body for '+name+' in '+os.path.basename(f))
        best=(f,t[m.start():e+len(tag)]+';')
if not best: sys.exit('no definition of '+name)
sys.stderr.write(name+' <- '+os.path.basename(best[0])+'\n')
print(best[1])
