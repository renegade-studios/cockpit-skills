#!/bin/sh
# Tests skills/backlog-items/backlog.sh, and the workflow steps that call it, against throwaway bare
# remotes with two clones (Ann's and Bob's) under a temporary folder, which it removes. It never
# touches this repo's own remote. Plain sh, like the script.
#
#   sh tests/backlog-test.sh [--posix-awk | --worktree-base]
#
# --posix-awk runs every awk as gawk --posix, to catch what a macOS awk wouldn't take.
# The workflow steps are read out of workflows/*.yaml and run as Cockpit runs them: each variable
# becomes one quoted word ("$COCKPIT_RUN_BASE"), with {{package.folder}} a read-only copy of this
# package's skills/, as Cockpit's plugin folder is.

repo=$(cd "$(dirname "$0")/.." && pwd)
root=$(mktemp -d) || exit 1
trap 'chmod -R u+w "$root" 2>/dev/null; rm -rf "$root"' EXIT
today=$(date +%F)

# Hermetic git: no global or system config (signing, hooks), identities set per clone.
export GIT_CONFIG_GLOBAL="$root/gitconfig" GIT_CONFIG_NOSYSTEM=1
git config --global init.defaultBranch main
git config --global advice.detachedHead false

if [ "$1" = --posix-awk ]; then
  mkdir -p "$root/bin"
  printf '#!/bin/sh\nexec gawk --posix "$@"\n' > "$root/bin/awk"
  chmod +x "$root/bin/awk"
  PATH=$root/bin:$PATH
  echo "# every awk is gawk --posix"
fi

# Cockpit's copy of the package: only skills/, read-only, not executable.
pkg=$root/plugins/cockpit@test
mkdir -p "$pkg"
cp -R "$repo/skills" "$pkg/skills"
find "$pkg" -type f -exec chmod a-wx {} +
chmod -R a-w "$pkg"
BL=$pkg/skills/backlog-items/backlog.sh

