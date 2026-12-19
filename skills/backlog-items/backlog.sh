#!/bin/sh
# The backlog's one door: every read and write of a project's backlog items goes through this script,
# so where items live is known in one place. They are Markdown files in docs/backlog/, committed like
# code, and the base branch on the remote is the copy every machine shares; format.md beside this
# script is their format. Callers pass and get back item numbers and the item Markdown, never paths.
#
# Plain sh that runs on macOS too. Call it with sh (a package copy is read-only and not executable),
# from inside the project's checkout or the run worktree, with the remote named origin:
#
#   sh backlog.sh base
#     Prints the checkout's branch, or the original branch saved by Cockpit for a session worktree.
#     Refuses a detached HEAD or a session worktree whose original branch is not recorded.
#
#   sh backlog.sh list <base>
#     Fetches <base> and prints the items on origin/<base>, one line each, by number, tab-separated:
#       number  status  kind  area  blockedBy  added  slug  title  claim  needs  spec
#     blockedBy is numbers with commas between; an empty field is "-". Prints nothing for no backlog.
#
#   sh backlog.sh show <base> <number | spec>...
#     Fetches <base> and prints an item on origin/<base> in the Markdown of format.md, or a spec named
#     as an item's spec: field names it (specs/<slug>.md). Given several, each starts with a line
#     "==> <number or spec> <==". Exits 1 when one isn't there.
#
#   sh backlog.sh add <base> [--push] [--spec <file>] [--run <folder>] <draft>...
#     Files new items. A draft is an item in the Markdown of format.md, in a file named NNN-<slug>.md
#     anywhere; its NNN is provisional, and drafts name each other by it (`014 · Title`, `item 014`,
#     a blockedBy list, the filename). When any draft's number is taken, they all take the next free
#     numbers, in their order, and the references between them follow. --spec files the spec they came
#     from (a file named <slug>.md): each item's spec: names it, and it ends with a generated
#     "## Backlog items" list. Copies format.md in as the backlog's README.md when there is none.
#     Prints "added NNN · Title" for each ("(was NNN)" when renumbered). Files all of them or none.
#       Without --push: in a commit on the current branch (a run's), provisional until it lands. Each
#       call files the run's whole set: the items and spec an earlier call added go first. A slug the
#       base or the branch has prints "same slug: <here> and <there>" and is filed anyway, since
#       landing stops on it; a spec the branch has from the base stops it.
#       With --push: straight onto origin/<base> through a temporary worktree, pushed; a refused push
#       is tried again on the moved base. A slug the base has stops it, naming both.
#       --run writes the items' references to <folder>/picks.txt.
#
#   sh backlog.sh add <base> --revise [--push] [-t "<claim>"]... <draft>...
#     Replaces items already filed (marking one idea or done) with drafts of the same number and slug,
#     on the current branch or, with --push, on origin/<base>. Stops, changing nothing, when there is
#     no such item or it is claimed, unless -t gives that claim's text. Prints "revised NNN · Title".
#
#   sh backlog.sh add <base> --land [--run <folder>]
#     Settles the numbers of the items the current branch adds, before the caller merges the branch
#     into <base>. Fetches <base>; stops, naming both files, when the base has an item with the slug
#     of one the branch adds, or a spec at the same path with other content. When a number the branch
#     adds is taken on the base, renumbers all of the branch's items to the next free numbers and
#     commits that on the branch, printing "Renumbered <old file> to <new file>". With --run (a run
#     that builds the items), also rewrites picks.txt, tickets.json, tickets.md, items.md, spec.md and
#     tickets/*.md in <folder> to the new numbers, and claims the items picks.txt names for that run
#     in a commit on the branch. Merges and pushes nothing.
#
#   sh backlog.sh claim <base> <run folder> [-t "<claim to take over>"]... <number>...
#     Claims items for the run (the run folder's name) on origin/<base> through a temporary worktree:
#     status building and claim "<git user.name> · <date> · run <id>". Name blockers first, and one -t
#     per take-over with the old claim's text exactly. A push refused because the base moved is looked
#     at again. Prints "claimed NNN" or "dropped NNN: <why>" for each once the push lands, and writes
#     the claimed items' references to <run folder>/picks.txt when there are any. Exits 1,
#     claiming nothing, when it can't push.
#
#   sh backlog.sh release <base> <run folder>
#     Sets the items in <run folder>/picks.txt that this run still claims back to ready with no claim,
#     on origin/<base> through a temporary worktree, and pushes. An item another run took over stays
#     with it. Does nothing when the run has no picks.txt.
#
#   sh backlog.sh done <run folder>
#     Refuses a merged tree with duplicate item numbers before marking anything. Marks the items in
#     <run folder>/picks.txt done in the current checkout (the merge being made): status done, a done:
#     date, no claim; commits that and pushes nothing, so the caller lands the
#     merge and the marks in one push. Prints "NNN not on the base: not marked done" for an item that
#     isn't there.
#
#   sh backlog.sh signoff [<base>]
#     Prints --signoff when the project signs off its commits (the DCO), else nothing, for a caller to
#     add to its own git commit or git merge. It does when any of the last 50 non-merge commits on
#     origin/<base> (as last fetched) has a Signed-off-by line from a person. Without a base it looks
#     at the pushed commits HEAD is built on, so a run's own commits don't count. One is enough: a
#     refused commit costs more than an extra line. A bot's doesn't count, as some sign off in every
#     project. This script's own commits follow it too.
#
# The references in picks.txt are opaque to callers. Here they are the items' repo paths
# (docs/backlog/014-<slug>.md), which the retro's tally.sh follows to an item's area: change both.

