# Shared by the tests of install. Source it after lib.sh. CLONE is a clone of this repository.
CLONE="$WORK/the clone"
mkdir -p "$CLONE" && cp -R "$SOURCE/.platform" "$SOURCE/install" "$CLONE/" && git -C "$CLONE" init -q && git -C "$CLONE" add -A && git -C "$CLONE" commit -qm platform
run_install() { (cd "$WORK" && $SH "$CLONE/install" "$@" 2>&1); }
# everything <repo>: every file with its content and mode, apart from what git and the tools keep.
everything() { (cd "$1" && find . -path ./.git -prune -o \( -type f -o -type l \) -print | LC_ALL=C sort | while IFS= read -r f; do printf '%s ' "$(ls -ld "$f" | cut -c 1-10)"; cksum "$f"; done; cksum .git/hooks/* .git/config 2>/dev/null); }
# json <file> <expression with d>
json() { python3 -c 'import json, sys; d = json.load(open(sys.argv[1])); print('"$2"')' "$1"; }
