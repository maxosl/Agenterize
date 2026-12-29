#!/bin/sh
# Step 9: the rules, the role files, the root files and the README fit together.
. "$(dirname "$0")/lib.sh"
cd "$SOURCE" || exit 1

section "Rules"
rules=.agentize/rules
for file in "$rules"/*.md; do
  name=$(basename "$file")
  [ "$name" != INDEX.md ] || continue
  description=$(sed -n '2s/^description: //p' "$file")
  has "$name is in the index with its description" "$(tr -s ' ' <"$rules/INDEX.md")" "$name $description"
  numbers=$(sed -n 's/^\([0-9][0-9]*\)\. .*/\1/p' "$file" | paste -sd ' ' -)
  same "$name: the rules are numbered" "$(i=1; for _ in $numbers; do echo $i; i=$((i + 1)); done | paste -sd ' ' -)" "$numbers"
  same "$name: each has a reason" "$(echo "$numbers" | wc -w)" "$(grep -c '^ *Why: ' "$file")"
  same "$name: the reason follows its rule" "" "$(awk '/^[0-9]+\. / { if (open) print; open = 1 } /^ *Why: / { if (!open) print; open = 0 }' "$file")"
  # The plan has the same rules, each with a hint for the reason in brackets.
  same "$name: the plan's rules" \
    "$(awk -v start="**\`${name%.md}\`**" 'index($0, start) == 1 { on = 1; next } on && /^[0-9]+\. / { sub(/ \([^()]*\)\.?$/, ""); sub(/\.$/, ""); print; next } on { exit }' Plan/implementation.md)" \
    "$(awk '/^[0-9]+\. / { rule = $0; on = 1; next } /^ *Why: / { if (on) { sub(/\.$/, "", rule); print rule } on = 0; next } on { sub(/^ +/, " "); rule = rule $0 }' "$file")"
  planned=$(awk -v start="**\`${name%.md}\`**" 'index($0, start) == 1 { on = 1; next } on && /^[0-9]+\. / { n++; next } on { exit } END { print n + 0 }' Plan/implementation.md)
  same "$name: as many as in the plan" "$planned" "$(echo "$numbers" | wc -w | tr -d ' ')"
done
same "ten files" 10 "$(grep -c '\.md  ' "$rules/INDEX.md")"

section "Role files"
planned() { awk -v start="**\`$1\`" 'index($0, start) == 1 { on = 1 } on && /^```$/ { if (text) exit; text = 1; next } text { print }' Plan/implementation.md; }
for file in reviewing.md onboarding.md; do same "$file is the plan's text" "$(planned $file)" "$(cat .agentize/$file)"; done
same "coding.md opens with what finished means" "Work is finished only when \`.agentize/bin/verify\` says \"done\"." "$(head -n 1 .agentize/coding.md)"
same "and has three sections" "## Starting ## Building ## Finishing" "$(grep '^## ' .agentize/coding.md | paste -sd ' ' -)"

same "every step is there" "6 6 7" "$(awk '/^## / { if (NR > 3) printf "%s ", n; n = 0 } /^[0-9]+\. / { n++ } END { print n }' .agentize/coding.md | sed 's/^0 //')"

section "The README"
lacks "nothing is left open" "$(cat README.md)" "@@"
for part in platform.develop tests/ Spec/ Plan/ subagent "$(printf '.%s' platform)/"; do lacks "nothing for developers: $part" "$(cat README.md)" "$part"; done
(cd .agentize/adapters && find . -type f | sed 's|^\./||') | while IFS= read -r file; do
  sed -n '/^## Remove/,/^## Changing/p' README.md | grep -qF "\`$file\`" || echo "$file"
done >"$WORK/unnamed"
same "Remove names every root file" "" "$(cat "$WORK/unnamed")"
same "the table of agents is the plan's, but for its headings and \"adapter\"" \
  "$(sed -n '/^### 13\.3/,/^\*\*Cline/p' Plan/implementation.md | grep '^|' | tail -n +2 | sed 's/| Guard adapter/| Guard/')" "$(sed -n '/^## Agents/,/^"Guard"/p' README.md | grep '^|' | tail -n +2)"

section "Every path that is mentioned exists"
for file in .agentize/*.md "$rules"/*.md AGENTS.md README.md .agentize/project/settings .agentize/project/commands/* .agentize/templates/*.md; do
  grep -oE '\.agentize/[A-Za-z0-9_./-]*[A-Za-z0-9_/-]' "$file" | sort -u | while IFS= read -r path; do
    case $path in .agentize/project/commands/*.md | .agentize/project/reviews* | .agentize/project/specs/ | */.git/agentize*) continue ;; esac
    [ -e "$path" ] || echo "$file: $path"
  done
done >"$WORK/missing"
same "all of them" "" "$(cat "$WORK/missing")"

section "The root files are the platform's entries"
(cd .agentize/adapters && find . -type f) | while IFS= read -r file; do
  case $file in ./AGENTS.md) continue ;; esac
  cmp -s ".agentize/adapters/$file" "$file" || echo "$file"
done >"$WORK/differ"
same "all of them" "" "$(cat "$WORK/differ")"
same "AGENTS.md isn't onboarded" "$(cat .agentize/adapters/AGENTS.md; printf '\nOnboarded: no')" "$(cat AGENTS.md)"
same ".agentize/project/ is the template" "" "$(diff -r project .agentize/templates/project)"
exits "the indexes are up to date" 0 .agentize/bin/index --check
for file in $(git ls-files -s | awk '$1 == "100755" { print $4 }'); do
  [ "$(head -c 2 "$file")" = "#!" ] || fail "$file is executable but has no #! line"
done
for file in install .agentize/guard .agentize/bin/* .agentize/git-hooks/* .agentize/project/commands/*; do
  [ -x "$file" ] && pass "$file is executable" || fail "$file is executable"
done
done_testing