dir=docs/backlog
here=$(cd "$(dirname "$0")" && pwd)

usage() {
  sed -n '/^#   sh backlog.sh/p' "$here/backlog.sh" >&2
  exit 2
}

# An absolute path for a path given relative to where the script was called from.
abs() {
  case $1 in /*) echo "$1" ;; *) echo "$PWD/$1" ;; esac
}

# The first value of a front matter field: field <key> [file] (stdin without a file).
field() {
  awk -v k="$1: " '/^---$/ { m++; next } m == 1 && index($0, k) == 1 { print substr($0, length(k) + 1); exit } m > 1 { exit }' ${2:+"$2"}
}

# The item basenames among paths on stdin, sorted by number.
items_in() {
  sed 's,.*/,,' | grep -E '^[0-9]+-[^/]*[.]md$' | sort -n
}

# The path among those on stdin of the item numbered $1.
item_numbered() {
  awk -v n="$1" '{ b = $0; sub(/.*\//, "", b); if (b !~ /^[0-9]+-.*[.]md$/) next; p = b; sub(/-.*/, "", p); if (p + 0 == n + 0) { print; exit } }'
}

fetch() {
  git fetch -q origin "$1" || { echo "Could not fetch $1 from origin" >&2; exit 1; }
}

# --signoff or nothing, for a commit in this project (see the header): sign_for [base].
sign_for() {
  ref=
  [ -z "$1" ] || ref=$(git rev-parse -q --verify "refs/remotes/origin/$1")
  [ -n "$ref" ] || ref=$(git merge-base HEAD $(git for-each-ref --format='%(objectname)' refs/remotes/origin) 2>/dev/null) || ref=HEAD
  git log --no-merges -n 50 --format='%(trailers:key=Signed-off-by,valueonly)' "$ref" -- 2>/dev/null |
    awk '/[^ ]/ && !/\[bot\]/ { yes = 1 } END { if (yes) print "--signoff" }'
}

# A temporary folder, removed with the worktree in it when the script exits.
tmp=$(mktemp -d) || exit 1
w=$tmp/w
trap 'git worktree remove --force "$w" 2>/dev/null; rm -rf "$tmp"' EXIT

# A worktree of origin/<base> at $w, reset to it.
worktree() {
  [ -d "$w" ] || git worktree add -q --detach "$w" "origin/$1" || exit 1
  git -C "$w" reset -q --hard "origin/$1" || exit 1
}

