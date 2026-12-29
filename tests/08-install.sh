#!/bin/sh
# Step 8: install into new and existing repos.
. "$(dirname "$0")/lib.sh"
. "$SOURCE/tests/install.inc"

section "An empty repo"
R="$WORK/empty repo"; new_repo "$R"
exits "it works" 0 run_install "$R"
has "says what was added" "$OUT" "Added: .agentize/"
has "and that nothing was committed" "$OUT" "Nothing was committed."
same "the last line is the next step" "Next, start a new agent session and ask it to onboard this repo." "$(printf '%s\n' "$OUT" | tail -n 1)"
lacks "nothing to do by hand" "$OUT" "by hand"
same "all files of the platform" "" "$(diff -r "$CLONE/.agentize" "$R/.agentize")"
same ".agentize/project/ is the template" "" "$(diff -r "$CLONE/.agentize/templates/project" "$R/.agentize/project")"
same "AGENTS.md" "$(cat "$CLONE/.agentize/adapters/AGENTS.md"; printf '\nOnboarded: no')" "$(cat "$R/AGENTS.md")"
for file in .claude/settings.json .codex/hooks.json .cursor/hooks.json .gemini/settings.json .agents/hooks.json .github/hooks/platform.json opencode.json .aider.conf.yml; do
  same "$file" "" "$(diff "$CLONE/.agentize/adapters/$file" "$R/$file")"
done
exits "the repo is ready" 0 "$R/.agentize/bin/doctor"
before=$(everything "$R")
exits "a second run" 0 run_install "$R"
has "says so" "$OUT" "Nothing had to change."
same "changes nothing" "$before" "$(everything "$R")"
git -C "$R" add -A
exits "it can be committed with the hooks on" 0 git -C "$R" commit -qm platform
exits "a third run, after the commit" 0 run_install "$R"
same "leaves the repo clean" "" "$(git -C "$R" status --porcelain)"

section "A repo with files of its own"
R=$WORK/own; new_repo "$R"; cd "$R" || exit 1
printf '# Our rules\n\nUse tabs.\n' >AGENTS.md
printf 'See AGENTS.md. Be brief.' >CLAUDE.md
put .claude/settings.json <<'END'
{
    "model": "opus",
    "permissions": {"allow": ["Bash(ls:*)"], "deny": ["Read(.env)"]},
    "hooks": {
        "PreToolUse": [
            {"matcher": "Bash", "hooks": [{"type": "command", "command": "./ours.sh"}]}
        ]
    }
}
END
printf '{\n  // our settings\n  "theme": "dark"\n}\n' | put .gemini/settings.json
printf '{"$schema": "https://opencode.ai/config.json"}\n' >opencode.jsonc
printf 'model: x\n' >.aider.conf.yml
printf 'bin/\nlib/\n.cursor/\n' >.gitignore
echo x >app.js
git add -A; git commit -qm start
printf '#!/bin/sh\nexit 0\n' >.git/hooks/pre-commit; chmod +x .git/hooks/pre-commit
hook=$(cat .git/hooks/pre-commit)
exits "it works, with a relative path" 0 run_install own
exits "and from a folder in the repo" 0 sh -c 'cd "$1" && git reset -q --hard && git clean -qfdx && exec "$2/install" "$1"' sh "$R" "$CLONE"
same "the first line of AGENTS.md" "<!-- platform:begin -->" "$(head -n 1 AGENTS.md)"
has "our rules are below, after the Onboarded line" "$(cat AGENTS.md)" "<!-- platform:end -->

Onboarded: no

# Our rules

