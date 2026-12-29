# Flattens JSON to "path<TAB>value" lines. In values, backslash, newline and tab stay escaped as \\ \n \t.
function die(m){ bad=1; exit 3 }
function ws(){ while (substr(s,p,1) ~ /[ \t\r\n]/ && p<=n) p++ }
function hex(h, i,v){ v=0; h=tolower(h); for(i=1;i<=length(h);i++) v=v*16+index("0123456789abcdef",substr(h,i,1))-1; return v }
function str(   o,c,e,q,rest,v){
  p++; o=""
  while (1) {
    rest=substr(s,p,4096); q=match(rest,/["\\]/)
    if (!q) { if (p+4096>n) die("string"); o=o rest; p+=4096; continue }
    o=o substr(rest,1,q-1); p+=q-1; c=substr(s,p,1)
    if (c=="\"") { p++; gsub(/\t/,"\\t",o); gsub(/\n/,"\\n",o); return o }
    e=substr(s,p+1,1); p+=2
    if (e=="n") o=o "\\n"; else if (e=="t") o=o "\\t"; else if (e=="\\") o=o "\\\\"
    else if (e=="r"||e=="b"||e=="f") o=o " "; else if (e=="/"||e=="\"") o=o e
    else if (e=="u") { v=hex(substr(s,p,4)); p+=4; o=o ((v>=32&&v<127)? (v==92?"\\\\":sprintf("%c",v)) : (v==10?"\\n":(v==9?"\\t":"?"))) }
    else die("escape")
  }
}
function val(path,  c,k,i,m){
  ws(); c=substr(s,p,1)
  if (c=="{") { p++; ws(); if (substr(s,p,1)=="}") {p++; return}
    while(1){ ws(); if(substr(s,p,1)!="\"") die("key"); k=str(); ws(); if(substr(s,p,1)!=":") die("colon"); p++
      val(path "." k); ws(); c=substr(s,p,1); p++; if(c=="}") return; if(c!=",") die("object") } }
  if (c=="[") { p++; ws(); if (substr(s,p,1)=="]") {p++; return}
    for(i=0;;i++){ val(path "." i); ws(); c=substr(s,p,1); p++; if(c=="]") return; if(c!=",") die("array") } }
  if (c=="\"") { print path "\t" str(); return }
  m=match(substr(s,p,40),/^(true|false|null|-?[0-9][0-9.eE+-]*)/); if(!m) die("value")
  print path "\t" substr(s,p,RLENGTH); p+=RLENGTH
}
{ s = s $0 "\n" }
END { if (bad) exit 3; n=length(s); p=1; val(""); ws(); if (p<=n) exit 3 }