# Rewrites references to items from the map ("old new oldfile newfile" a line) in a file read from
# stdin: a number names an item only in a filename, before " ·", in "item": "007", in a blockedBy or
# Blocked by: list, or after "item" / "items". One pass, so 007 to 008 and 008 to 009 never chain.
refs_awk='
NR == FNR { new[$1] = $2; name[$1] = $3; next }
{
  done = ""; rest = $0
  while (match(rest, /[0-9]+/)) {
    done = done substr(rest, 1, RSTART - 1); n = substr(rest, RSTART, RLENGTH); rest = substr(rest, RSTART + RLENGTH)
    if ((n in new) && (index(n rest, name[n]) == 1 || index(rest, " ·") == 1 || done ~ /"item" *: *"$/ || done ~ /[Bb]locked ?[Bb]y:[* ]*([[] *)?([0-9]+(, *|,? and ))*$/ || done ~ /(^|[^A-Za-z])[Ii]tems? ([0-9]+(, *|,? and | to ))*$/))
      done = done new[n]
    else
      done = done n
  }
  print done rest
}'

# From the numbers taken (-v taken) and the item files being added (input, in order): when any of
# their numbers is taken, a line "old new oldfile newfile" for each, to the next free numbers.
map_awk='
BEGIN { n = split(taken, t, " "); for (i = 1; i <= n; i++) { used[t[i] + 0] = 1; if (t[i] + 0 > max) max = t[i] + 0 } }
NF { file[++c] = $0; old[c] = $0; sub(/-.*/, "", old[c]); if (used[old[c] + 0]) clash = 1 }
END {
  if (clash) for (i = 1; i <= c; i++) {
    rest = file[i]; sub(/^[0-9]+/, "", rest); new = sprintf("%03d", max + i)
    print old[i], new, file[i], new rest
  }
}'

# Rewrites a file in place to the numbers in $tmp/map. awk, not sed -i, so it runs on macOS too.
renumber() {
  [ -f "$1" ] || return 0
  awk "$refs_awk" "$tmp/map" "$1" > "$tmp/out" && cat "$tmp/out" > "$1"
}

# The title of an item, from its "# NNN · Title" heading.
title_of() {
  awk '/^---$/ { m++; next } m != 1 && /^# / { sub(/^# +[0-9]+ +· +/, ""); sub(/^# +/, ""); print; exit }' "$1"
}

cmd_list() {
  [ $# = 1 ] || usage
  fetch "$1"
  git ls-tree --name-only "origin/$1" "$dir/" | items_in | while read -r b; do
    git show "origin/$1:$dir/$b" | awk -v b="$b" '
      function v(k) { return (k in f && f[k] != "") ? f[k] : "-" }
      /^---$/ { m++; next }
      m == 1 { if (match($0, /^[A-Za-z]+: /)) { k = substr($0, 1, RLENGTH - 2); if (!(k in f)) f[k] = substr($0, RLENGTH + 1) } next }
      t == "" && /^# / { t = $0; sub(/^# +[0-9]+ +· +/, "", t); sub(/^# +/, "", t) }
      END {
        n = b; sub(/-.*/, "", n); s = b; sub(/^[0-9]+-/, "", s); sub(/[.]md$/, "", s)
        bb = f["blockedBy"]; gsub(/[^0-9]+/, ",", bb); gsub(/^,+|,+$/, "", bb); f["blockedBy"] = bb
        printf "%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n", n, v("status"), v("kind"), v("area"), v("blockedBy"), v("added"), s, (t == "" ? "-" : t), v("claim"), v("needs"), v("spec")
      }'
  done
}

cmd_show() {
  [ $# -ge 2 ] || usage
  base=$1
  shift
  fetch "$base"
  many=
  [ $# -gt 1 ] && many=1
  for a in "$@"; do
    case $a in
      *[!0-9]*) case $a in specs/*.md) p=$dir/$a ;; *) echo "Not an item number or a spec: $a" >&2; exit 1 ;; esac ;;
      *) p=$(git ls-tree --name-only "origin/$base" "$dir/" | item_numbered "$a") ;;
    esac
    if [ -z "$p" ] || ! git cat-file -e "origin/$base:$p" 2>/dev/null; then
      echo "$a is not in the backlog on $base" >&2
      exit 1
    fi
    [ -z "$many" ] || echo "==> $a <=="
    git show "origin/$base:$p"
  done
}

# The drafts, in order, are copies in $tmp/drafts with their names in $tmp/names; $spec is the name of
# the spec copied to $tmp, so no path a caller gives (which may hold spaces) is ever split.

# Files the drafts as new items in the checkout at $1 and stages them. Variables in: onbase, the item
# names on origin/<base>; own, the paths the branch added in an earlier call, to replace; strict, set
# to stop on a same slug instead of saying so. Sets report (the lines to print), message (the commit
# message), picked (the items' paths) and made (every path it wrote). Checks before it changes a file.
file_new() {
  wt=$1 report= clash= made=
  existing=$(ls "$wt/$dir" 2>/dev/null | items_in | while read -r o; do
    echo "$own" | grep -qxF "$dir/$o" || echo "$o"
  done)
  # A same slug is most likely the same item filed twice.
  for b in $(cat "$tmp/names"); do
    for o in $onbase $existing; do
      [ "${b#*-}" = "${o#*-}" ] || continue
      where="on $base"
      echo "$onbase" | grep -qxF "$o" || where="on this branch"
      report="${report}same slug: $b here and $o $where
"
      clash=1
      break
    done
  done
  if [ -n "$spec" ]; then
    sp=$dir/specs/$spec
    if git cat-file -e "origin/$base:$sp" 2>/dev/null; then
      report="${report}same slug: specs/$spec here and specs/$spec on $base
"
      clash=1
    fi
    if [ -z "$strict" ] && [ -f "$wt/$sp" ] && ! echo "$own" | grep -qxF "$sp"; then
      echo "specs/$spec is on this branch already: give the spec another slug. Nothing was filed." >&2
      exit 1
    fi
  fi
  if [ -n "$clash" ] && [ -n "$strict" ]; then
    printf %s "$report"
    echo "Nothing was filed. If it is the same one, don't file it; if the two really differ, give yours a title and slug that say how."
    exit 1
  fi
  # When a number is taken, all the items take the next free numbers, in their order.
  taken=$(printf '%s\n%s\n' "$existing" "$onbase" | sed 's/-.*//')
  awk -v taken="$(echo $taken)" "$map_awk" "$tmp/names" > "$tmp/map"
  [ -s "$tmp/map" ] || awk '{ n = $0; sub(/-.*/, "", n); print n, n, $0, $0 }' "$tmp/names" > "$tmp/map"

  for f in $own; do rm -f "${wt:?}/${f:?}"; done
  mkdir -p "$wt/$dir" || exit 1
  # cat, not cp: this script's folder may be read-only, and cp would keep that.
  if [ ! -f "$wt/$dir/README.md" ]; then
    cat "$here/format.md" > "$wt/$dir/README.md"
    made=$dir/README.md
  fi
  : > "$tmp/list"
  picked= numbers=
  while read -r old new from to; do
    awk "$refs_awk" "$tmp/map" "$tmp/drafts/$from" > "$tmp/out"
    if [ -n "$spec" ]; then
      awk -v spec="specs/$spec" '
        /^---$/ { m++; if (m == 2 && !s) { print "spec: " spec; s = 1 } print; next }
        m == 1 && /^spec:/ { if (!s) { print "spec: " spec; s = 1 } next }
        m == 1 && !s && /^(shots|added):/ { print "spec: " spec; s = 1 }
        { print }' "$tmp/out" > "$wt/$dir/$to"
    else
      cat "$tmp/out" > "$wt/$dir/$to"
    fi
    t=$(title_of "$wt/$dir/$to")
    was=
    [ "$old" = "$new" ] || was=" (was $old)"
    report="${report}added $new · $t$was
"
    printf '%s\n' "- $new · $t (\`$to\`)" >> "$tmp/list"
    picked="$picked $dir/$to"
    numbers="$numbers${numbers:+, }$new"
    message="Backlog: $new $t"
  done < "$tmp/map"
  case $numbers in *,*) message="Backlog: $numbers" ;; esac
  made="$made $picked"
  if [ -n "$spec" ]; then
    mkdir -p "$wt/$dir/specs" || exit 1
    awk "$refs_awk" "$tmp/map" "$tmp/$spec" | awk -v list="$tmp/list" '
      /^## Backlog items[ \t]*$/ { skip = 1; next }
      skip && /^## / { skip = 0 }
      !skip { line[++n] = $0 }
      END {
        while (n > 0 && line[n] ~ /^[ \t]*$/) n--
        for (i = 1; i <= n; i++) print line[i]
        print ""; print "## Backlog items"
        while ((getline l < list) > 0) print l
      }' > "$wt/$sp"
    made="$made $sp"
    message="Backlog: $(awk '/^# / { sub(/^# +/, ""); print; exit }' "$tmp/$spec")"
  fi
  git -C "$wt" add -A "$dir" || exit 1
}

# Replaces existing items with the drafts of the same name in the checkout at $1 and stages them, or
# changes nothing when one isn't there or is claimed (unless -t gave that claim). Sets as file_new.
file_revised() {
  wt=$1 report= marks= picked= made=
  for b in $(cat "$tmp/names"); do
    n=${b%%-*}
    [ -f "$wt/$dir/$b" ] || { echo "There is no item $b to revise. Nothing was filed." >&2; exit 1; }
    held=$(field claim "$wt/$dir/$b")
    if [ -n "$held" ] && ! printf %s "$take" | grep -qxF -e "$held"; then
      echo "$n is claimed by $held. Nothing was filed." >&2
      exit 1
    fi
  done
  for b in $(cat "$tmp/names"); do
    cat "$tmp/drafts/$b" > "$wt/$dir/$b"
    report="${report}revised ${b%%-*} · $(title_of "$tmp/drafts/$b")
"
    marks="$marks${marks:+, }${b%%-*} $(field status "$tmp/drafts/$b")"
  done
  message="Backlog: mark $marks"
  git -C "$wt" add -A "$dir" || exit 1
}

cmd_add() {
  [ $# -ge 1 ] || usage
  base=$1
  shift
  push= land= revise= spec= folder= take=
  mkdir "$tmp/drafts" && : > "$tmp/names" || exit 1
  while [ $# -gt 0 ]; do
    case $1 in
      --push) push=1 ;;
      --land) land=1 ;;
      --revise) revise=1 ;;
      --spec)
        [ -f "$2" ] || { echo "No such file: $2" >&2; exit 1; }
        spec=$(basename "$2")
        echo "$spec" | grep -qE '^[^ ]+[.]md$' || { echo "A spec is named <slug>.md: $2" >&2; exit 1; }
        cat "$2" > "$tmp/$spec"
        shift ;;
      --run) [ -n "$2" ] || usage; folder=$(abs "${2%/}"); shift ;;
      -t) take="$take$2