pass=0 fails=0
ok() { pass=$((pass + 1)); echo "ok - $1"; }
no() { fails=$((fails + 1)); echo "not ok - $1"; [ -z "$2" ] || printf '%s\n' "$2" | sed 's/^/    | /'; }
# check <description> <command>...: passes when the command succeeds.
check() { d=$1; shift; if "$@"; then ok "$d"; else no "$d" "$out"; fi; }
has() { printf '%s\n' "$1" | grep -qF -e "$2"; }
lacks() { ! has "$1" "$2"; }
same() { [ "$1" = "$2" ] || { out="wanted: $2
got:    $1"; return 1; }; }

# An item file: mkitem <file> <number> <slug> <status> <title> [extra front matter line]...
mkitem() {
  f=$1 n=$2 status=$4 title=$5
  shift 5
  {
    echo ---
    echo "status: $status"
    echo "kind: feature"
    for l in "$@"; do echo "$l"; done
    echo "added: 2026-12-01"
    echo ---
    echo
    echo "# $n · $title"
    echo
    echo "## What to build"
    echo "Something for $title."
    echo
    echo "## Acceptance criteria"
    echo "- [ ] It works."
    echo
    echo "## Verified by"
    echo "A test."
  } > "$f"
}

# A world: a bare remote with a seeded backlog and two clones, $A (Ann) and $B (Bob).
world=0
fresh() {
  world=$((world + 1))
  # A space in every path, as a project folder may have.
  W="$root/w $world"
  mkdir -p "$W/seed/docs/backlog" "$W/seed/src" "$W/runs"
  git init -q --bare "$W/remote.git"
  git -C "$W/remote.git" config receive.denyNonFastForwards false
  (
    cd "$W/seed" || exit 1
    git init -q
    git config user.name Seed && git config user.email seed@example.com
    if [ "$1" != empty ]; then
      cp "$repo/skills/backlog-items/format.md" docs/backlog/README.md
      mkitem docs/backlog/001-alpha.md 001 alpha ready Alpha "area: ui"
      mkitem docs/backlog/002-beta.md 002 beta ready Beta "area: core"
      mkitem docs/backlog/003-gamma.md 003 gamma ready Gamma "area: core" "blockedBy: [002]"
    fi
    echo app > src/app.txt
    git add -A && git commit -q -m seed
    git remote add origin "$W/remote.git"
    git push -q origin main
  )
  for who in A:Ann B:Bob; do
    d=$W/${who%%:*}
    git clone -q "$W/remote.git" "$d"
    git -C "$d" config user.name "${who#*:}"
    git -C "$d" config user.email "${who#*:}@example.com"
  done
  A=$W/A B=$W/B
}

# The file on the remote's main: onbase <path>.
onbase() { git --git-dir="$W/remote.git" show "main:$1" 2>/dev/null; }
tip() { git --git-dir="$W/remote.git" rev-parse main; }
basefiles() { git --git-dir="$W/remote.git" ls-tree -r --name-only main docs/backlog | sed 's,docs/backlog/,,'; }

# A pre-push hook in a clone that runs a command once, before the clone's next push lands: the base
# moves under that push, so the remote refuses it.
moves_once() {
  hook=$1/.git/hooks/pre-push
  cat > "$hook" <<EOF
#!/bin/sh
[ -f "$1/.git/moved" ] && exit 0
touch "$1/.git/moved"
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_PREFIX GIT_QUARANTINE_PATH GIT_OBJECT_DIRECTORY GIT_ALTERNATE_OBJECT_DIRECTORIES
( $2 ) >/dev/null 2>&1
exit 0
EOF
  chmod +x "$hook"
  rm -f "$1/.git/moved"
}
still() { rm -f "$1/.git/hooks/pre-push"; }

# A workflow step's command, as Cockpit runs it: step <workflow> <step key> <run|on_stop>.
command_of() {
  awk -v key="$2" -v field="$3" '
    function ind(s) { match(s, /^ */); return RLENGTH }
    !found && $0 ~ "^ *" key ":[ ]*$" { found = 1; ki = ind($0); next }
    found && !inside {
      if ($0 ~ /^ *$/) next
      if (ind($0) <= ki) exit
      if ($0 ~ "^ *" field ": ") {
        fi = ind($0); v = $0; sub("^ *" field ": ", "", v)
        if (v == "|-" || v == "|") { inside = 1; next }
        print v; exit
      }
      next
    }
    inside {
      if ($0 ~ /^ *$/) { print ""; next }
      if (ind($0) <= fi) exit
      if (!bi) bi = ind($0)
      print substr($0, bi + 1)
    }' "$repo/workflows/$1.yaml" |
    sed -e 's/{{package\.folder}}/"$COCKPIT_PACKAGE_FOLDER"/g' -e 's/{{run\.folder}}/"$COCKPIT_RUN_FOLDER"/g' \
        -e 's/{{run\.branch}}/"$COCKPIT_RUN_BRANCH"/g' -e 's/{{run\.base}}/"$COCKPIT_RUN_BASE"/g' \
        -e 's/{{item\.branch}}/"$COCKPIT_RUN_BRANCH"/g'
}
# step <checkout> <workflow> <step key> <run|on_stop> <run branch> <run folder> [package folder]
# Sets out (the step's log) and returns its exit code.
step() {
  cmd=$(command_of "$2" "$3" "$4")
  [ -n "$cmd" ] || { out="no $4 for $3 in $2"; return 1; }
  out=$(cd "$1" && COCKPIT_PACKAGE_FOLDER=${7:-$pkg} COCKPIT_RUN_BRANCH=$5 COCKPIT_RUN_BASE=main COCKPIT_RUN_FOLDER=$6 sh -c "$cmd" 2>&1)
}
bl() { out=$(cd "$1" && shift && sh "$BL" "$@" 2>&1); }

# The worktree is on the branch, clean, and not mid-merge.
clean_on() {
  [ "$(git -C "$1" symbolic-ref -q HEAD)" = "refs/heads/$2" ] &&
    [ -z "$(git -C "$1" status --porcelain --untracked-files=no)" ] &&
    ! git -C "$1" rev-parse -q --verify MERGE_HEAD >/dev/null
}

# ---------------------------------------------------------------------------------------------
echo "# filing from a session worktree"
fresh
git -C "$A" checkout -q -b development
git -C "$A" push -q origin development
git -C "$A" tag development
bl "$A" base
check "a plain checkout resolves a branch with a same-named tag" same "$out" development
session=cockpit/session-12345678
sessiontree=$W/session
git -C "$A" worktree add -q -b "$session" "$sessiontree" refs/heads/development
git -C "$A" tag "$session"
git -C "$A" config --local "branch.$session.cockpitBase" development
git -C "$A" checkout -q main
bl "$A" base
check "a plain checkout files to its own branch" same "$out" main
if bl "$sessiontree" base; then ok "resolves a session worktree's base"; else no "resolves a session worktree's base" "$out"; fi
base=$out
check "the worktree keeps its original base" same "$out" development
mkdir -p "$W/draft"
mkitem "$W/draft/004-filed.md" 004 filed ready Filed
if bl "$sessiontree" add "$base" --push "$W/draft/004-filed.md"; then ok "files using the resolved base"; else no "files using the resolved base" "$out"; fi
check "the item landed on development" git --git-dir="$W/remote.git" cat-file -e development:docs/backlog/004-filed.md
check "main has no copy" sh -c '! git --git-dir="$1" cat-file -e main:docs/backlog/004-filed.md 2>/dev/null' sh "$W/remote.git"
check "session branch is unchanged" clean_on "$sessiontree" "$session"
git -C "$sessiontree" config --local --unset "branch.$session.cockpitBase"
if bl "$sessiontree" base; then no "a session with no recorded base refuses" "$out"; else ok "a session with no recorded base refuses"; fi
check "explains the missing original base" has "$out" "no recorded base branch"
git -C "$A" checkout -q -b cockpit/session-87654321
bl "$A" base
check "a plain checkout with a session-shaped branch files there" same "$out" cockpit/session-87654321
git -C "$A" checkout -q --detach HEAD
if bl "$A" base; then no "a detached checkout refuses" "$out"; else ok "a detached checkout refuses"; fi
echo "# Merge rejects duplicate backlog numbers"
for wf in backlog-2-shipped idea-2-shipped; do
  fresh
  bl "$A" claim main "$W/runs/duplicate" 1
  git -C "$A" fetch -q && git -C "$A" checkout -q -b cockpit/duplicate origin/main
  mkitem "$A/docs/backlog/004-mine.md" 004 mine ready Mine
  git -C "$A" add docs/backlog && git -C "$A" commit -q -m "Ann's item"
  (
    cd "$B" && git pull -q && mkitem docs/backlog/004-other.md 004 other ready Other &&
      git add docs/backlog && git commit -q -m "Bob's item" && git push -q origin main
  )
  before=$(tip)
  if step "$A" "$wf" land run cockpit/duplicate "$W/runs/duplicate"; then no "$wf refuses the duplicate number" "$out"; else ok "$wf refuses the duplicate number"; fi
  check "names the run's item" has "$out" "docs/backlog/004-mine.md"
  check "names the base's item" has "$out" "docs/backlog/004-other.md"
  check "the base is untouched" same "$(tip)" "$before"
  check "the run's branch is still clean" clean_on "$A" cockpit/duplicate
  git -C "$A" rm -q docs/backlog/004-mine.md
  mkitem "$A/docs/backlog/005-mine.md" 005 mine ready Mine
  mkdir -p "$A/docs/backlog/specs"
  echo spec > "$A/docs/backlog/specs/004-mine.md"
  git -C "$A" add docs/backlog && git -C "$A" commit -q -m "Renumber the item"
  if step "$A" "$wf" land run cockpit/duplicate "$W/runs/duplicate"; then ok "$wf can retry with distinct numbers"; else no "$wf can retry with distinct numbers" "$out"; fi
  check "the run's item landed" has "$(basefiles)" "005-mine.md"
  check "the picked item was marked done" has "$(onbase docs/backlog/001-alpha.md)" "status: done"
done
if [ "$1" = --worktree-base ]; then
  echo "$pass passed, $fails failed"
  [ "$fails" = 0 ]; exit $?
fi

# ---------------------------------------------------------------------------------------------
echo "# list and show"
fresh
bl "$A" list main
check "list prints one line per item" same "$(printf '%s\n' "$out" | wc -l | tr -d ' ')" 3
check "list gives number, status, kind, area, blockedBy, added, slug, title, claim, needs, spec" \
  same "$(printf '%s\n' "$out" | sed -n 3p)" "$(printf '003\tready\tfeature\tcore\t002\t2026-12-01\tgamma\tGamma\t-\t-\t-')"
bl "$A" show main 2
check "show prints the item's Markdown" has "$out" "# 002 · Beta"
bl "$A" show main 02
check "show takes a number however it is padded" has "$out" "# 002 · Beta"
bl "$A" show main 1 3
check "show of several heads each" sh -c 'printf "%s\n" "$1" | grep -qx "==> 1 <==" && printf "%s\n" "$1" | grep -qx "==> 3 <=="' sh "$out"
if bl "$A" show main 9; then no "show of an item that isn't there fails"; else ok "show of an item that isn't there fails"; fi
fresh empty
bl "$A" list main
check "list of a project with no backlog prints nothing" same "$out" ""

# ---------------------------------------------------------------------------------------------
echo "# add --push (backlog-add)"
fresh
mkdir -p "$W/d1" "$W/d2" "$W/d3" "$W/d4"
mkitem "$W/d1/004-delta.md" 004 delta ready Delta
bl "$A" add main --push "$W/d1/004-delta.md"
check "files an item on the base and says so" has "$out" "added 004 · Delta"
check "the item is on the base" has "$(onbase docs/backlog/004-delta.md)" "# 004 · Delta"
check "its commit says which" same "$(git --git-dir="$W/remote.git" log -1 --format=%s main)" "Backlog: 004 Delta"
# Bob numbered from a stale base: his two items take the next free numbers, references with them.
mkitem "$W/d2/004-epsilon.md" 004 epsilon ready Epsilon
mkitem "$W/d2/005-zeta.md" 005 zeta ready Zeta "blockedBy: [004]"
echo "Needs item 004 first; 3 other things stay." >> "$W/d2/005-zeta.md"
bl "$B" add main --push "$W/d2/004-epsilon.md" "$W/d2/005-zeta.md"
check "a taken number moves every new item on" has "$out" "added 005 · Epsilon (was 004)"
check "and the second" has "$out" "added 006 · Zeta (was 005)"
z=$(onbase docs/backlog/006-zeta.md)
check "references between them follow" sh -c 'printf "%s\n" "$1" | grep -qx "blockedBy: \[005\]" && printf "%s\n" "$1" | grep -q "Needs item 005 first; 3 other things"' sh "$z"
check "the heading follows" has "$z" "# 006 · Zeta"
# The base moves while Bob pushes: his push is refused, and he files again on the moved base.
mkitem "$W/d3/007-eta.md" 007 eta ready Eta
mkitem "$W/d4/007-theta.md" 007 theta ready Theta
moves_once "$B" "cd '$A' && sh '$BL' add main --push '$W/d3/007-eta.md'"
bl "$B" add main --push "$W/d4/007-theta.md"
still "$B"
check "a refused push files again on the moved base" has "$out" "added 008 · Theta (was 007)"
check "both are on the base" sh -c 'printf "%s\n" "$1" | grep -qx 007-eta.md && printf "%s\n" "$1" | grep -qx 008-theta.md' sh "$(basefiles)"
before=$(tip)
mkitem "$W/d1/009-beta.md" 009 beta ready Beta
if bl "$A" add main --push "$W/d1/009-beta.md"; then no "a slug the base has stops add --push"; else ok "a slug the base has stops add --push"; fi
check "naming both" has "$out" "009-beta.md here and 002-beta.md on main"
check "pushing nothing" same "$(tip)" "$before"
# A revision: the same number and slug replaces the item (marking it idea).
bl "$A" show main 1
printf '%s\n' "$out" | awk '/^status: /{print "status: idea"; next} {print} /^## What to build/{print "Waits on a decision about the theme."}' > "$W/d1/001-alpha.md"
bl "$A" add main --revise --push "$W/d1/001-alpha.md"
check "--revise replaces the item of that number and slug" has "$out" "revised 001 · Alpha"
check "on the base" same "$(onbase docs/backlog/001-alpha.md | sed -n 2p)" "status: idea"
check "its commit says so" same "$(git --git-dir="$W/remote.git" log -1 --format=%s main)" "Backlog: mark 001 idea"
# Both file the same idea at once, with the same number: the second is stopped, not written over.
mkdir -p "$W/same-a" "$W/same-b"
mkitem "$W/same-a/009-twice.md" 009 twice ready Twice "area: anns"
mkitem "$W/same-b/009-twice.md" 009 twice ready Twice "area: bobs"
moves_once "$B" "cd '$A' && sh '$BL' add main --push '$W/same-a/009-twice.md'"
if bl "$B" add main --push "$W/same-b/009-twice.md"; then no "the same item filed twice at once stops the second"; else ok "the same item filed twice at once stops the second"; fi
still "$B"
check "naming it" has "$out" "same slug: 009-twice.md here and 009-twice.md on main"
check "and leaves the first as it was" has "$(onbase docs/backlog/009-twice.md)" "area: anns"
# A revision never takes another run's claim away by accident.
bl "$A" claim main "$W/runs/rH" 2
mkitem "$W/d1/002-beta.md" 002 beta idea Beta
before=$(tip)
if bl "$B" add main --revise --push "$W/d1/002-beta.md"; then no "a claimed item isn't revised"; else ok "a claimed item isn't revised"; fi
check "saying who holds it" has "$out" "002 is claimed by Ann · $today · run rH"
check "pushing nothing" same "$(tip)" "$before"
bl "$B" add main --revise --push -t "Ann · $today · run rH" "$W/d1/002-beta.md"
check "unless its claim is given" has "$out" "revised 002 · Beta"
fresh empty
mkdir -p "$W/d"
mkitem "$W/d/001-first.md" 001 first ready First
bl "$A" add main --push "$W/d/001-first.md"
check "the first item copies format.md in as the README" same "$(onbase docs/backlog/README.md)" "$(cat "$repo/skills/backlog-items/format.md")"
mkitem "$W/d/999-last.md" 999 last ready Last
bl "$A" add main --push "$W/d/999-last.md"
mkitem "$W/d/999-next.md" 999 next ready Next
bl "$A" add main --push "$W/d/999-next.md"
check "the item after 999 is 1000" has "$out" "added 1000 · Next (was 999)"
check "with its file" has "$(basefiles)" "1000-next.md"

# ---------------------------------------------------------------------------------------------
echo "# add on the run's branch (backlog-items)"
fresh
git -C "$A" checkout -q -b cockpit/r1 origin/main
run=$W/runs/r1 && mkdir -p "$run/drafts"
mkitem "$run/drafts/004-foo.md" 004 foo ready Foo
mkitem "$run/drafts/005-bar.md" 005 bar ready Bar "blockedBy: [004]"
printf '# Foo spec\n\n## Goal\nFoo and bar.\n' > "$run/drafts/foo-spec.md"
before=$(tip)
bl "$A" add main --spec "$run/drafts/foo-spec.md" --run "$run" "$run/drafts/004-foo.md" "$run/drafts/005-bar.md"
check "files the items on the branch" sh -c 'test -f "$1/docs/backlog/004-foo.md" && test -f "$1/docs/backlog/005-bar.md"' sh "$A"
check "and says so" has "$out" "added 005 · Bar"
check "committed on the branch, named for the spec" same "$(git -C "$A" log -1 --format=%s)" "Backlog: Foo spec"
check "pushing nothing" same "$(tip)" "$before"
check "each item names the spec" has "$(cat "$A/docs/backlog/005-bar.md")" "spec: specs/foo-spec.md"
check "the spec ends with its items" same "$(tail -n 3 "$A/docs/backlog/specs/foo-spec.md")" "## Backlog items
- 004 · Foo (\`004-foo.md\`)
- 005 · Bar (\`005-bar.md\`)"
check "--run writes picks.txt" same "$(cat "$run/picks.txt")" "docs/backlog/004-foo.md
docs/backlog/005-bar.md"
# A revision from the gate: the call files the run's whole set again.
mkitem "$run/drafts/006-baz.md" 006 baz ready Baz
bl "$A" add main --spec "$run/drafts/foo-spec.md" "$run/drafts/004-foo.md" "$run/drafts/006-baz.md"
check "a second call replaces the run's earlier set" sh -c 'test -f "$1/docs/backlog/006-baz.md" && test ! -f "$1/docs/backlog/005-bar.md"' sh "$A"
check "and the spec's list" lacks "$(cat "$A/docs/backlog/specs/foo-spec.md")" "005 · Bar"
mkitem "$run/drafts/007-alpha.md" 007 alpha ready Alpha
bl "$A" add main --spec "$run/drafts/foo-spec.md" "$run/drafts/004-foo.md" "$run/drafts/006-baz.md" "$run/drafts/007-alpha.md"
check "a slug the base has is said, not stopped, on the branch" has "$out" "same slug: 007-alpha.md here and 001-alpha.md on main"
check "and filed" test -f "$A/docs/backlog/007-alpha.md"
# backlog-pick marking a stale item on its run's branch: a revision, landed with the run.
git -C "$A" checkout -q -b cockpit/rm origin/main
bl "$A" show main 3
printf '%s\n' "$out" | sed 's/^status: ready$/status: idea/' > "$W/003-gamma.md"
before=$(tip)
bl "$A" add main --revise "$W/003-gamma.md"
check "a revision on the run's branch says so" has "$out" "revised 003 · Gamma"
check "and is committed there, not pushed" sh -c '[ "$(git -C "$1" log -1 --format=%s)" = "Backlog: mark 003 idea" ] && grep -qx "status: idea" "$1/docs/backlog/003-gamma.md" && [ "$(git --git-dir="$2/remote.git" rev-parse main)" = "$3" ]' sh "$A" "$W" "$before"
git -C "$A" checkout -q -b cockpit/r1b origin/main
printf '# Taken\n' > "$W/taken.md"
(cd "$W/seed" && mkdir -p docs/backlog/specs && echo old > docs/backlog/specs/taken.md && git add -A && git commit -q -m spec && git push -q origin main)
git -C "$A" fetch -q && git -C "$A" reset -q --hard origin/main
if bl "$A" add main --spec "$W/taken.md" "$run/drafts/004-foo.md"; then no "a spec the branch has stops add"; else ok "a spec the branch has stops add"; fi
check "asking for another slug" has "$out" "give the spec another slug"
check "changing nothing" sh -c '[ -z "$(git -C "$1" status --porcelain)" ]' sh "$A"
# A commit a hook refuses leaves the branch, with what it filed before, as it was.
fresh empty
git -C "$A" checkout -q -b cockpit/rh origin/main
mkitem "$W/001-a.md" 001 a ready A
mkitem "$W/002-b.md" 002 b ready B
bl "$A" add main "$W/001-a.md"
check "the README it copies in is writable" test -w "$A/docs/backlog/README.md"
printf '#!/bin/sh\nexit 1\n' > "$A/.git/hooks/pre-commit" && chmod +x "$A/.git/hooks/pre-commit"
if bl "$A" add main "$W/002-b.md"; then no "a refused commit fails add"; else ok "a refused commit fails add"; fi
check "and leaves the branch as it was" sh -c '[ -z "$(git -C "$1" status --porcelain)" ] && test -f "$1/docs/backlog/001-a.md"' sh "$A"

# ---------------------------------------------------------------------------------------------
echo "# Add to backlog (idea-2-backlog land)"
fresh
mkdir -p "$W/d"
# Ann's run writes 004 and 005 (blocked by 004) with a spec; Bob files 004 on the base meanwhile.
git -C "$A" checkout -q -b cockpit/r1 origin/main
mkitem "$W/d/004-foo.md" 004 foo ready Foo
mkitem "$W/d/005-bar.md" 005 bar ready Bar "blockedBy: [004]"
echo "Comes after item 004 · Foo." >> "$W/d/005-bar.md"
printf '# Foo spec\n' > "$W/d/foo-spec.md"
bl "$A" add main --spec "$W/d/foo-spec.md" "$W/d/004-foo.md" "$W/d/005-bar.md"
mkitem "$W/d/004-other.md" 004 other ready Other
bl "$B" add main --push "$W/d/004-other.md"
if step "$A" idea-2-backlog land run cockpit/r1 ""; then ok "lands with a taken number"; else no "lands with a taken number" "$out"; fi
check "renumbering the run's items" has "$out" "Renumbered 004-foo.md to 005-foo.md"
check "all of them, in order" has "$out" "Renumbered 005-bar.md to 006-bar.md"
check "the base has 004, 005 and 006" sh -c 'printf "%s\n" "$1" | grep -qx 004-other.md && printf "%s\n" "$1" | grep -qx 005-foo.md && printf "%s\n" "$1" | grep -qx 006-bar.md' sh "$(basefiles)"
bar=$(onbase docs/backlog/006-bar.md)
check "the renumbered item names its blocker's new number" sh -c 'printf "%s\n" "$1" | grep -qx "blockedBy: \[005\]" && printf "%s\n" "$1" | grep -q "after item 005 · Foo"' sh "$bar"
check "the spec's list follows" has "$(onbase docs/backlog/specs/foo-spec.md)" "- 006 · Bar (\`006-bar.md\`)"
check "the worktree is back on the run's branch, clean" clean_on "$A" cockpit/r1
# Numbers free: no renumber commit.
git -C "$A" checkout -q -b cockpit/r2 origin/main
mkitem "$W/d/007-qux.md" 007 qux ready Qux
bl "$A" add main "$W/d/007-qux.md"
step "$A" idea-2-backlog land run cockpit/r2 ""
check "free numbers land with no renumber" sh -c '! printf "%s\n" "$1" | grep -q Renumbered && [ "$(git -C "$2" log -1 --format=%s cockpit/r2)" = "Backlog: 007 Qux" ]' sh "$out" "$A"
check "and the item on the base" has "$(basefiles)" "007-qux.md"
# The base moves while Ann pushes: the push is refused, and the next round renumbers again.
git -C "$A" checkout -q -b cockpit/r3 origin/main
mkitem "$W/d/008-quux.md" 008 quux ready Quux
mkitem "$W/d/008-other2.md" 008 other2 ready Other2
bl "$A" add main "$W/d/008-quux.md"
moves_once "$A" "cd '$B' && sh '$BL' add main --push '$W/d/008-other2.md'"
if step "$A" idea-2-backlog land run cockpit/r3 ""; then ok "a refused push goes round again"; else no "a refused push goes round again" "$out"; fi
still "$A"
check "saying the base moved" has "$out" "main moved while merging; trying again"
check "and renumbers what was taken meanwhile" sh -c 'printf "%s\n" "$1" | grep -qx 008-other2.md && printf "%s\n" "$1" | grep -qx 009-quux.md' sh "$(basefiles)"
# The same slug, under another number: stop, name both, merge nothing, leave the worktree clean.
git -C "$A" checkout -q -b cockpit/r4 origin/main
mkitem "$W/d/010-alpha.md" 010 alpha ready Alpha
bl "$A" add main "$W/d/010-alpha.md"
before=$(tip)
if step "$A" idea-2-backlog land run cockpit/r4 ""; then no "a slug the base has stops the land"; else ok "a slug the base has stops the land"; fi
check "naming both files" has "$out" "010-alpha.md here and 001-alpha.md on main look like the same item"
check "merging nothing" same "$(tip)" "$before"
check "not renumbered" test -f "$A/docs/backlog/010-alpha.md"
check "the worktree clean on the run's branch" clean_on "$A" cockpit/r4
# The same path from both: Bob files 010-newthing while Ann's run holds its own.
git -C "$A" checkout -q -b cockpit/r5 origin/main
mkitem "$W/d/010-newthing.md" 010 newthing ready Newthing
bl "$A" add main "$W/d/010-newthing.md"
mkitem "$W/d/b-010-newthing.md" 010 newthing idea "Newthing, Bob's"
mkdir -p "$W/db" && cp "$W/d/b-010-newthing.md" "$W/db/010-newthing.md"
bl "$B" add main --push "$W/db/010-newthing.md"
if step "$A" idea-2-backlog land run cockpit/r5 ""; then no "the same path stops the land"; else ok "the same path stops the land"; fi
check "naming both" has "$out" "010-newthing.md here and 010-newthing.md on main look like the same item"
check "clean on the branch" clean_on "$A" cockpit/r5
# The same spec path with other content.
git -C "$A" checkout -q -b cockpit/r6 origin/main
mkitem "$W/d/020-s1.md" 020 s1 ready S1
printf '# Shared\nAnn\n' > "$W/d/shared.md"
bl "$A" add main --spec "$W/d/shared.md" "$W/d/020-s1.md"
mkdir -p "$W/ds" && mkitem "$W/ds/020-s2.md" 020 s2 ready S2 && printf '# Shared\nBob\n' > "$W/ds/shared.md"
bl "$B" add main --push --spec "$W/ds/shared.md" "$W/ds/020-s2.md"
if step "$A" idea-2-backlog land run cockpit/r6 ""; then no "the same spec path stops the land"; else ok "the same spec path stops the land"; fi
check "naming it" has "$out" "docs/backlog/specs/shared.md here and docs/backlog/specs/shared.md on main look like the same spec"
# Any other conflict aborts the merge and leaves the worktree clean too.
git -C "$A" checkout -q -b cockpit/r7 origin/main
echo ann > "$A/src/app.txt" && git -C "$A" commit -q -am "Ann's change"
(cd "$B" && git pull -q && echo bob > src/app.txt && git commit -q -am "Bob's change" && git push -q origin main)
before=$(tip)
if step "$A" idea-2-backlog land run cockpit/r7 ""; then no "a conflict fails the land"; else ok "a conflict fails the land"; fi
check "naming the files" has "$out" "src/app.txt"
check "clean on the branch, no merge in progress" clean_on "$A" cockpit/r7
check "the base untouched" same "$(tip)" "$before"

# ---------------------------------------------------------------------------------------------
echo "# Add to backlog with the run folder (idea-2-shipped add-items)"
fresh
mkdir -p "$W/d"
run=$W/runs/rS && mkdir -p "$run/drafts" "$run/tickets"
git -C "$A" checkout -q -b cockpit/rS origin/main
mkitem "$run/drafts/004-one.md" 004 one ready One
mkitem "$run/drafts/005-two.md" 005 two idea Two "blockedBy: [004]"
printf '# One and two\n' > "$run/drafts/one-and-two.md"
bl "$A" add main --spec "$run/drafts/one-and-two.md" --run "$run" "$run/drafts/004-one.md" "$run/drafts/005-two.md"
cat > "$run/tickets.json" <<'EOF'
[
  { "id": "01", "item": "004", "slug": "one", "title": "One", "blockedBy": [], "file": "tickets/01-one.md" },
  { "id": "02", "item": "005", "slug": "two", "title": "Two", "blockedBy": ["01"], "file": "tickets/02-two.md" }
]
EOF
printf '# Tickets\n\n## 01 · 004 · One\n\n## 02 · 005 · Two\nBlocked by: 01\n' > "$run/tickets.md"
printf '# 01: 004 · One\n' > "$run/tickets/01-one.md"
printf '# 02: 005 · Two\n' > "$run/tickets/02-two.md"
printf '# Backlog items · One and two\n\n## 004 · One\n\n## 005 · Two\n' > "$run/items.md"
cp "$run/drafts/one-and-two.md" "$run/spec.md"
mkitem "$W/d/004-taken.md" 004 taken ready Taken
bl "$B" add main --push "$W/d/004-taken.md"
mv "$run/picks.txt" "$run/kept"
before=$(tip)
if step "$A" idea-2-shipped add-items run cockpit/rS "$run"; then no "add-items with no picks.txt fails"; else ok "add-items with no picks.txt fails"; fi
check "landing nothing unclaimed" same "$(tip)" "$before"
mv "$run/kept" "$run/picks.txt"
if step "$A" idea-2-shipped add-items run cockpit/rS "$run"; then ok "add-items lands with a taken number"; else no "add-items lands with a taken number" "$out"; fi
check "picks.txt names the numbers that landed" same "$(cat "$run/picks.txt")" "docs/backlog/005-one.md
docs/backlog/006-two.md"
check "tickets.json too" sh -c 'grep -q "\"item\": \"005\"" "$1" && grep -q "\"item\": \"006\"" "$1"' sh "$run/tickets.json"
check "tickets.md, the tickets and items.md too" sh -c 'grep -q "01 · 005 · One" "$1/tickets.md" && grep -q "01: 005 · One" "$1/tickets/01-one.md" && grep -q "## 006 · Two" "$1/items.md"' sh "$run"
check "the items are building, claimed by the run, on the base" sh -c 'printf "%s\n" "$1" | grep -qx "status: building" && printf "%s\n" "$1" | grep -qx "claim: Ann · $2 · run rS"' sh "$(onbase docs/backlog/006-two.md)" "$today"

# ---------------------------------------------------------------------------------------------
echo "# claim (backlog-pick)"
fresh
bl "$A" claim main "$W/runs/rA" 1 2
check "claims for the run" sh -c 'printf "%s\n" "$1" | grep -qx "claimed 001" && printf "%s\n" "$1" | grep -qx "claimed 002"' sh "$out"
check "on the base, before any ticket" sh -c 'printf "%s\n" "$1" | grep -qx "status: building" && printf "%s\n" "$1" | grep -qx "claim: Ann · $2 · run rA"' sh "$(onbase docs/backlog/002-beta.md)" "$today"
check "writing picks.txt" same "$(cat "$W/runs/rA/picks.txt")" "docs/backlog/001-alpha.md
docs/backlog/002-beta.md"
bl "$B" list main
check "list shows the claim" has "$out" "Ann · $today · run rA"
bl "$B" claim main "$W/runs/rB" 2 3
check "a second run is told who holds it" has "$out" "dropped 002: claimed by Ann · $today · run rA"
check "and drops what needs it" has "$out" "dropped 003: needs 002, which this run didn't get"
check "with none claimed, no picks.txt" test ! -f "$W/runs/rB/picks.txt"
# Two claims of one item pushed at once: Bob's push is refused, he looks again and keeps the rest.
fresh
moves_once "$B" "cd '$A' && sh '$BL' claim main '$W/runs/rA' 2"
bl "$B" claim main "$W/runs/rB" 1 2
still "$B"
check "the race: one gets it, the other is told who holds it" sh -c 'printf "%s\n" "$1" | grep -qx "claimed 001" && printf "%s\n" "$1" | grep -qx "dropped 002: claimed by Ann · $2 · run rA"' sh "$out" "$today"
check "the loser's picks.txt holds only what it got" same "$(cat "$W/runs/rB/picks.txt")" "docs/backlog/001-alpha.md"
check "the base has Ann's claim on 002" has "$(onbase docs/backlog/002-beta.md)" "claim: Ann · $today · run rA"
bl "$B" claim main "$W/runs/rB2" -t "Ann · $today · run rA" 2
check "a take-over claims a held item" has "$out" "claimed 002"
check "rewriting the claim on the base" sh -c 'printf "%s\n" "$1" | grep -qx "claim: Bob · $2 · run rB2" && [ "$(printf "%s\n" "$1" | grep -c "^claim: ")" = 1 ]' sh "$(onbase docs/backlog/002-beta.md)" "$today"
bl "$B" claim main "$W/runs/rB2" 2
check "a run's own claim is its own" has "$out" "claimed 002"

# ---------------------------------------------------------------------------------------------
echo "# release (Release items, and Merge's on_stop)"
# Ann's rA holds 003, and 002 until Bob's rB2 took it over: both are in rA's picks.txt.
bl "$A" claim main "$W/runs/rA" 3
printf 'docs/backlog/002-beta.md\ndocs/backlog/003-gamma.md\n' > "$W/runs/rA/picks.txt"
if step "$A" backlog-2-shipped release run cockpit/rA "$W/runs/rA"; then ok "Release items runs"; else no "Release items runs" "$out"; fi
check "it says so" has "$out" "Released the items of run rA on main"
check "the run's own claim goes back to ready" sh -c '! printf "%s\n" "$1" | grep -q "^claim: " && printf "%s\n" "$1" | grep -qx "status: ready"' sh "$(onbase docs/backlog/003-gamma.md)"
check "a claim another run took over stays with it" has "$(onbase docs/backlog/002-beta.md)" "claim: Bob · $today · run rB2"
before=$(tip)
mkdir -p "$W/runs/rNone"
if step "$A" backlog-2-shipped release run cockpit/rNone "$W/runs/rNone"; then ok "a run that picked nothing releases nothing"; else no "a run that picked nothing releases nothing" "$out"; fi
check "pushing nothing" same "$(tip)" "$before"
if step "$B" idea-2-shipped land on_stop cockpit/rB2 "$W/runs/rB2"; then ok "Merge's on_stop releases"; else no "Merge's on_stop releases" "$out"; fi
check "the stopped run's claim" sh -c '! printf "%s\n" "$1" | grep -q "^claim: "' sh "$(onbase docs/backlog/002-beta.md)"
bl "$A" claim main "$W/runs/rA3" 3
step "$A" backlog-2-shipped land on_stop cockpit/rA3 "$W/runs/rA3"
check "Backlog 2 Shipped's on_stop too" sh -c 'printf "%s\n" "$1" | grep -qx "status: ready"' sh "$(onbase docs/backlog/003-gamma.md)"
bl "$A" claim main "$W/runs/rA4" 3
step "$A" idea-2-shipped release run cockpit/rA4 "$W/runs/rA4"
check "and Idea 2 Shipped's Release items" sh -c 'printf "%s\n" "$1" | grep -qx "status: ready"' sh "$(onbase docs/backlog/003-gamma.md)"

# ---------------------------------------------------------------------------------------------
echo "# done (Merge), with the base moving"
for wf in backlog-2-shipped idea-2-shipped; do
  fresh
  cat > "$W/remote.git/hooks/post-receive" <<EOF
#!/bin/sh
cat >> "$W/pushes"
EOF
  chmod +x "$W/remote.git/hooks/post-receive"
  bl "$A" claim main "$W/runs/rM" 1 2
  echo "docs/backlog/099-gone.md" >> "$W/runs/rM/picks.txt"
  git -C "$A" fetch -q && git -C "$A" checkout -q -b cockpit/rM origin/main
  echo feature > "$A/src/feature.txt" && git -C "$A" add -A && git -C "$A" commit -q -m "The feature"
  moves_once "$A" "cd '$B' && git pull -q && echo other > src/other.txt && git add -A && git commit -q -m 'Bob lands' && git push -q origin main"
  if step "$A" "$wf" land run cockpit/rM "$W/runs/rM"; then ok "$wf Merge lands while the base moves"; else no "$wf Merge lands while the base moves" "$out"; fi
  still "$A"
  check "saying it went round again" has "$out" "main moved while merging; trying again"
  check "an item not on the base is said" has "$out" "099 not on the base: not marked done"
  a=$(onbase docs/backlog/001-alpha.md)
  check "the items are done, with a date and no claim" sh -c 'printf "%s\n" "$1" | grep -qx "status: done" && printf "%s\n" "$1" | grep -qx "done: $2" && ! printf "%s\n" "$1" | grep -q "^claim: "' sh "$a" "$today"
  bob=$(git --git-dir="$W/remote.git" log --format=%H --grep "Bob lands" main)
  marks=$(tip)
  merge=$(git --git-dir="$W/remote.git" rev-parse "main^")
  check "the marks sit on the merge, which sits on Bob's commit" sh -c '[ "$(git --git-dir="$1" log -1 --format=%s main)" = "Backlog: mark 001 002 done" ] && [ "$(git --git-dir="$1" log -1 --format=%s "$2")" = "Merge cockpit/rM into main" ] && [ "$(git --git-dir="$1" rev-parse "$2^1")" = "$3" ]' sh "$W/remote.git" "$merge" "$bob"
  check "one push brought the merge and the marks together" same "$(tail -n 1 "$W/pushes")" "$bob $marks refs/heads/main"
  check "the worktree is back on the run's branch, clean" clean_on "$A" cockpit/rM
done
# A conflict at Merge leaves the worktree clean and marks nothing.
fresh
bl "$A" claim main "$W/runs/rC" 1
git -C "$A" fetch -q && git -C "$A" checkout -q -b cockpit/rC origin/main
echo ann > "$A/src/app.txt" && git -C "$A" commit -q -am "Ann's change"
(cd "$B" && git pull -q && echo bob > src/app.txt && git commit -q -am "Bob's change" && git push -q origin main)
before=$(tip)
if step "$A" backlog-2-shipped land run cockpit/rC "$W/runs/rC"; then no "a conflict fails Merge"; else ok "a conflict fails Merge"; fi
check "clean on the branch, no merge in progress" clean_on "$A" cockpit/rC
check "the base untouched" same "$(tip)" "$before"

# ---------------------------------------------------------------------------------------------
echo "# a workflow copied into another package"
fresh
other=$root/plugins/project@test
mkdir -p "$other/skills/house-checks"
echo "# House checks" > "$other/skills/house-checks/SKILL.md"
git -C "$A" checkout -q -b cockpit/rP origin/main
mkdir -p "$W/d" && mkitem "$W/d/004-mine.md" 004 mine ready Mine
bl "$A" add main --run "$W/runs/rP" "$W/d/004-mine.md"
for s in "bug-2-shipped land run" "backlog-2-shipped merge run" "idea-2-shipped merge run" "idea-2-backlog land run" "idea-2-shipped add-items run" "idea-2-shipped land run" "idea-2-shipped release run" \
  "idea-2-shipped land on_stop" "backlog-2-shipped land run" "backlog-2-shipped release run" "backlog-2-shipped land on_stop"; do
  set -- $s
  if step "$A" "$1" "$2" "$3" cockpit/rP "$W/runs/rP" "$other"; then no "$1 $2 $3 without backlog.sh fails"; continue; fi
  check "$1 $2 $3 without backlog.sh fails naming what to copy" sh -c 'printf "%s\n" "$1" | grep -qF "No $2/skills/backlog-items/backlog.sh: copy the skills/backlog-items/ folder of the cockpit package"' sh "$out" "$other"
done
check "the failures left the worktree clean on the branch" clean_on "$A" cockpit/rP
chmod u+w "$other/skills" && cp -R "$repo/skills/backlog-items" "$other/skills/backlog-items"
if step "$A" idea-2-backlog land run cockpit/rP "" "$other"; then ok "with backlog.sh copied in, the copy runs"; else no "with backlog.sh copied in, the copy runs" "$out"; fi
check "and lands" has "$(basefiles)" "004-mine.md"

# ---------------------------------------------------------------------------------------------
echo "# the retro's tally.sh follows picks.txt"
fresh
runs=$A/.cockpit/runs
mkdir -p "$runs/rT/lanes/01"
bl "$A" claim main "$runs/rT" 1
printf '[\n  { "id": "01", "item": "001", "slug": "alpha", "title": "Alpha", "blockedBy": [], "file": "tickets/01-alpha.md" }\n]\n' > "$runs/rT/tickets.json"
out=$(COCKPIT_STORE=$root/nostore sh "$repo/skills/retro/tally.sh" "$runs" --lanes)
check "to the item's area" sh -c 'printf "%s\n" "$1" | grep -q "rT	01	001	ui"' sh "$out"
fixes() { COCKPIT_STORE=$root/nostore sh "$repo/skills/retro/tally.sh" "$runs" | awk -F '\t' '$2 == "rT" { print $8 }'; }
check "a run with no final review has no Fix round" same "$(fixes)" 0
printf 'OUTCOME: PASS\n' > "$runs/rT/final-review.md"
check "a final review that passed is none" same "$(fixes)" 0
: > "$runs/rT/fix.md"
check "a final review that Fix answered is one" same "$(fixes)" 1
printf 'OUTCOME: PASS\n' > "$runs/rT/recheck.md"
check "a re-check that passed adds none, though it set the review's first line to PASS" same "$(fixes)" 1
: > "$runs/rT/fix-again.md"
check "Fix again is one more" same "$(fixes)" 2

# ---------------------------------------------------------------------------------------------
echo "# an existing backlog, unchanged (this repo's own docs/backlog)"
fresh empty
(cd "$W/seed" && cp -R "$repo/docs/backlog" docs/ && git add -A && git commit -q -m "this repo's backlog" && git push -q origin main)
bl "$A" list main
n=$(ls "$repo/docs/backlog" | grep -cE '^[0-9]+-.*[.]md$')
check "list reads every item" same "$(printf '%s\n' "$out" | wc -l | tr -d ' ')" "$n"
check "with their fields" has "$out" "$(printf '008\tdone\tfeature\tworkflows\t007\t2026-12-07\tpicking-an-item-claims-it-on-the-base\tPicking an item claims it on the base')"
ready=$(printf '%s\n' "$out" | awk -F '\t' '$2 == "ready" { print $1; exit }')
f=$(cd "$repo/docs/backlog" && ls "$ready"-*.md)
bl "$A" claim main "$W/runs/rE" "$ready"
check "a claim changes only status and claim" same "$(onbase "docs/backlog/$f" | grep -v '^claim: ' | sed 's/^status: building$/status: ready/')" "$(cat "$repo/docs/backlog/$f")"

# ---------------------------------------------------------------------------------------------
echo "# commits are signed off only where the base's are"
says() { bl "$1" signoff $2; check "$3" same "$out" "$4"; }
work() { echo "$2" > "$1/src/$2.txt" && git -C "$1" add -A && git -C "$1" commit -q -m "$2" $3; }
fresh
says "$A" main "an unsigned base: nothing" ""
git -C "$A" checkout -q -b cockpit/rN
work "$A" mine -s
says "$A" "" "a commit of the run itself doesn't count" ""
git -C "$A" checkout -q main
git -C "$A" commit -q --allow-empty -m "Bump a package" -m "Signed-off-by: dependabot[bot] <support@github.com>" && git -C "$A" push -q origin main
says "$A" main "a bot's sign-off doesn't count" ""
work "$A" signed -s && git -C "$A" push -q origin main
says "$A" main "one signed commit is enough" --signoff
git -C "$A" checkout -q -b cockpit/rS
work "$A" later
says "$A" "" "without a base, the history it is built on" --signoff
says "$A" gone "a base that isn't there falls back to that too" --signoff
git -C "$A" checkout -q main
n=0; while [ $n -lt 49 ]; do n=$((n + 1)); git -C "$A" commit -q --allow-empty -m "Plain $n"; done
git -C "$A" push -q origin main
says "$A" main "the 50th commit back still counts" --signoff
git -C "$A" commit -q --allow-empty -m "Plain 50" && git -C "$A" push -q origin main
says "$A" main "the 51st doesn't" ""

# The commits only the package writes, in every repo of the worlds given: hash, subject, author, sign-offs.
package_commits() {
  for d in "$@"; do for g in "$d/remote.git" "$d/A/.git" "$d/B/.git"; do
    git --git-dir="$g" log --branches --remotes --format='%H%x09%s%x09%an <%ae>%x09%(trailers:key=Signed-off-by,valueonly,separator=%x2C)'
  done; done | awk -F '\t' '($2 ~ /^Backlog: / || $2 ~ /^Merge .*cockpit\//) && !seen[$1]++'
}
# Every world above has an unsigned base, but for the one just made, which runs no operation.
made=$(package_commits "$root"/w\ *)
check "the worlds above made package commits" [ "$(printf '%s\n' "$made" | wc -l)" -gt 20 ]
check "none is signed off" same "$(printf '%s\n' "$made" | awk -F '\t' '$4 != ""')" ""

# Every operation and Merge step that commits, in a project that signs off and in one that doesn't.
for signs in -s ""; do
  kind=${signs:+signed}; kind=${kind:-unsigned}
  fresh
  echo "$kind" > "$W/seed/src/kind.txt" && git -C "$W/seed" add -A && git -C "$W/seed" commit -q $signs -m "How this project commits" && git -C "$W/seed" push -q origin main
  for c in "$A" "$B"; do git -C "$c" pull -q; done
  mkdir -p "$W/d" && mkitem "$W/d/004-pushed.md" 004 pushed ready Pushed && mkitem "$W/d/004-mine.md" 004 mine ready Mine && mkitem "$W/d/005-ours.md" 005 ours ready Ours
  # Numbers taken by the first add make the later ones renumber when they land.
  git -C "$A" checkout -q -b cockpit/r1 && bl "$A" add main "$W/d/004-mine.md"
  git -C "$A" checkout -q -b cockpit/r2 main && bl "$A" add main --run "$W/runs/r2" "$W/d/005-ours.md"
  bl "$B" add main --push "$W/d/004-pushed.md"
  step "$A" idea-2-shipped add-items run cockpit/r2 "$W/runs/r2" || no "$kind: add-items lands" "$out"
  git -C "$A" checkout -q cockpit/r1
  step "$A" idea-2-backlog land run cockpit/r1 "" || no "$kind: Add to backlog lands" "$out"
  bl "$A" claim main "$W/runs/r3" 1 && bl "$A" release main "$W/runs/r3"
  for wf in backlog-2-shipped:2 idea-2-shipped:3; do
    item=${wf#*:} wf=${wf%:*}
    bl "$A" claim main "$W/runs/$wf" "$item"
    git -C "$A" fetch -q && git -C "$A" checkout -q -b "cockpit/lane-$wf" origin/main && work "$A" "$wf"
    git -C "$A" checkout -q -b "cockpit/run-$wf" origin/main
    if step "$A" "$wf" merge run "cockpit/lane-$wf" ""; then ok "$kind: $wf lane Merge"; else no "$kind: $wf lane Merge" "$out"; fi
    if step "$A" "$wf" land run "cockpit/run-$wf" "$W/runs/$wf"; then ok "$kind: $wf Merge"; else no "$kind: $wf Merge" "$out"; fi
  done
  git -C "$A" checkout -q -b cockpit/rBug origin/main && work "$A" fix
  if step "$A" bug-2-shipped land run cockpit/rBug ""; then ok "$kind: bug-2-shipped Merge"; else no "$kind: bug-2-shipped Merge" "$out"; fi
  made=$(package_commits "$W")
  for like in "Backlog: 004" "Backlog: renumber items" "Backlog: claim the items of run" "Backlog: claim 001" "Backlog: release the items" "Backlog: mark 002 done" "Backlog: mark 003 done" \
    "Merge branch 'cockpit/lane-backlog" "Merge branch 'cockpit/lane-idea" "Merge cockpit/r1 into" "Merge cockpit/r2 into" "Merge cockpit/run-backlog" "Merge cockpit/run-idea" "Merge cockpit/rBug into"; do
    check "$kind: made \"$like\"" has "$made" "$like"
  done
  if [ -n "$signs" ]; then check "signed: each has one sign-off, its author's" same "$(printf '%s\n' "$made" | awk -F '\t' '$3 != $4')" ""
  else check "unsigned: none has a sign-off" same "$(printf '%s\n' "$made" | awk -F '\t' '$4 != ""')" ""; fi
done

echo
echo "# $pass passed, $fails failed"
[ "$fails" = 0 ]
