# Splits a shell command into simple commands: one per line, words joined by \037, redirections as ">" words.
function word(){ if (has) { L=L (L==""?"":SEP) w; } w=""; has=0 }
function base(x){ sub(/.*\//,"",x); return x }
function shell(x){ return base(x) ~ /^(ba|da|z|k)?sh$/ }
# Prints the command. If it wraps another (sudo, env, xargs, sh -c, eval), that one is printed or queued too.
function cmd(  a,m,i,j,r,u){ word(); if (L=="") return; print L; m=split(L,a,SEP); L=""; u=0
  for(i=1;i<=m;i++){
    if(a[i] ~ /^[A-Za-z_][A-Za-z0-9_]*=/) continue
    if(base(a[i]) ~ /^(sudo|env|command|time|nohup|exec|xargs|nice|timeout|then|do|else|if|while|until|!|\{)$/){ u=1
      while(i<m && (a[i+1] ~ /^-/ || a[i+1] ~ /^[0-9.]+[smhd]?$/)) { i++; if (a[i] ~ /^-[uIndPLs]$/) i++ }
      continue }
    break }
  if(i>m) return
  if(u){ r=a[i]; for(j=i+1;j<=m;j++) r=r SEP a[j]; print r }
  if(shell(a[i])) { for(j=i+1;j<m;j++) if(a[j] ~ /^-[a-z]*c$/){ Q[++qn]=a[j+1]; break } }
  if(a[i]=="eval") { r=""; for(j=i+1;j<=m;j++) r=r " " a[j]; Q[++qn]=r } }
# Skips here-document bodies. A body fed to a shell is queued as commands.
function bodies(t,i,  k,e,ln,cmp,b){ for(k=1;k<=hn;k++){ b=""
    while(i<=length(t)){ e=index(substr(t,i),"\n"); if(!e) e=length(t)-i+2; ln=substr(t,i,e-1); i+=e; cmp=ln; if(HD[k]) sub(/^\t+/,"",cmp)
      if(cmp==H[k]) break; b=b ln "\n" }
    if(HS[k]) Q[++qn]=b }
  hn=0; return i }
function run(t,  i,c,d,n,q,depth,sub_){ n=length(t)
  for(i=1;i<=n;i++){ c=substr(t,i,1); d=substr(t,i+1,1)
    if(c=="\\"){ if(d!="\n"){w=w d; has=1} i++; continue }
    if(c=="'"){ q=index(substr(t,i+1),"'"); if(!q) exit 3; w=w substr(t,i+1,q-1); has=1; i+=q; continue }
    if(c=="\""){ has=1; for(i++;i<=n;i++){ c=substr(t,i,1); if(c=="\"")break
        if(c=="\\"&&index("\"\\$`",substr(t,i+1,1))){i++; w=w substr(t,i,1); continue}
        if(c=="$"&&substr(t,i+1,1)=="("){ i=nest(t,i+2); w=w "$()"; continue }
        if(c=="`"){ q=index(substr(t,i+1),"`"); if(!q) exit 3; Q[++qn]=substr(t,i+1,q-1); w=w "$()"; i+=q; continue }
        w=w c } if(i>n) exit 3; continue }
    if(c=="$"&&d=="("){ i=nest(t,i+2); w=w "$()"; has=1; continue }
    if(c=="`"){ q=index(substr(t,i+1),"`"); if(!q) exit 3; Q[++qn]=substr(t,i+1,q-1); w=w "$()"; has=1; i+=q; continue }
    if(c=="#"&&!has){ while(i<=n&&substr(t,i,1)!="\n") i++; cmd(); continue }
    if(c==" "||c=="\t"){ word(); continue }
    if(c=="<"&&d=="<"&&substr(t,i+2,1)!="<"){ word(); i+=2; hn++; HD[hn]=0; split(L,a_,SEP); HS[hn]=shell(a_[1])
      if(substr(t,i,1)=="-"){HD[hn]=1;i++} while(substr(t,i,1) ~ /[ \t]/) i++
      match(substr(t,i),/^[^ \t\n;&|<>()]+/); d=substr(t,i,RLENGTH); i+=RLENGTH-1; gsub(/["'\\]/,"",d); H[hn]=d; continue }
    if(c=="<"&&d=="<"){ word(); i+=2; continue }
    if(c=="\n"&&hn){ cmd(); i=bodies(t,i+1)-1; continue }
    if(c==">"||c=="<"){ if(w ~ /^[0-9]+$/) {w="";has=0} word(); if(d==c||d=="&"||d=="|"){i++}; L=L (L==""?"":SEP) (c==">"?(d=="&"?">&":">"):"<"); continue }
    if(c=="&"&&d==">"){ word(); i++; L=L (L==""?"":SEP) ">"; continue }
    if(c==";"||c=="&"||c=="|"||c=="\n"||c=="("||c==")"){ if((c=="("||c==")")) { cmd(); print c; continue } cmd(); continue }
    w=w c; has=1 }
  cmd() }
function nest(t,i,  d,st,c,q){ d=1; st=i; for(;i<=length(t);i++){ c=substr(t,i,1); if(c=="\\"){i++;continue}
    if(c=="'"){ q=index(substr(t,i+1),"'"); if(!q) exit 3; i+=q; continue }
    if(c=="(")d++; if(c==")"){d--; if(!d){ Q[++qn]=substr(t,st,i-st); return i}} } exit 3 }
{ T=T (NR>1?"\n":"") $0 }
END { SEP="\037"; hn=0; Q[1]=T; qn=1; for(kk=1;kk<=qn;kk++){ w="";has=0;L=""; hn=0; run(Q[kk]) } }