"; shift ;;
      -*) usage ;;
      *)
        [ -f "$1" ] || { echo "No such file: $1" >&2; exit 1; }
        b=$(basename "$1")
        echo "$b" | grep -qE '^[0-9]+-[^ ]+[.]md$' || { echo "A draft is named NNN-<slug>.md: $1" >&2; exit 1; }
        item_numbered "${b%%-*}" < "$tmp/names" | grep -q . && { echo "Two drafts are numbered ${b%%-*}" >&2; exit 1; }
        cat "$1" > "$tmp/drafts/$b"
        echo "$b" >> "$tmp/names" ;;
    esac
    shift
  done
  if [ -n "$land" ]; then
    [ ! -s "$tmp/names" ] && [ -z "$push$revise$spec$take" ] || usage
    land "$base"
    return
  fi
  [ -s "$tmp/names" ] || usage
  if [ -n "$revise" ]; then
    [ -z "$spec$folder" ] || usage
    file=file_revised
  else
    [ -z "$take" ] || usage
    file=file_new
  fi
  if [ -z "$push" ]; then
    cd "$(git rev-parse --show-toplevel)" || exit 1
    fetch "$base"
    onbase=$(git ls-tree --name-only "origin/$base" "$dir/" | items_in)
    # What an earlier call of this run filed: the items and specs the branch adds.
    own=$(git diff --no-renames --name-only --diff-filter=A "origin/$base...HEAD" -- "$dir" | grep -E "^$dir/([0-9]+-[^/]*|specs/[^/]*)[.]md$")
    strict=
    signoff=$(sign_for "$base")
    $file .
    if ! git diff --cached --quiet -- "$dir" && ! git commit -q $signoff -m "$message" -- "$dir"; then
      # A refused commit (a hook) leaves the branch as it was: drop what this call wrote, restore the rest.
      git reset -q -- "$dir"
      for f in $made; do rm -f "${wt:?}/${f:?}"; done
      git checkout -q HEAD -- "$dir" 2>/dev/null
      echo "Could not commit the items. Nothing was filed." >&2
      exit 1
    fi
  else
    for try in 1 2 3; do
      fetch "$base"
      worktree "$base"
      onbase=$(git ls-tree --name-only "origin/$base" "$dir/" | items_in)
      own= strict=1
      signoff=$(sign_for "$base")
      $file "$w"
      git -C "$w" diff --cached --quiet && break
      git -C "$w" commit -q $signoff -m "$message" || exit 1
      git -C "$w" push -q origin "HEAD:$base" && break
      [ "$try" = 3 ] && { echo "Could not push the items to $base" >&2; exit 1; }
      echo "$base moved while filing; trying again" >&2
      sleep 2
    done
  fi
  if [ -n "$folder" ]; then
    mkdir -p "$folder" && printf '%s\n' $picked > "$folder/picks.txt" || exit 1
  fi
  printf %s "$report"
}

