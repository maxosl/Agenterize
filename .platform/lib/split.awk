# Splits a shell command into simple commands, for rules.awk. It exits 3 if it can't read
# the command. Fields are separated by \037. Each output line is one of:
#   C <word>...   a simple command. If it only wraps another one (sudo, env, xargs, if),
#                 the wrapped command is printed instead, with its NAME=value words first
#   W <path>      the command writes to this file with > or >>
#   ( and )       a subshell starts or ends. { and } do the same for a group
#   Q <n>         text number n, such as the inside of $(...), runs from here
#   R <n>         the commands of text number n follow
#   P             the output of the last command goes to the next one
#   D <text>      a here-document for a database client
# In words, $() stands for the output of another command. $(TOP), $(GIT), $(HOOKS) and $(PWD)
# stand for the folders that git rev-parse and pwd print.

function word(){ if (has) { nw++; W[nw]=w } w=""; has=0 }
function base(x){ sub(/.*\//,"",x); return x }
function shell(x){ return base(x) ~ /^(ba|da|z|k|a)?sh$/ }
function flat(x){ gsub(/[\n\037]/," ",x); return x }
function queue(x){ Q[++qn]=x; print "Q" SEP qn }
function client(x){ return base(x) ~ /^(psql|pgcli|mysql|mariadb|mycli|sqlite3|sqlcmd|mongosh|mongo|redis-cli|valkey-cli|cqlsh|clickhouse-client|usql)$/ }
# Queues the inside of $(...) or `...`, and returns what stands for its output.
function output(x){ queue(x); gsub(/[ \t\n]*2>[ \t]*\/dev\/null/,"",x); gsub(/[ \t\n]+/," ",x); gsub(/^ | $/,"",x)
  if(x=="git rev-parse --show-toplevel") return "$(TOP)"
  if(x ~ /^git rev-parse (--path-format=absolute )?--(absolute-git-dir|git-dir|git-common-dir)$/) return "$(GIT)"
  if(x ~ /^git rev-parse (--path-format=absolute )?--git-path hooks$/) return "$(HOOKS)"
  if(x ~ /^pwd( -[LP])?$/) return "$(PWD)"
  return "$()" }

# Ends a simple command and prints it.
function cmd(  i,j,n,p,r,asg){
  word(); n=nw; nw=0; if (!n) return
  asg=""
  for(i=1;i<=n;i++){
    if(W[i] ~ /^[A-Za-z_][A-Za-z0-9_]*\+?=/) { asg=asg SEP flat(W[i]); continue }
    if(base(W[i]) !~ /^(sudo|doas|env|command|builtin|time|nohup|exec|xargs|nice|ionice|stdbuf|setsid|timeout|function|then|do|else|elif|if|while|until|!|\{)$/) break
    p=base(W[i])
    if(p=="{") print "{"
    if(p=="function") { i++; continue }
    # This only asks where a command is.
    if(p=="command" && W[i+1] ~ /^-p?[vV]/) { print "C" SEP "command"; return }
    while(i<n && W[i+1] ~ /^-/ && !opaque[p]) { i++
      if ((p=="sudo"&&W[i] ~ /^-[ugpCDhRTU]$/) || (p=="doas"&&W[i] ~ /^-[uC]$/) || (p=="env"&&W[i] ~ /^-[uCS]$/) ||
          (p=="xargs"&&W[i] ~ /^-[InPLsEda]$/) || (p=="nice"&&W[i]=="-n") || (p=="ionice"&&W[i] ~ /^-[cnpPu]$/) || (p=="stdbuf"&&W[i] ~ /^-[ioe]$/) || (p=="timeout"&&W[i] ~ /^-[ks]$/) || (p=="exec"&&W[i]=="-a")) i++ }
    if(p=="timeout" && i<n) i++
  }
  if(W[i]=="}") { print "}"; return }
  r="C" asg; for(j=i;j<=n;j++) r=r SEP flat(W[j])
  print r
  if(i>n) return
  if(base(W[i]) !~ /^(git|gh|glab|grep|rg|echo|printf|cat|tee)$/) for(j=i;j<=n;j++) if(client(W[j])) { for(p=1;p<=hn;p++) HC[p]=1; break }
  if(shell(W[i])) { if(reads(i,n)) fed(); for(j=i+1;j<n;j++) if(W[j] ~ /^-[A-Za-z]*c$/) { queue(W[j+1]); break } }
  if(base(W[i])=="eval") { r=""; for(j=i+1;j<=n;j++) r=r " " W[j]; queue(r) }
}
# Does a shell read its commands from standard input? Not if it is given a script or -c.
function reads(i,n,  j){ for(j=i+1;j<=n;j++) { if(W[j] ~ /^[-+]o$/) { j++; continue }
    if(W[j]=="-" || W[j]=="/dev/stdin" || W[j] ~ /^-[a-z]*s[a-z]*$/) return 1
    if(W[j] ~ /^-[A-Za-z]*c$/ || W[j] !~ /^[-+]/) return 0 }
  return 1 }
# A here-document that is waiting for its text belongs to this line, so the shell reads it.
function fed(  k){ for(k=1;k<=hn;k++) HS[k]=1 }

# Reads the here-documents H[from..hn], which start at i. Returns where they end.
function bodies(t,i,from,use,  k,e,ln,cmp,b,len){ len=length(t)
  for(k=from;k<=hn;k++){ b=""
    while(i<=len){ e=index(substr(t,i),"\n"); if(!e) e=len-i+2; ln=substr(t,i,e-1); i+=e; cmp=ln; if(HD[k]) sub(/^\t+/,"",cmp)
      if(cmp==H[k]) break; b=b ln "\n" }
    if(use&&HS[k]) queue(b); else if(use&&HC[k]) print "D" SEP flat(b) }
  hn=from-1; return i }
# At "<<": notes the here-document and returns the position of its last character.
function heredoc(t,i,  c,d,q){ i+=2; hn++; HD[hn]=0; HS[hn]=0; HC[hn]=0; d=""
  if(substr(t,i,1)=="-"){HD[hn]=1;i++} while(substr(t,i,1) ~ /[ \t]/) i++
  for(;i<=length(t);i++){ c=substr(t,i,1)
    if(c=="'"||c=="\""){ q=index(substr(t,i+1),c); if(!q) exit 3; d=d substr(t,i+1,q-1); i+=q; continue }
    if(c=="\\"){ i++; d=d substr(t,i,1); continue }
    if(c ~ /[ \t\n;&|<>()]/) break
    d=d c }
  H[hn]=d; return i-1 }

# Each of these starts after an opening mark and returns the position of the closing one.
function single(t,i,  q){ q=index(substr(t,i),"'"); if(!q) exit 3; return i+q-1 }
function ansi(t,i,  c){ for(;i<=length(t);i++){ c=substr(t,i,1); if(c=="\\"){i++;continue} if(c=="'") return i } exit 3 }
function tick(t,i,  c){ for(;i<=length(t);i++){ c=substr(t,i,1); if(c=="\\"){i++;continue} if(c=="`") return i } exit 3 }
function dquote(t,i,  c,d){ for(;i<=length(t);i++){ c=substr(t,i,1); d=substr(t,i+1,1)
    if(c=="\\"){i++;continue} if(c=="\"") return i
    if(c=="$"&&d=="("){ i=paren(t,i+2); continue }
    if(c=="$"&&d=="{"){ i=brace(t,i+2,1); continue }
    if(c=="`") i=tick(t,i+1) } exit 3 }
function brace(t,i,quoted,  c,d){ for(;i<=length(t);i++){ c=substr(t,i,1); d=substr(t,i+1,1)
    if(c=="\\"){i++;continue} if(c=="}") return i
    if(c=="'"&&!quoted){ i=single(t,i+1); continue }
    if(c=="\""){ i=dquote(t,i+1); continue }
    if(c=="$"&&d=="("){ i=paren(t,i+2); continue }
    if(c=="$"&&d=="{") i=brace(t,i+2,quoted) } exit 3 }
function paren(t,i,  c,d,p,depth,from){ depth=1; from=hn+1; p=" "
  for(;i<=length(t);i++){ c=substr(t,i,1); d=substr(t,i+1,1)
    if(c=="\\"){ i++; p="x"; continue }
    if(c=="'"){ i=single(t,i+1); p=c; continue }
    if(c=="$"&&d=="'"){ i=ansi(t,i+2); p=d; continue }
    if(c=="\""){ i=dquote(t,i+1); p=c; continue }
    if(c=="`"){ i=tick(t,i+1); p=c; continue }
    if(c=="$"&&d=="{"){ i=brace(t,i+2,0); p="}"; continue }
    if(c=="#"&&p ~ /[ \t\n;&|(]/){ while(i<length(t)&&substr(t,i+1,1)!="\n") i++; continue }
    if(c=="<"&&d=="<"&&substr(t,i+2,1)!="<"){ i=heredoc(t,i); p="x"; continue }
    if(c=="<"&&d=="<"){ i+=2; p=" "; continue }
    if(c=="\n"&&hn>=from){ i=bodies(t,i+1,from,0)-1; p="\n"; continue }
    if(c=="(") depth++
    if(c==")"&&!--depth) { hn=from-1; return i }
    p=c } exit 3 }

# After "((": the position of the last ")" of an arithmetic command. Returns 0 if these are two
# subshells, or if there are words in it that look like a command.
function arithmetic(t,i,  from,c,depth){ from=i; depth=0
  for(;i<=length(t);i++){ c=substr(t,i,1)
    if(c=="(") depth++
    if(c==")"&&!depth--) return substr(t,i+1,1)==")" && substr(t,from,i-from) !~ /[A-Za-z0-9_][ \t]+[A-Za-z0-9_-]*[A-Za-z]/ ? i+1 : 0 }
  return 0 }

function run(t,  i,c,d,n,q){ n=length(t)
  for(i=1;i<=n;i++){ c=substr(t,i,1); d=substr(t,i+1,1)
    if(c=="\\"){ if(d!="\n"){w=w d; has=1} i++; continue }
    if(c=="'"){ q=single(t,i+1); w=w substr(t,i+1,q-i-1); has=1; i=q; continue }
    if(c=="$"&&d=="'"){ q=ansi(t,i+2); w=w substr(t,i+2,q-i-2); has=1; i=q; continue }
    if(c=="$"&&d=="\"") continue
    if(c=="\""){ has=1; for(i++;i<=n;i++){ c=substr(t,i,1); d=substr(t,i+1,1); if(c=="\"")break
        if(c=="\\"&&d=="\n"){i++; continue}
        if(c=="\\"&&index("\"\\$`",d)){i++; w=w d; continue}
        if(c=="$"&&d=="("){ q=paren(t,i+2); w=w output(substr(t,i+2,q-i-2)); i=q; continue }
        if(c=="$"&&d=="{"){ q=brace(t,i+2,1); w=w substr(t,i,q-i+1); i=q; continue }
        if(c=="`"){ q=tick(t,i+1); w=w output(substr(t,i+1,q-i-1)); i=q; continue }
        w=w c } if(i>n) exit 3; continue }
    if(c=="$"&&d=="("){ q=paren(t,i+2); w=w (substr(t,i+2,1)=="(" ? "$()" : output(substr(t,i+2,q-i-2))); has=1; i=q; continue }
    if(c=="$"&&d=="{"){ q=brace(t,i+2,0); w=w substr(t,i,q-i+1); has=1; i=q; continue }
    if(c=="`"){ q=tick(t,i+1); w=w output(substr(t,i+1,q-i-1)); has=1; i=q; continue }
    if(c=="#"&&!has){ while(i<n&&substr(t,i+1,1)!="\n") i++; continue }
    if(c==" "||c=="\t"){ word(); continue }
    if(c=="<"&&d=="<"&&substr(t,i+2,1)!="<"){ if(w ~ /^[0-9]+$/){w="";has=0} word(); i=heredoc(t,i); continue }
    if(c=="<"&&d=="<"){ word(); i+=2; continue }
    if((c=="<"||c==">")&&d=="("){ word(); q=paren(t,i+2); queue(substr(t,i+2,q-i-2)); w="$()"; has=1; i=q; continue }
    if(c=="\n"&&hn){ cmd(); i=bodies(t,i+1,1,1)-1; continue }
    if(c=="&"&&d==">"){ word(); i++; if(substr(t,i+1,1)==">") i++; i=target(t,i+1,1); continue }
    if(c==">"||c=="<"){ if(w ~ /^[0-9]+$/){w="";has=0} word()
      if(d==c||d=="|"||(c=="<"&&d==">")){ i++; i=target(t,i+1,1) }
      else if(d=="&"){ i=target(t,i+2,c==">") }
      else i=target(t,i+1,c==">")
      continue }
    if(c=="("&&d=="("&&!has){ q=arithmetic(t,i+2); if(q){ i=q; continue } }
    if(c=="("||c==")"){ cmd(); print c; continue }
    if(c=="|"){ cmd(); if(d=="|") i++; else print "P"; continue }
    if(c==";"||c=="&"||c=="\n"){ cmd(); continue }
    w=w c; has=1 }
  cmd() }
# Reads the word after a redirection by letting run() continue: it marks the next word.
function target(t,i,write,  st,c,q,x,keep){ while(substr(t,i,1) ~ /[ \t]/) i++
  x=""
  for(;i<=length(t);i++){ c=substr(t,i,1)
    if(c=="\\"){ i++; x=x substr(t,i,1); continue }
    if(c=="'"){ q=single(t,i+1); x=x substr(t,i+1,q-i-1); i=q; continue }
    if(c=="\""){ q=dquote(t,i+1); keep=substr(t,i+1,q-i-1); x=x inner(keep); i=q; continue }
    if(c=="$"&&substr(t,i+1,1)=="("){ q=paren(t,i+2); x=x output(substr(t,i+2,q-i-2)); i=q; continue }
    if(c=="$"&&substr(t,i+1,1)=="{"){ q=brace(t,i+2,0); x=x substr(t,i,q-i+1); i=q; continue }
    if(c=="`"){ q=tick(t,i+1); x=x output(substr(t,i+1,q-i-1)); i=q; continue }
    if(c==">"&&x==""&&substr(t,i+1,1)=="("){ q=paren(t,i+2); queue(substr(t,i+2,q-i-2)); x="$()"; i=q; write=0; continue }
    if(c ~ /[ \t\n;&|<>()]/) break
    x=x c }
  if(write && x !~ /^([0-9]+-?|-)?$/ && x !~ /^\/dev\/(null|stdout|stderr|tty|fd\/.*)$/) print "W" SEP flat(x)
  return i-1 }
# The text between double quotes, with its commands queued.
function inner(t,  i,c,d,q,x){ x=""
  for(i=1;i<=length(t);i++){ c=substr(t,i,1); d=substr(t,i+1,1)
    if(c=="\\"&&index("\"\\$`",d)){ i++; x=x d; continue }
    if(c=="$"&&d=="("){ q=paren(t,i+2); x=x output(substr(t,i+2,q-i-2)); i=q; continue }
    if(c=="`"){ q=tick(t,i+1); x=x output(substr(t,i+1,q-i-1)); i=q; continue }
    x=x c }
  return x }

{ T=T (NR>1?"\n":"") $0 }
END { SEP="\037"; n0=split("then do else elif if while until ! {",o_," "); for(k0=1;k0<=n0;k0++) opaque[o_[k0]]=1
  hn=0; nw=0; Q[1]=T; qn=1
  for(kk=1;kk<=qn;kk++){ w="";has=0; hn=0; nw=0; if(kk>1) print "R" SEP kk; run(Q[kk]) } }
