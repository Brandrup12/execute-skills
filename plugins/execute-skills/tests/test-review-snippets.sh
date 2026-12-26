#!/usr/bin/env bash
# Runs the bash blocks printed in the shared review docs against a scratch repo.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
fail=0
ok() { if [ "$1" = 0 ]; then echo "ok   $2"; else echo "FAIL $2"; fail=1; fi; }
# block <doc> <text in the block> <k>: print that block with the placeholders filled in.
block() { python3 -I - "$ROOT/shared/$1" "$2" "$3" "$T" <<'PY'
import re, sys
doc, needle, k, t = sys.argv[1:]
found = [b for b in re.findall(r"```bash\n(.*?)```", open(doc).read(), re.S) if needle in b]
if len(found) != 1: sys.exit(f"{len(found)} blocks contain {needle!r}")
for old, new in (("<WORKTREE>", f"{t}/w"), ("<RUN>", f"{t}/run"), ("<N>", "1"), ("<name>", "final"), ("=<k>", f"={k}"), ("<k>", k),
                 ("<Files>", "keep.txt gone.txt new.txt never.txt"), ("<REVIEW_BASE>", "HEAD~1"), ("<base>", "main")):
    found[0] = found[0].replace(old, new)
print(found[0])
PY
}
W="$T/w"; D="$T/run/task-1"; mkdir -p "$D" "$T/run/final"
g() { git -C "$W" -c user.name=t -c user.email=t@example.com "$@"; }
git init -q -b main "$W"
printf 'a\nb\n' > "$W/keep.txt"; echo old > "$W/gone.txt"; echo s > "$W/sibling.txt"; g add .; g commit -qm base

# Build round, then a sibling task commits, then a fix round.
printf 'a\nBUILD\n' > "$W/keep.txt"; rm "$W/gone.txt"; echo one > "$W/new.txt"
bash -c "$(block reviewer.md 'P="<RUN>/task-<N>/review-<k>.diff"' 0)"; ok $? "whole-task diff block runs"
bash -c "$(block reviewer.md GIT_INDEX_FILE 0)"; ok $? "reviewed-state block runs on the build round"
grep -q BUILD "$D/review-0.diff" && grep -q '+one' "$D/review-0.diff"; ok $? "whole-task diff has tracked and new files"
[ ! -e "$D/review-0-fix.diff" ]; ok $? "no fix diff on the build round"
echo s2 > "$W/sibling.txt"; g add sibling.txt; g commit -qm sibling
echo FIX >> "$W/new.txt"; before="$(g status --porcelain)"
bash -c "$(block reviewer.md GIT_INDEX_FILE 1)"; ok $? "reviewed-state block runs on a fix round"
grep -q '^+FIX' "$D/review-1-fix.diff"; ok $? "fix diff shows the fix"
! grep -qE 'BUILD|gone.txt|sibling' "$D/review-1-fix.diff"; ok $? "fix diff leaves out the build and the sibling commit"
[ "$before" = "$(g status --porcelain)" ]; ok $? "real index and files untouched"
bash -c "$(block reviewer.md GIT_INDEX_FILE 2)"; ok $? "a fix that changes nothing does not abort"
grep -q 'changed no file' "$D/review-2-fix.diff"; ok $? "an unchanged fix round says so"
rm "$D/tree-1"; ! bash -c "$(block reviewer.md GIT_INDEX_FILE 2)" 2>/dev/null; ok $? "a missing earlier state fails"

# Fable fingerprint: new verification output is ignored, changed contents are not.
bash -c "$(block adversarial-review.md 'touch "<RUN>/generated.txt"' 0)"; ok $? "untracked list block runs"
fp() { bash -c "$(block adversarial-review.md 'git diff --binary HEAD' 0)"; }
a="$(fp)"; ok $? "fingerprint block runs"
echo cov > "$W/coverage.txt"; [ "$a" = "$(fp)" ]; ok $? "new untracked file keeps the fingerprint"
new() { bash -c "$(block adversarial-review.md '"<RUN>/generated.txt" "<RUN>/<name>/untracked-before")' 0)"; }
[ "$(new)" = coverage.txt ]; ok $? "a new untracked file is listed"
echo coverage.txt >> "$T/run/generated.txt"; [ -z "$(new)" ]; ok $? "known generated output is not listed"
mkdir -p "$W/src/[id]"; echo x > "$W/src/coverage.txt"; echo x > "$W/src/[id]/g.ts"
[ "$(new)" = "$(printf 'src/[id]/g.ts\nsrc/coverage.txt')" ]; ok $? "only the exact path is exempt"
echo 'src/[id]/g.ts' >> "$T/run/generated.txt"; [ "$(new)" = src/coverage.txt ]; ok $? "paths with brackets are matched literally"; rm -r "$W/src"
echo x >> "$W/new.txt"; b="$(fp)"; [ "$a" != "$b" ]; ok $? "changed untracked file changes it"
echo x >> "$W/keep.txt"; [ "$b" != "$(fp)" ]; ok $? "changed tracked file changes it"
rm "$W/new.txt"; ! fp >/dev/null 2>&1; ok $? "removed untracked file fails the snapshot"

# Files outside every task: the patch names an outside edit and skips declared paths.
g checkout -q -- .; echo hidden >> "$W/keep.txt"; echo outside >> "$W/sibling.txt"
bash -c "$(block reviewer.md ':(exclude,top)' 0 | sed -e 's/<declared path 1>/keep.txt/' -e 's/<declared path 2>/gone.txt/' -e 's/<before|after>/after/')"; ok $? "outside patch block runs"
grep -q sibling.txt "$D/review-0-outside-after.patch" && ! grep -q keep.txt "$D/review-0-outside-after.patch"; ok $? "outside patch names only undeclared files"

# Moved base: each side lists only its own files.
git init -q --bare -b main "$T/o.git"; g remote add origin "$T/o.git"; g checkout -q -- .; g push -q origin main
g checkout -q -b feature; echo f > "$W/feature.txt"; g add feature.txt; g commit -qm feature
g checkout -q main; echo i > "$W/incoming.txt"; g add incoming.txt; g commit -qm incoming; g push -q origin main; g checkout -q feature
out="$(bash -c "$(block finish-branch.md 'HEAD...origin/<base>' 0)")"; ok $? "moved-base block runs"
[ "$out" = "$(printf 'incoming.txt\nfeature.txt')" ]; ok $? "moved-base lists incoming, then branch files"
[ "$fail" = 0 ] && echo "ALL PASS"; exit "$fail"