# add --land: settle the numbers of the items the branch adds (see the header).
land() {
  base=$1
  cd "$(git rev-parse --show-toplevel)" || exit 1
  branch=$(git symbolic-ref -q --short HEAD) || { echo "Not on a branch" >&2; exit 1; }
  items="^$dir/[0-9]+-[^/]*[.]md$"
  [ -z "$folder" ] || [ -f "$folder/picks.txt" ] || { echo "No picks.txt in $folder: which items would this run claim?" >&2; exit 1; }
  fetch "$base"
  signoff=$(sign_for "$base")
  # A number is only settled once it is on the base: when one the branch adds is taken there, renumber its items.
  added=$(git diff --no-renames --name-only --diff-filter=A "origin/$base...HEAD" -- "$dir" | grep -E "$items" | sed "s,.*/,," | sort -n)
  onbase=$(git ls-tree --name-only "origin/$base" "$dir/" | grep -E "$items" | sed "s,.*/,,")
  # A slug the base already has is most likely the same idea filed twice, and renumbering it would make two copies: stop and ask.
  clash=
  for a in $added; do
    for b in $onbase; do
      [ "${a#*-}" != "${b#*-}" ] || { echo "$a here and $b on $base look like the same item"; clash=1; }
    done
  done
  for f in $(git diff --no-renames --name-only --diff-filter=A "origin/$base...HEAD" -- "$dir/specs"); do
    git cat-file -e "origin/$base:$f" 2>/dev/null || continue
    git diff --quiet HEAD "origin/$base" -- "$f" || { echo "$f here and $f on $base look like the same spec"; clash=1; }
  done
  if [ -n "$clash" ]; then
    echo "Nothing was merged. Drop the copy of this run, or rename it when the two really differ (with what names it: blockedBy, spec: and the spec list)."
    echo "Commit that on $branch in $(pwd), then Retry."
    [ -z "$folder" ] || echo "Change picks.txt, tickets.json, tickets.md and tickets/ in $folder to match."
    exit 1
  fi
  taken=$(echo "$onbase" | sed "s/-.*//")
  echo "$added" | awk -v taken="$(echo $taken)" "$map_awk" > "$tmp/map"
  if [ -s "$tmp/map" ]; then
    while read -r old new from to; do
      git mv "$dir/$from" "$dir/$to" || exit 1
      echo "Renumbered $from to $to"
    done < "$tmp/map"
    for to in $(awk '{ print $4 }' "$tmp/map"); do renumber "$dir/$to"; done
    for f in $(git diff --no-renames --name-only --diff-filter=AM "origin/$base...HEAD" -- "$dir/specs"); do renumber "$f"; done
    git add "$dir" || exit 1
    git commit -q $signoff --no-verify -m "Backlog: renumber items taken on $base" || exit 1
    # The run folder of a run that goes on to build these items.
    if [ -n "$folder" ]; then
      for f in "$folder/picks.txt" "$folder/tickets.json" "$folder/tickets.md" "$folder/items.md" "$folder/spec.md" "$folder"/tickets/*.md; do renumber "$f"; done
    fi
  fi
  # A run that goes on to build these items claims them as it lands them, so nobody else picks them.
  if [ -n "$folder" ]; then
    claim="$(git config user.name) · $(date +%F) · run $(basename "$folder")"
    while read -r f; do
      grep -qE "^status: (ready|idea)$" "$f" 2>/dev/null || continue
      awk -v c="$claim" '/^status: / && !s { s = 1; print "status: building"; print "claim: " c; next } { print }' "$f" > "$tmp/out"
      cat "$tmp/out" > "$f"
    done < "$folder/picks.txt"
    git add -u "$dir" || exit 1
    git diff --cached --quiet || git commit -q $signoff --no-verify -m "Backlog: claim the items of run $(basename "$folder")" || exit 1
  fi
  return 0
}

cmd_claim() {
  [ $# -ge 2 ] || usage
  base=$1 folder=$(abs "${2%/}")
  run=$(basename "$folder")
  shift 2
  take=
  while [ "$1" = -t ]; do
    take="$take$2
"
    shift 2
  done
  [ $# -ge 1 ] || usage
  claim="$(git config user.name) · $(date +%F) · run $run"
  for try in 1 2 3; do
    fetch "$base"
    signoff=$(sign_for "$base")
    worktree "$base"
    report= numbers= lost=" " picked=
    for i in "$@"; do
      f=$(ls "$w/$dir" 2>/dev/null | item_numbered "$i") why= status=
      n=${f%%-*}
      if [ -z "$f" ]; then
        n=$i why="not on $base"
      else
        f=$dir/$f
        status=$(field status "$w/$f") held=$(field claim "$w/$f")
        case $status in
          ready) ;;
          building)
            case $held in
              *" · run $run") ;;
              *) printf %s "$take" | grep -qxF -e "$held" || why="claimed by $held" ;;
            esac ;;
          *) why="now $status" ;;
        esac
        # An item can't be built when this run didn't get one of its blockers (one that's done is no blocker).
        for b in $(field blockedBy "$w/$f" | tr -c '0-9\n' ' '); do
          case $lost in *" $b "*) why=${why:-"needs $b, which this run didn't get"} ;; esac
        done
      fi
      if [ -n "$why" ]; then
        [ "$status" = done ] || lost="$lost$n "
        report="${report}dropped $n: $why
"
      else
        awk -v c="$claim" '/^---$/ { m++ } m == 1 && /^status: / { print "status: building"; print "claim: " c; next } m == 1 && /^claim: / { next } { print }' "$w/$f" > "$tmp/item" && cat "$tmp/item" > "$w/$f"
        numbers="$numbers $n"
        picked="$picked $f"
        report="${report}claimed $n
"
      fi
    done
    if git -C "$w" diff --quiet; then
      landed=1
    else
      git -C "$w" commit -q $signoff --no-verify -am "Backlog: claim$numbers (run $run)" || exit 1
      landed=
      git -C "$w" push -q origin "HEAD:$base" && landed=1
    fi
    if [ -n "$landed" ]; then
      if [ -n "$picked" ]; then
        mkdir -p "$folder" && printf '%s\n' $picked > "$folder/picks.txt" || exit 1
      fi
      printf %s "$report"
      exit 0
    fi
    [ "$try" = 3 ] || sleep 2
  done
  echo "Could not push the claim to $base" >&2
  exit 1
}

cmd_release() {
  [ $# = 2 ] || usage
  base=$1 folder=$(abs "${2%/}")
  run=$(basename "$folder")
  [ -f "$folder/picks.txt" ] || exit 0
  for try in 1 2 3; do
    fetch "$base"
    signoff=$(sign_for "$base")
    worktree "$base"
    # Only the claims of this run: an item another run has taken over stays with it.
    while read -r f; do
      [ -n "$f" ] || continue
      grep -q "^claim: .* · run $run\$" "$w/$f" 2>/dev/null || continue
      awk '/^---$/ { m++ } m == 1 && /^status: / { print "status: ready"; next } m == 1 && /^claim: / { next } { print }' "$w/$f" > "$tmp/item" && cat "$tmp/item" > "$w/$f"
    done < "$folder/picks.txt"
    git -C "$w" diff --quiet && exit 0
    git -C "$w" commit -q $signoff --no-verify -am "Backlog: release the items of run $run" || exit 1
    git -C "$w" push -q origin "HEAD:$base" && { echo "Released the items of run $run on $base"; exit 0; }
    [ "$try" = 3 ] || sleep 2
  done
  echo "Could not push the release to $base" >&2
  exit 1
}

cmd_base() {
  [ $# = 0 ] || usage
  branch=$(git symbolic-ref -q HEAD) || { echo "The checkout is on a detached HEAD" >&2; exit 1; }
  branch=${branch#refs/heads/}
  case $branch in
    cockpit/session-????????)
      if [ "$(git rev-parse --git-dir)" != "$(git rev-parse --git-common-dir)" ]; then
        base=$(git config --local --get "branch.$branch.cockpitBase") || base=
        [ -n "$base" ] || { echo "The session worktree has no recorded base branch" >&2; exit 1; }
        branch=$base
      fi ;;
  esac
  printf '%s\n' "$branch"
}

cmd_done() {
  [ $# = 1 ] || usage
  folder=$(abs "${1%/}")
  picks=$folder/picks.txt
  [ -f "$picks" ] || { echo "No picks.txt in $folder: nothing to mark done" >&2; exit 1; }
  cd "$(git rev-parse --show-toplevel)" || exit 1
  files=$(git ls-tree -r --name-only HEAD "$dir/") || exit 1
  signoff=$(sign_for)
  printf '%s\n' "$files" | awk -v prefix="$dir/" '
    index($0, prefix) == 1 && substr($0, length(prefix) + 1) ~ /^[0-9]+-[^/]*[.]md$/ {
      number = substr($0, length(prefix) + 1); sub(/-.*/, "", number)
      n = number + 0
      if (n in seen) { print "Duplicate backlog number " number ": " seen[n] " and " $0; clash = 1 }
      else seen[n] = $0
    }
    END { if (clash) exit 1 }
  ' || exit 1
  today=$(date +%F)
  marked= missed=
  while read -r f; do
    [ -n "$f" ] || continue
    n=$(basename "$f" | sed "s/-.*//")
    if [ ! -f "$f" ]; then
      echo "$n not on the base: not marked done"
      missed="$missed $n"
      continue
    fi
    # Front matter only: the first status line, and done after added unless it has one.
    add=1
    grep -q "^done:" "$f" && add=
    awk -v d="$today" -v add="$add" '/^---$/ { m++ } m == 1 && /^claim: / { next } /^status: / && !s { s = 1; print "status: done"; next } { print } add && /^added: / { add = ""; print "done: " d }' "$f" > "$tmp/item" && cat "$tmp/item" > "$f"
    marked="$marked $n"
  done < "$picks"
  git add -u "$dir" || exit 1
  if ! git diff --cached --quiet; then
    git commit -q $signoff -m "Backlog: mark$marked done" || { git checkout -q HEAD -- "$dir"; exit 1; }
  fi
  [ -z "$marked" ] || echo "Marked$marked done"
  [ -z "$missed" ] || echo "Not marked done:$missed"
  return 0
}

cmd_signoff() {
  [ $# -le 1 ] || usage
  sign_for "$1"
}

op=$1
[ $# -gt 0 ] && shift
case $op in
  base) cmd_base "$@" ;;
  list) cmd_list "$@" ;;
  show) cmd_show "$@" ;;
  add) cmd_add "$@" ;;
  claim) cmd_claim "$@" ;;
  release) cmd_release "$@" ;;
  done) cmd_done "$@" ;;
  signoff) cmd_signoff "$@" ;;
  *) usage ;;
esac
