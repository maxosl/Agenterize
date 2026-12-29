# Applies guard's rules to the output of split.awk, and to edits ("E" lines).
#
# It prints, separated by tabs:
#   BLOCK <reason> <instead>   the action is blocked
#   WRITE <path>               the action writes this path in the repo, or everything below it
#                              if it ends with a slash. guard then checks whether that is a
#                              migration that exists on the main branch
#   NAMED </folder> <name> <1> `find` changes the files with this name below the folder. guard
#                              then looks for such migrations, and with 1 also in .agentize/
#   INSTALL <folder>           a program named `install` in this folder would run
#   ROOT <path>                the edit is to one of the root files the platform shares
#
# Facts come from the environment: G_ROOT, G_ALIAS (another path of the root), G_CWD, G_HOME,
# G_TMPDIR, G_TREES (worktree<tab>branch lines), G_GITDIR, G_HOOKS (folders, one per line),
# G_MAINS (names), G_COMMIT, G_REMOTE_MAIN, G_PUSH (where a plain push goes), G_BRANCHES
# (names), G_REFS (tags, and branches with their remote), G_RULE1, G_DEVELOP, ROOT_FILES.

function block(reason, instead) { print "BLOCK\t" reason "\t" instead }

# ---------------------------------------------------------------- paths

function under(p, dir) { return p == dir || index(p, dir == "/" ? "/" : dir "/") == 1 }
function parent(p) { sub(/\/[^\/]*$/, "", p); return p == "" ? "/" : p }

# Makes a path absolute, without looking at the disk.
function normal(p,  n, i, part, out, depth) {
  n = split(p, part, "/"); depth = 0
  for (i = 1; i <= n; i++) {
    if (part[i] == "" || part[i] == ".") continue
    if (part[i] == "..") { if (depth) depth--; continue }
    out_[++depth] = part[i]
  }
  out = ""
  for (i = 1; i <= depth; i++) out = out "/" out_[i]
  if (out == "") out = "/"
  if (alias != "" && under(out, alias)) out = root substr(out, length(alias) + 1)
  return out
}

# Replaces a variable or known output at the start of a word.
function start_with(word, name, value,  l) {
  l = length(name) + 2
  if (substr(word, 1, l + 1) == "${" name "}") return value substr(word, l + 2)
  if (substr(word, 1, l + 1) == "$(" name ")") return value substr(word, l + 2)
  if (substr(word, 1, l - 1) == "$" name && substr(word, l, 1) !~ /[A-Za-z0-9_]/) return value substr(word, l)
  return word
}