Use tabs."
has "CLAUDE.md keeps its text" "$(cat CLAUDE.md)" "See AGENTS.md. Be brief."
same "the model stays" opus "$(json .claude/settings.json 'd["model"]')"
same "so do the permissions" "['Read(.env)']" "$(json .claude/settings.json '[x for x in d["permissions"]["deny"] if x == "Read(.env)"]')"
same "and our hook, before the platform's" "./ours.sh True" "$(json .claude/settings.json 'd["hooks"]["PreToolUse"][0]["hooks"][0]["command"], any("guard" in str(x) for x in d["hooks"]["PreToolUse"][1:])' | tr -d "(',)")"
same "the indentation stays" '    "model": "opus",' "$(sed -n 2p .claude/settings.json)"
same "settings with comments aren't touched" "" "$(git diff -- .gemini opencode.jsonc)"
has "they are left to the person" "$OUT" ".gemini/settings.json: "
has "with the entries to add" "$OUT" "The entries for .gemini/settings.json:"
has "and their text" "$OUT" "guard hook gemini"
has "opencode.jsonc too" "$OUT" "this repo's OpenCode settings are in opencode.jsonc"
[ ! -e opencode.json ] && pass "no opencode.json" || fail "no opencode.json"
has "aider is extended" "$(cat .aider.conf.yml)" "model: x"
has "by the platform's block" "$(cat .aider.conf.yml)" "platform:begin"
has "ignored files are named, with the rule" "$OUT" ".cursor/hooks.json: git ignores it because of .gitignore:3: .cursor/"
lacks "the platform's own bin/ and lib/ aren't ignored" "$OUT" ".gitignore:1"
same "our hook isn't touched" "$hook" "$(cat .git/hooks/pre-commit)"
has "and it says who connects the hooks" "$OUT" "This repo has its own git hooks"
same "no tracked file lost a line" "" "$(git diff --numstat -- AGENTS.md CLAUDE.md .aider.conf.yml | awk '$2 > 0' | grep -v CLAUDE.md)"
before=$(everything "$R")
exits "a second run" 0 run_install "$R"
same "changes nothing" "$before" "$(everything "$R")"
has "but still lists what is left to do" "$OUT" "Do this by hand:"

section "Links"
R=$WORK/links; new_repo "$R"; cd "$R" || exit 1
echo ours >AGENTS.md; ln -s AGENTS.md CLAUDE.md; mkdir "$WORK/shared"; echo '{}' >"$WORK/shared/settings.json"; ln -s "$WORK/shared" .claude
exits "CLAUDE.md is a link" 0 run_install "$R"
same "it still is" AGENTS.md "$(readlink CLAUDE.md)"
same "with one block" 1 "$(grep -c platform:begin AGENTS.md)"
same "nothing outside the repo changes" "{}" "$(cat "$WORK/shared/settings.json")"
has "that is left to the person" "$OUT" ".claude/settings.json: .claude is a link to another folder"
R=$WORK/links2; new_repo "$R"; echo ours >"$R/CLAUDE.md"; ln -s CLAUDE.md "$R/AGENTS.md"
exits "or AGENTS.md is one" 0 run_install "$R"
same "with one block too" 1 "$(grep -c platform:begin "$R/CLAUDE.md")"
same "and the Onboarded line" 1 "$(grep -c '^Onboarded: no$' "$R/CLAUDE.md")"

R=$WORK/links3; new_repo "$R"; ln -s CLAUDE.md "$R/AGENTS.md"
exits "a link whose file isn't there yet" 0 run_install "$R"
same "it leads to the platform's text" "1 1" "$(grep -c platform:begin "$R/AGENTS.md") $(grep -c '^Onboarded: no$' "$R/CLAUDE.md")"
same "and stays a link" CLAUDE.md "$(readlink "$R/AGENTS.md")"
before=$(everything "$R"); run_install "$R" >/dev/null; same "a second run changes nothing" "$before" "$(everything "$R")"
R=$WORK/links4; new_repo "$R"; echo ours >"$R/AGENTS.md"; ln "$R/AGENTS.md" "$R/CLAUDE.md"
exits "two names for one file" 0 run_install "$R"
[ "$R/AGENTS.md" -ef "$R/CLAUDE.md" ] && pass "stay one" || fail "stay one"
same "with one block" 1 "$(grep -c platform:begin "$R/AGENTS.md")"
R=$WORK/links5; new_repo "$R"; echo theirs >"$WORK/A.md"; ln -s ../A.md "$R/AGENTS.md"; ln -s AGENTS.md "$R/CLAUDE.md"; echo '{}' >"$WORK/o.json"; ln -s ../o.json "$R/opencode.json"
exits "both lead out of the repo" 0 run_install "$R"
same "that file isn't touched" theirs "$(cat "$WORK/A.md")"
same "nor another one" "{}" "$(cat "$WORK/o.json")"
has "the person is told" "$OUT" "AGENTS.md: it is a link to another file"

section "Other kinds of files"
R=$WORK/kinds; new_repo "$R"; git -C "$R" config core.fileMode false
printf '\377\376#\0 \0O\0' >"$R/CLAUDE.md"; before=$(cksum <"$R/CLAUDE.md")
printf '#!/bin/sh\n' >"$R/AGENTS.md"; chmod 750 "$R/AGENTS.md"
exits "UTF-16, and a repo that ignores file modes" 0 run_install "$R"
same "the UTF-16 file isn't touched" "$before" "$(cksum <"$R/CLAUDE.md")"
has "but left to the person" "$OUT" "CLAUDE.md: it isn't UTF-8 text"
same "a file keeps its mode" "-rwxr-x---" "$(ls -l "$R/AGENTS.md" | cut -c 1-10)"
command=$(printf '%s\n' "$OUT" | sed -n 's/^.*run: \(git update-index .*\)$/\1/p')
has "how to store the modes" "$command" "--chmod=+x"
(cd "$R" && git add -A && eval "$command" && git commit -qm x --no-verify) && same "that works" 100755 "$(git -C "$R" ls-files -s .agentize/bin/setup | cut -c 1-6)"
run_install "$R" >"$WORK/again"; lacks "and isn't said again" "$(cat "$WORK/again")" "update-index"

section "A downloaded copy"
new_repo "$WORK/outer"; mkdir "$WORK/outer/copy"; cp -R "$CLONE/.agentize" "$CLONE/install" "$WORK/outer/copy/"; new_repo "$WORK/fromcopy"
exits "without .git, in some other repo" 0 "$WORK/outer/copy/install" "$WORK/fromcopy"
same "all files" "" "$(diff -r "$CLONE/.agentize" "$WORK/fromcopy/.agentize")"
exits "even into that repo" 0 "$WORK/outer/copy/install" "$WORK/outer"

section "Each shell"
each() { R=$WORK/shell; rm -rf "$R"; new_repo "$R"; exits "$SH" 0 run_install "$R"; }
for SH in ${TEST_SHELLS:-dash "bash --posix" "busybox sh"}; do command -v "${SH%% *}" >/dev/null && each; done
done_testing
