"""Consonant-skeleton check: an English name must plausibly transliterate the Arabic name."""
import re
AL={'ب':'b p','ت':'t','ث':'t s th','ج':'j g','ح':'h','خ':'k h kh','د':'d','ذ':'d z dh','ر':'r','ز':'z','س':'s','ش':'s sh','ص':'s','ض':'d','ط':'t','ظ':'z d','غ':'g gh','ف':'f','ق':'q k g','ك':'k','ل':'l','م':'m','ن':'n','ه':'h','ة':'h t','و':'w','ي':'y','ى':'y','ئ':'y','ؤ':'w'}
AL={k:set(v.split()) for k,v in AL.items()}
def ar_sk(s):
    s=re.sub(r'[\u064B-\u0652\u0640]','',s)
    s=re.sub(r'^ال','',s.replace(' ',''))
    s=re.sub(r'(?<=[^\s])ال(?=..)','',s) if False else s
    return [c for c in s if c in AL]
def en_sk(s):
    s=s.lower(); s=re.sub(r'[^a-z ]','',s).replace(' ','')
    toks=re.findall(r'sh|kh|th|dh|gh|[bcdfghjklmnpqrstvwxyz]',s)
    return toks
def dist(a,b):
    n,m=len(a),len(b); D=[[0]*(m+1) for _ in range(n+1)]
    for i in range(n+1): D[i][0]=i
    for j in range(m+1): D[0][j]=j
    for i in range(1,n+1):
        for j in range(1,m+1):
            c=0 if b[j-1] in AL[a[i-1]] or (b[j-1]=='c' and 'k' in AL[a[i-1]]) else 1
            D[i][j]=min(D[i-1][j]+1,D[i][j-1]+1,D[i-1][j-1]+c)
    return D[n][m]
PFX=[('كفر',r'kafr|kafar|kufr'),('ميت',r'mit|meit|mitt'),('كوم',r'kom|kawm|kum'),('منشأة',r"munsha'?at|munshat|minshat|mansha'?at|manshat|munsha"),('محلة',r'mahallat|mahalla|mehallet|mahalat|mahallah'),('نجع',r'nagaa|naj`|naja|nag`|nag|najaa|naga'),('أبو',r'abu|abou|abo'),('ابو',r'abu|abou|abo'),('بني',r'bani|beni|bany'),('عزبة',r"izbat|ezbet|ezbat|azbat|`izbat|'izbat|ezba|ezbit"),('دير',r'dayr|deir|dair'),('برج',r'burj|borg|borj'),('نزلة',r'nazlat|nazla|nezlet'),('شبرا',r'shubra|shabra|shobra'),('قرية',r'qaryat|qarya|kafr')]
ART=r"(?<![a-z])(?:al|el|ash|as|at|ad|an|ar|az|ath|adh|ag|aj|ak|aq|ay|ah|ai|ab|aa|e)(?![a-z])"
def skel_ok(ar,en):
    a=re.sub(r'[\u064B-\u0652\u0640]','',ar).replace('أ','ا').replace('إ','ا').replace('آ','ا')
    e=en.lower().replace('`',"'")
    ok_pfx=True
    first=True
    while True:
        hit=False
        for ap,er in PFX:
            if a.startswith(ap):
                m=re.match(r"\s*(?:"+er+r")\b\s*",e)
                if first and ap in('كفر','ميت','كوم','نجع') and not m: return False,99
                if m: e=e[m.end():]; a=a[len(ap):]; hit=True
                break
        first=False
        if not hit: break
    e=re.sub(ART,' ',e)
    a=a.replace(' ','').replace('ال','')
    A=[c for c in a if c in AL]
    B=en_sk(e)
    d=dist(A,B)
    if abs(len(A)-len(B))>max(1,round(0.2*max(len(A),len(B)))): return False,d
    return d<=max(1,round(0.3*max(len(A),len(B)))), d