# Resolves a word to an absolute path. Returns "" if it can't be known. `partial` is set if
# only the folder is known, because an unknown variable follows.
function resolve(word, dir,  at) {
  partial = 0
  if (word == "~" || word ~ /^~\//) word = home substr(word, 2)
  else if (word ~ /^~/) return "/" word
  if (word ~ /^\$/) {
    word = start_with(word, "HOME", home)
    word = start_with(word, "TMPDIR", tmpdir == "" ? "/tmp" : tmpdir)
    if (match(word, /^\$[{]TMPDIR:?-[^}]*[}]/)) word = (tmpdir == "" ? "/tmp" : tmpdir) substr(word, RLENGTH + 1)
    if (dir != "") { word = start_with(word, "PWD", dir); word = start_with(word, "TOP", tree_of(dir) == "" ? root : tree_of(dir)) }
    word = start_with(word, "GIT", gitdir); word = start_with(word, "HOOKS", hook_dir[1])
  }
  at = index(word, "$")
  if (at) {
    word = substr(word, 1, at - 1)
    if (word !~ /\//) return ""
    sub(/[^\/]*$/, "", word); partial = 1
  }
  if (word == "") return ""
  if (word !~ /^\//) { if (dir == "") return ""; word = dir "/" word }
  return normal(word)
}

function tree_of(p,  t, best) { best = ""; for (t in branch_of) if (under(p, t) && length(t) > length(best)) best = t; return best }
function in_repo(p) { return tree_of(p) != "" || under(p, gitdir) }

function glob_hits(glob, name,  re, i, c) {
  if (glob !~ /[*?\[]/) return glob == name
  re = ""
  for (i = 1; i <= length(glob); i++) { c = substr(glob, i, 1)
    if (c == "*") re = re ".*"; else if (c == "?") re = re "."; else if (c ~ /[A-Za-z0-9_\/-]/) re = re c
    else if (c == "[" || c == "]") re = re "."; else re = re "[" c "]" }
  # A leading * doesn't match a name that starts with a dot.
  if (glob ~ /^[*?\[]/ && name ~ /^\./) return 0
  return name ~ ("^" re "$")
}

function is_temp(p,  i) {
  if (under(root, p)) return 0
  for (i = 1; i <= temps; i++) if (under(p, temp[i])) return 1
  return 0
}

# ---------------------------------------------------------------- writes and deletes

# Rules 1, 3 and 4 for a path that is written, moved, deleted or edited. `how` says what is
# known: "file" for this path only, "tree" for everything below it too, and "folder" if
# something unknown in it changes. Then rule 3 doesn't apply.
function writes(p, how,  t, rel, first, i) {
  if (p == "") return
  for (i = 1; i <= hook_dirs; i++) if (under(p, hook_dir[i])) {
    block("this changes the git hooks folder", "Leave the hooks as they are, and ask a person if they need a change"); return }
  t = tree_of(p); if (t == "") return
  rel = p == t ? "" : substr(p, length(t) + 2)
  first = rel; sub(/\/.*/, "", first)
  if (rule1 && first != "" && glob_hits(first, ".agentize") && !own_notes(rel)) {
    block("this changes the platform in .agentize/", "Change only .agentize/project/ there. If the platform itself needs a change, explain it and ask a person"); return }
  if (how != "folder") print "WRITE\t" rel (how == "tree" ? "/" : "")
}
# This repo's own part of .agentize/.
function own_notes(rel) { return under(rel, ".agentize/project") }
function writes_word(word, dir, how,  p) { p = resolve(word, dir); writes(p, partial ? "folder" : how) }

# Something that overwrites or changes a whole folder can include the platform.
function covers_platform(p) {
  if (!rule1 || p == "" || partial || tree_of(p) == "" || p != tree_of(p)) return 0
  block("this changes the platform in .agentize/ too", "Name the files or folders that you need")
  return 1
}

# into(<destination>, <folder>, <how>): pos[1..npos] are copied or moved to the destination,
# which can be a file, or a folder that they end up in.
function into(dest, dir, how,  p, i, name, known) {
  p = resolve(dest, dir); known = !partial
  if (p == "") return
  writes(p, known ? "file" : "folder")
  for (i = 1; i <= npos; i++) { name = pos[i]
    sub(/\/+$/, "", name); name = base(name)
    if (name == "" || name == "." || name == ".." || index(name, "$")) continue
    writes(normal(p "/" name), known && name !~ /[*?\[]/ ? how : "folder") }
}

# Rule 6, and then the rules for any write.
function deletes(word, dir, how,  p, q, part) {
  p = resolve(word, dir); part = partial; if (p == "") return
  # Emptying a folder counts as deleting it here.
  q = p; sub(/\/[.]?[*]$/, "", q); if (q == "") q = "/"
  if (tree_of(p) == "" && !under(p, root) && !is_temp(p)) block("this deletes files outside the repo (" word ")", "Delete only files in the repo, or ask a person")
  else if ((p == tree_of(p) && !part) || under(root, q) && q != root || q == root "/.git" || q == gitdir)
    block("this deletes the repo itself or its history (" word ")", "Name the files in it that should go, or ask a person")
  else writes(p, part ? "folder" : how)
}

# ---------------------------------------------------------------- words of the current command: a[from..n]

# Collects the words that aren't options in pos[1..npos]. Words after -- always count.
# A word such as a.{js,css} becomes several.
function add_words(word,  inner, before, after, m, i, part) {
  if (match(word, /[{][^{}]*,[^{}]*[}]/) && substr(word, RSTART - 1, 1) != "$") {
    before = substr(word, 1, RSTART - 1); inner = substr(word, RSTART + 1, RLENGTH - 2); after = substr(word, RSTART + RLENGTH)
    m = split(inner, part, ",")
    for (i = 1; i <= m && npos < 1000; i++) add_words(before part[i] after)
    return }
  pos[++npos] = word }
function positionals(from,  i, plain) { npos = 0; plain = 0
  for (i = from; i <= n; i++) {
    if (!plain && a[i] == "--") { plain = 1; continue }
    if (!plain && a[i] ~ /^-./) continue
    add_words(a[i]) } }
function has(from, word,  i) { for (i = from; i <= n && a[i] != "--"; i++) if (a[i] == word) return 1; return 0 }
# Git accepts a long option cut short, as long as it is clear which one is meant.
function long(word, full, least) { sub(/=.*/, "", word); return length(word) >= least && index(full, word) == 1 }

# The value of -t. If it is a word of its own, it is no longer one of the sources.
function target_folder(from,  i, w) { for (i = from; i <= n; i++) {
    if (a[i] == "-t" || a[i] == "--target-directory") { w = a[i + 1]; a[i + 1] = "-t"; return w }
    if (a[i] ~ /^--target-directory=/) return substr(a[i], 20)
    if (a[i] == "--") break }
  return "" }

# ---------------------------------------------------------------- git

function is_main(name) { return name != "" && (name in mains) }
function current(dir,  t) { t = dir == "" ? root : tree_of(dir); if (t == "") t = root; return (t in switched) ? switched[t] : branch_of[t] }

function main_blocked(what) { block("this " what " the main branch", "Open a branch, and commit and push there") }

function config_key(key) { key = tolower(key); sub(/=.*/, "", key); return key == "core.hookspath" || key ~ /^hook\./ || key == "hook" }
function hooks_redirected() { block("this removes or redirects the git hooks", "Leave the hooks as they are, and ask a person if they need a change") }
function hooks_skipped(how) { block("this skips the git hooks (" how ")", "Run it without that, and fix what the hooks report") }

function git_config(from,  i, w, write, unset, key, count, first) {
  write = 0; unset = 0; count = 0; first = ""
  for (i = from; i <= n; i++) { w = a[i]
    if (w ~ /^-/) {
      if (w ~ /^--(add|replace-all|rename-section)$/) write = 1
      if (w ~ /^--(unset|unset-all|remove-section)$/) { write = 1; unset = 1 }
      if (w ~ /^--get/ || w == "--list" || w == "-l") return
      if (w ~ /^(-f|--file|--blob|--type|--default|--comment|--value)$/) i++
      continue }
    if (!count && first == "" && w ~ /^(set|unset|get|list|edit|rename-section|remove-section)$/) { first = w; continue }
    word_[++count] = w }
  if (first ~ /^(get|list|edit)$/) return
  if (first ~ /^(set|rename-section)$/) write = 1
  if (first ~ /^(unset|remove-section)$/) { write = 1; unset = 1 }
  if (count >= 2) write = 1
  if (!write) return
  key = word_[1]
  if (config_key(key) || ((first == "rename-section" || has(from, "--rename-section")) && config_key(word_[2])) || (tolower(key) == "core" && unset)) hooks_redirected()
  if (tolower(key) == "platform.develop" && !unset) block("this turns on development of the platform, which turns off its protection", "Ask a person")
}

function git_push(from, dir,  i, w, here, dst, src, at, tags, all, repo) {
  if (dry_run(from)) return
  npos = 0; tags = 0; all = 0; repo = 0; here = current(dir)
  for (i = from; i <= n; i++) { w = a[i]
    if (w == "--") { for (i++; i <= n; i++) pos[++npos] = a[i]; break }
    if (w ~ /^--/) {
      if (long(w, "--no-verify", 9)) hooks_skipped("--no-verify")
      if (w == "--force" || long(w, "--force-with-lease", 9) || long(w, "--force-if-includes", 9) || long(w, "--mirror", 4) || long(w, "--prune", 4) || long(w, "--delete", 4)) rewrites(w)
      if (w == "--tags") tags = 1
      if (w == "--all" || w == "--branches") all = 1
      if (w ~ /^--repo/) repo = 1
      if (w ~ /^--(repo|push-option|receive-pack|exec)$/) i++
      continue }
    if (w ~ /^-./) {
      for (at = 2; at <= length(w); at++) { src = substr(w, at, 1)
        if (src == "f" || src == "d") rewrites("-" src)
        if (src == "o") { if (at == length(w)) i++; break } }
      continue }
    pos[++npos] = w }
  for (i = repo ? 1 : 2; i <= npos; i++) { w = pos[i]
    if (w ~ /^[+:]/) { rewrites(w); continue }
    at = index(w, ":"); src = at ? substr(w, 1, at - 1) : w; dst = at ? substr(w, at + 1) : w
    if (dst == "HEAD" || dst == "@" || dst == "$()") dst = here
    sub(/^(refs\/)?heads\//, "", dst)
    if (is_main(dst)) push_main() }
  if (all) push_main()
  else if (npos < (repo ? 1 : 2) && !tags) {
    dst = (here == start_branch && push_to != "") ? push_to : here
    if (is_main(dst)) push_main() }
}
# A dry run changes nothing.
function dry_run(from,  i, yes) { yes = 0
  for (i = from; i <= n && a[i] != "--"; i++) {
    if (long(a[i], "--dry-run", 4) || a[i] ~ /^-[a-zA-Z46]*n/ && a[i] !~ /^-[^n]*o/) yes = 1
    if (a[i] == "--no-dry-run") return 0
    if (a[i] ~ /^(-[a-zA-Z46]*o|--repo|--push-option|--receive-pack|--exec)$/) i++ }
  return yes }
function push_main() { if (remote_main && !develop) main_blocked("pushes to") }
function rewrites(w) { block("this rewrites or deletes shared history (git push " w ")", "Add a new commit, or merge instead of rebasing, and push without it") }

# Some calls of the commands that commit don't: giving up, asking for help, trying it out.
function no_commit(s, from) {
  return has(from, "--abort") || has(from, "--quit") || has(from, "--skip") || has(from, "--help") || has(from, "-h") ||
    s == "commit" && has(from, "--dry-run") || s ~ /^(merge|cherry-pick|revert)$/ && has(from, "--no-commit") ||
    s ~ /^(cherry-pick|revert)$/ && has(from, "-n") }

function git_commit(from,  i, w, at, c) {
  for (i = from; i <= n && a[i] != "--"; i++) { w = a[i]
    if (w ~ /^--/) {
      if (long(w, "--no-verify", 9)) hooks_skipped("--no-verify")
      if (w ~ /^--(message|file|author|date|template|reuse-message|reedit-message|fixup|squash|trailer|cleanup|pathspec-from-file)$/) i++
      continue }
    if (w ~ /^-./) for (at = 2; at <= length(w); at++) { c = substr(w, at, 1)
        if (c == "n") hooks_skipped("-n")
        if (index("mFCctSu", c)) { if (at == length(w) && index("mFCct", c)) i++; break } } }
}

function git_checkout(sub_, from, dir,  i, w, name, dashes, before, t, source, first) {
  name = ""; dashes = 0; before = 0; npos = 0; source = 0; t = dir == "" ? root : tree_of(dir); if (t == "") t = root
  for (i = from; i <= n; i++) { w = a[i]
    if (!dashes && w == "--") { dashes = 1; before = npos; continue }
    if (!dashes && w ~ /^-./) {
      if (w ~ /^(-b|-B|-c|-C|--orphan|--create|--force-create)$/) { name = a[++i]; if (name != "") switched[t] = name }
      else if (w == "--detach" || w == "-d") switched[t] = ""
      continue }
    pos[++npos] = w }
  if (name != "") return
  if (npos == 1 && (has(from, "-t") || has(from, "--track"))) { sub(/^[^\/]*\//, "", pos[1]); switched[t] = pos[1]; return }
  if (sub_ == "switch") { if (npos) switched[t] = pos[1] == "-" ? "" : pos[1]; return }
  if (!dashes && npos == 1) {
    if (pos[1] == "-") switched[t] = ""
    else if (pos[1] in branches) switched[t] = pos[1]
    else if (pos[1] in refs || pos[1] ~ /^[0-9a-f]+$/ && length(pos[1]) >= 7 || pos[1] ~ /^(HEAD|@).*[~^@]/) switched[t] = ""
    return }
  if (dashes) { if (before) from_source(pos[1], before + 1, dir); return }
  # Without --, the first of several words is a source, unless it is a path in .agentize.
  first = resolve(pos[1], dir)
  if (npos > 1 && !(rule1 && first != "" && under(first, root "/.agentize")))
    from_source(pos[1], 2, dir)
}
# Git's own marks in front of a path: :/x and :(top)x start at the root of the repo.
function pathspec(word) {
  if (word ~ /^:\([^)]*top[^)]*\)/) { sub(/^:\([^)]*\)\/?/, "", word); return "$(TOP)/" word }
  if (word ~ /^:\([^)]*exclude/ || word ~ /^:[!^]/) return ""
  if (sub(/^:\([^)]*\)/, "", word)) return word
  if (sub(/^:\//, "", word)) return "$(TOP)/" word
  return word }
# pos[first..npos] get the content they have in another commit.
function from_source(source, first, dir,  i, p, how) {
  if (source == "HEAD" || source == "@") return
  # An old migration may get back the content it has on the main branch.
  sub(/^refs\//, "", source); sub(/^heads\//, "", source); sub(/^remotes\//, "", source)
  how = "tree"; if (is_main(source)) how = "folder"
  sub(/^[^\/]*\//, "", source); if (is_main(source)) how = "folder"
  for (i = first; i <= npos; i++) { p = resolve(pathspec(pos[i]), dir); if (!covers_platform(p)) writes(p, partial ? "folder" : how) }
}
# git branch: remembers new names, because a later command can switch to them.
function git_branch(from, dir,  i, t) {
  for (i = from; i <= n; i++) if (a[i] ~ /^(-d|-D|--delete|-l|--list|-r|-a|--contains|--merged|--no-merged|--points-at|-u|--set-upstream-to.*|--unset-upstream|--edit-description)$/) return
  positionals(from); if (!npos) return
  t = dir == "" ? root : tree_of(dir); if (t == "") t = root
  if (has(from, "-m") || has(from, "-M") || has(from, "--move")) { branches[pos[npos]] = 1; if (npos == 1) switched[t] = pos[1] }
  else if (has(from, "-c") || has(from, "-C") || has(from, "--copy")) branches[pos[npos]] = 1
  else branches[pos[1]] = 1
}

function git(from, dir,  i, w, s, foreign, cfg, t) {
  cfg = 0
  for (i = from; i <= n; i++) { w = a[i]
    if (w == "-C") { dir = resolve(a[++i], dir); continue }
    if (w == "-c") { if (config_key(a[++i])) cfg = 1; if (tolower(a[i]) ~ /^platform\.develop=/) cfg = 1; continue }
    if (w ~ /^--config-env/) { if (w == "--config-env") w = "=" a[++i]; sub(/^[^=]*=/, "", w); if (config_key(w)) cfg = 1; continue }
    if (w ~ /^--(git-dir|work-tree|namespace|exec-path|super-prefix|attr-source)$/) { if (w != "--exec-path") i++; continue }
    if (w ~ /^-/) continue
    break }
  if (i > n) return
  s = a[i]; i++
  if (s == "init" && dir == "") lost_repo = 1
  # An unrelated repo isn't judged here.
  foreign = dir == "" ? lost_repo : !in_repo(dir)
  if (foreign) return
  if (cfg) hooks_redirected()
  if (skips != "") hooks_skipped(skips)
  if (s == "config") { git_config(i); return }
  if (s == "push") { git_push(i, dir); return }
  if (s == "checkout" || s == "switch") { git_checkout(s, i, dir); return }
  if (s == "branch") { git_branch(i, dir); return }
  if (s == "commit") git_commit(i)
  else if (s ~ /^(merge|am|rebase|cherry-pick|revert|pull)$/) for (t = i; t <= n && a[t] != "--"; t++) {
    if (a[t] == "-m") { t++; continue }
    if (s == "am" && a[t] ~ /^-[smkcqui3b]*n/) hooks_skipped("-n")
    if (long(a[t], "--no-verify", 9)) hooks_skipped("--no-verify") }
  if (s ~ /^(commit|cherry-pick|revert|am)$/ || (s == "merge" && !has(i, "--ff-only")))
    if (has_commit && !develop && is_main(current(dir)) && !no_commit(s, i)) main_blocked("commits to")
  if (s == "rm" || s == "mv") moves(i, dir, s == "mv")
  if (s == "restore") {
    cfg = 0
    for (t = i; t <= n && a[t] != "--"; t++) {
      if (a[t] == "-s" || a[t] == "--source") { cfg = 1; w = a[++t]; a[t] = "-s" }
      else if (a[t] ~ /^(-s.|--source=)/) { cfg = 1; w = a[t]; sub(/^(-s|--source=)/, "", w) } }
    if (cfg) { positionals(i); from_source(w, 1, dir) } }
}

# ---------------------------------------------------------------- docker and data

function data_deleted(what) { block("this deletes stored data (" what ")", "Use `.agentize/project/commands/run stop`, which keeps the data, or ask a person") }
function short_v(from,  i) { for (i = from; i <= n; i++) if (a[i] == "--volumes" || a[i] == "--volumes=true" || a[i] ~ /^-[a-zA-Z]*v/) return 1; return 0 }
function docker(from, compose,  i, s) {
  for (i = from; i <= n; i++) {
    if (!compose && a[i] ~ /^(-c|--context|-H|--host|-l|--log-level|--config|--tlscacert|--tlscert|--tlskey)$/) { i++; continue }
    if (compose && a[i] ~ /^(-f|--file|-p|--project-name|--profile|--project-directory|--env-file|--parallel|--progress|--ansi)$/) { i++; continue }
    if (a[i] !~ /^-/) break }
  s = a[i]
  if (compose) { if ((s == "down" || s == "rm") && short_v(i + 1)) data_deleted("docker compose " s " with volumes"); return }
  if (s == "compose") { docker(i + 1, 1); return }
  if (s == "container") s = a[++i]
  if (s == "volume" && a[i + 1] ~ /^(rm|remove|prune)$/) data_deleted("docker volume " a[i + 1])
  if (s == "rm" && short_v(i + 1)) data_deleted("docker rm with volumes")
  if (s == "system" && a[i + 1] == "prune" && short_volumes(i + 2)) data_deleted("docker system prune with volumes")
}
function short_volumes(from,  i) { for (i = from; i <= n; i++) if (a[i] ~ /^--volumes(=true)?$/) return 1; return 0 }

function data_text(text) {
  text = " " tolower(text) " "; gsub(/[ \t]+/, " ", text)
  if (match(text, /[^a-z0-9_.\/-](drop (database|schema|table)|truncate table|dropdb|flushall|flushdb)[^a-z0-9_.\/-]/)) data_deleted(substr(text, RSTART + 1, RLENGTH - 2))
  else if (index(text, "dropdatabase(")) data_deleted("dropDatabase()")
}
# The words of the command, without a commit message or the like.
function said(from,  i, text) { text = ""
  for (i = from; i <= n; i++) if (a[i] == "-m" || a[i] == "--message") i++; else text = text " " a[i]
  return text }
function client(from,  i) { for (i = from; i <= n; i++)
    if (base(a[i]) ~ /^(psql|pgcli|mysql|mariadb|mycli|sqlite3|sqlcmd|mongosh|mongo|redis-cli|valkey-cli|cqlsh|clickhouse-client|usql)$/) return 1
  return 0 }

# ---------------------------------------------------------------- one simple command

function find(from, dir,  i, k, w, deleting, changing, filtered, names, starts, name_, start_, no, own, p, how) {
  deleting = 0; changing = 0; filtered = 0; names = 0; starts = 0; no = 0; own = rule1
  for (i = from; i <= n && a[i] ~ /^-[HLPO]/; i++) ;
  for (; i <= n && a[i] !~ /^(-|\(|!)/; i++) start_[++starts] = a[i]
  for (; i <= n; i++) { w = a[i]
    if (w == "!" || w == "-not") { no = 1; continue }
    if (w == "-delete") deleting = 1
    if (w ~ /^-(exec|execdir|ok|okdir)$/) { w = base(a[i + 1])
      if (w ~ /^(rm|rmdir|unlink|shred)$/) deleting = 1
      if (w ~ /^(mv|tee|truncate|touch|chmod)$/) changing = 1
      if (w ~ /^(ba|da|z|k)?sh$/) for (k = i + 2; k <= n; k++) {
        if (a[k] ~ /(^|[^A-Za-z0-9_.-])(rm|rmdir|unlink|shred)[ \t]/) deleting = 1
        if (a[k] ~ /(^|[^A-Za-z0-9_.-])(mv|tee|truncate|sed[ \t]+-[a-zA-Z]*i|perl[ \t]+-[a-zA-Z]*i)[ \t]/) changing = 1 }
      if (w == "sed" || w == "perl") for (k = i + 2; k <= n; k++) if (a[k] ~ /^(-[a-zA-Z0-9]*i|--in-place)/) changing = 1 }
    if (w ~ /^-(name|iname)$/) { filtered = 1; i++; if (!no && a[i + 1] != "-prune") name_[++names] = a[i] }
    else if (w ~ /^-(path|ipath|wholename|iwholename)$/) { filtered = 1; i++; if (a[i] ~ /\.agentize\/?\**$/ && (no || a[i + 1] == "-prune")) own = 0 }
    else if (w ~ /^-(regex|iregex|empty|size|newer.*|[acm]time|[acm]min)$/) filtered = 1
    no = 0 }
  if (!deleting && !changing) return
  if (!starts) start_[++starts] = "."
  how = filtered ? "folder" : "tree"
  for (i = 1; i <= starts; i++) {
    p = resolve(start_[i], dir)
    # Deleting only some files below the root, such as *.pyc, isn't deleting the repo.
    if (deleting && !(filtered && p == root)) deletes(start_[i], dir, how)
    else if (filtered || !covers_platform(p)) writes(p, partial ? "folder" : how)
    if (p != "" && !partial && (w = tree_of(p)) != "") for (k = 1; k <= names; k++)
      print "NAMED\t" (p == w ? "/" : substr(p, length(w) + 1)) "\t" name_[k] "\t" own }
}

# rm and mv, also of git: everything below the sources goes.
function moves(from, dir, move,  dest, i) {
  dest = move ? target_folder(from) : ""
  positionals(from)
  if (move && dest == "" && npos > 1) dest = pos[npos--]
  for (i = 1; i <= npos; i++) writes_word(pathspec(pos[i]), dir, move || recursive(from) ? "tree" : "file")
  if (dest != "") into(dest, dir, "file")
}

function recursive(from,  i) { for (i = from; i <= n && a[i] != "--"; i++) if (a[i] ~ /^(-[a-zA-Z]*[rRa]|--recursive|--archive)/) return 1; return 0 }

# cp, ln, rsync and install only read their sources.
function copies(name, from, dir,  dest, i, how) {
  dest = target_folder(from); how = recursive(from) ? "tree" : "file"
  positionals(from)
  if (dest == "" && name == "ln" && npos == 1) dest = "."
  else if (dest == "") { if (npos < 2) return; dest = pos[npos--] }
  # rsync copies what is in a folder whose name ends with a slash.
  if (name == "rsync") { if (dest ~ /^[^\/]*:/) return; for (i = 1; i <= npos; i++) if (pos[i] ~ /\/$/) pos[i] = "" }
  into(dest, dir, how)
}

function base(x) { sub(/.*\//, "", x); return x }

function command(  i, p, name, t, own) {
  skips = exported
  for (i = 2; i <= n && a[i] ~ /^[A-Za-z_][A-Za-z0-9_]*\+?=/; i++) variable(a[i])
  if (i > n) return
  p = a[i]; name = base(p); i++
  if (name == "export") { for (; i <= n; i++) { skips = ""; variable(a[i]); if (skips != "") exported = skips } return }
  if (name == "popd") { cwd = pushed ? stack[pushed--] : ""; return }
  if (name == "cd" || name == "pushd") {
    positionals(i)
    if (name == "pushd") stack[++pushed] = cwd
    if (!npos) cwd = name == "cd" ? home : ""
    else if (pos[1] == "-") cwd = ""
    else { t = resolve(pos[1], cwd); cwd = partial ? "" : t }
    lost_repo = 0
    return }
  if (name == "git") { git(i, cwd); return }

  own = resolve(p, cwd); own = p ~ /\// && own != "" && under(own, root "/.agentize")
  # The text that a pipe brings to a database client.
  if (piped != "" && client(i - 1)) data_text(piped)
  passed = piped; piped = ""
  if (name == "echo" || name == "printf") { echoed = said(i); group = group " " echoed }
  # These pass on what they get.
  else if (passed != "" && name ~ /^(cat|tee|sed)$/) { echoed = passed; group = group " " echoed }
  if (name == "install" && p ~ /\// && resolve(p, cwd) != "") print "INSTALL\t" parent(resolve(p, cwd))
  if (name ~ /^(ba|da|z|k|a)?sh$/ || name == "." || name == "source") {
    for (t = i; t <= n && a[t] ~ /^-/; t++) if (a[t] ~ /^-[A-Za-z]*c$/) return
    if (t <= n && base(a[t]) == "install" && resolve(a[t], cwd) != "") print "INSTALL\t" parent(resolve(a[t], cwd)) }

  if (name == "docker") docker(i, 0)
  if (name == "docker-compose") docker(i, 1)
  if (!own && name !~ /^(grep|rg|echo|printf|cat|sed|awk|ls|head|tail|eval|gh|glab|command|which|type|whereis|man|find|fd|diff|cmp|for|case|test|\[|\[\[)$/) data_text(said(i - 1))

  if (name ~ /^(rm|rmdir|unlink|shred)$/) { positionals(i); for (t = 1; t <= npos; t++) deletes(pos[t], cwd, recursive(i) ? "tree" : "file") }
  else if (name == "find") find(i, cwd)
  else if (name ~ /^(tee|truncate|touch|chmod)$/) { positionals(i); for (t = 1; t <= npos; t++) writes_word(pos[t], cwd, "file") }
  else if (name == "mv") moves(i, cwd, 1)
  else if (name ~ /^(cp|ln|rsync)$/ || name == "install" && (p !~ /\// || p ~ /^(\/usr(\/local)?)?\/bin\//)) copies(name, i, cwd)
  else if (name == "dd") { for (t = i; t <= n; t++) if (a[t] ~ /^of=/) writes_word(substr(a[t], 4), cwd, "file") }
  else if (name == "sed" || name == "perl") in_place(name, i)
}

function in_place(name, from,  i, at, c, yes, script) {
  yes = 0; script = 0
  for (i = from; i <= n && a[i] != "--"; i++) {
    if (a[i] ~ /^--in-place/) yes = 1
    if (a[i] ~ /^--(expression|file)/) script = 1
    if (a[i] ~ /^-[^-]/) for (at = 2; at <= length(a[i]); at++) { c = substr(a[i], at, 1)
        if (c == "i") { yes = 1; break }
        if (index(name == "perl" ? "eE" : "ef", c)) { script = 1; if (at == length(a[i])) a[++i] = "-e"; break }
        if (index("mMIF", c)) break } }
  if (!yes) return
  positionals(from)
  for (i = script ? 1 : 2; i <= npos; i++) writes_word(pos[i], cwd, "file")
}

# Rule 4: variables that turn hooks off.
function variable(word) {
  if (word ~ /^PLATFORM_PROBE=/) hooks_skipped("PLATFORM_PROBE")
  if (word ~ /^(HUSKY|LEFTHOOK)=(0|false)$/ || word ~ /^SKIP=./ || word ~ /^GIT_CONFIG[A-Z_0-9]*=/) { sub(/=.*/, "", word); skips = word }
}

# ----------------------------------------------------------------

BEGIN {
  FS = "\037"
  root = ENVIRON["G_ROOT"]; alias = ENVIRON["G_ALIAS"]; home = ENVIRON["G_HOME"]; gitdir = ENVIRON["G_GITDIR"]
  tmpdir = ENVIRON["G_TMPDIR"]; has_commit = ENVIRON["G_COMMIT"] + 0; remote_main = ENVIRON["G_REMOTE_MAIN"] + 0
  push_to = ENVIRON["G_PUSH"]; rule1 = ENVIRON["G_RULE1"] + 0; develop = ENVIRON["G_DEVELOP"] + 0
  if (alias == root) alias = ""
  m_ = split(ENVIRON["G_TREES"], l_, "\n")
  for (i_ = 1; i_ <= m_; i_++) if (split(l_[i_], f_, "\t")) branch_of[f_[1]] = f_[2]
  if (!(root in branch_of)) branch_of[root] = ""
  start_branch = branch_of[root]
  m_ = split(ENVIRON["G_MAINS"], l_, " "); for (i_ = 1; i_ <= m_; i_++) mains[l_[i_]] = 1
  m_ = split(ENVIRON["G_BRANCHES"], l_, "\n"); for (i_ = 1; i_ <= m_; i_++) branches[l_[i_]] = 1
  m_ = split(ENVIRON["G_REFS"], l_, "\n"); for (i_ = 1; i_ <= m_; i_++) refs[l_[i_]] = 1
  m_ = split(ENVIRON["G_HOOKS"], l_, "\n"); for (i_ = 1; i_ <= m_; i_++) if (l_[i_] != "") hook_dir[++hook_dirs] = l_[i_]
  m_ = split(ENVIRON["ROOT_FILES"], l_, /[ \n]+/); for (i_ = 1; i_ <= m_; i_++) shared[l_[i_]] = 1
  temps = split("/tmp /var/tmp /private/tmp /private/var/folders /private/var/tmp /var/folders", temp, " ")
  if (tmpdir != "" && normal(tmpdir) != "/") temp[++temps] = normal(tmpdir)
  cwd = normal(ENVIRON["G_CWD"])
}
$1 == "{" || $1 == "(" { group = "" }
$1 == "}" || $1 == ")" { echoed = group }
$1 == "{" || $1 == "}" { next }
$1 == "(" { depth++; saved[depth] = cwd; saved_stack[depth] = pushed; next }
$1 == ")" { if (depth) { cwd = saved[depth]; pushed = saved_stack[depth--] } next }
$1 == "Q" { later[$2] = cwd; next }
$1 == "R" { cwd = later[$2]; depth = 0; next }
$1 == "W" { writes_word($2, cwd, "file"); next }
$1 == "P" { piped = echoed; echoed = ""; next }
$1 == "D" { data_text($2); next }
$1 == "E" { path_ = resolve_plain($2); writes(path_, "file")
  t_ = tree_of(path_); if (t_ != "" && substr(path_, length(t_) + 2) in shared) print "ROOT\t" substr(path_, length(t_) + 2); next }
$1 == "C" { echoed = ""; n = split($0, a, "\037"); command() }
# An edit's path is taken as it is: a $ or ~ in it is part of the name.
function resolve_plain(p) { return normal(p ~ /^\// ? p : cwd "/" p) }
