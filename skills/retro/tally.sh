#!/bin/sh
# Tally a project's Cockpit runs, oldest first, so a retro knows which to read. Reads only.
#
# Usage: tally.sh <runs folder> [since YYYY-MM-DD] [--area a,b] [--lanes]
#   --area a,b   only the lanes whose backlog item has one of these `area:` values
#                (picks.txt -> the item file's front matter -> tickets.json -> lanes/<id>)
#   --lanes      a line per lane instead of a line per run
#
# Counts come from file and folder names and fixed first lines, never from reading prose:
#   - rounds/<step>-<n>/ is a round Cockpit copied when a step sent work back;
#   - Cockpit's own record of the run (~/.cockpit/runs/<id>.json, or $COCKPIT_STORE/<id>.json)
#     gives how it ended and the failure gates the user answered. Without it those two are guesses.
#
# A line per run, tab-separated:
#   date      the day the run folder last changed
#   run       its id
#   kind      bug | idea-shipped | idea-backlog | backlog | other, from the files it holds
#   tickets   lanes counted; "3/5" under --area means 3 of the run's 5 lanes are in the areas
#   rework    times a lane's review sent its ticket back and Implement changed something
#   stalled   times it was sent back with nothing new to review: the review covered no commits, or
#             the same commits as the round before. Usually a lane waiting on the owner, not a defect.
#   resolve   lanes whose merge conflicted (a + marks one the agent couldn't settle)
#   fix       times a review sent the branch to Fix: a round each in older runs, else 1 when
#             final-review.md starts with OUTCOME: CHANGES, and 1 more when the re-check of those
#             fixes sent it to Fix again (fix-again.md). Run-wide: a * means the run also has
#             lanes outside --area, so these rounds are shared with them.
#   gates     gates the user answered with Request changes (spec, items, ship, decide, ...)
#   notes     notes the user sent to a lane while it ran (note-N.md)
#   asked     lanes that stopped to ask the owner (question.md)
#   failures  failure gates answered, by step (land:2 is a landing merge that failed twice)
#   end       the run's state in Cockpit's record (done, stopped, ...). Without the record:
#             landed? or open?, where open? only means the folder has no closing merge.
# The last line is the totals.
#
# A line per lane (--lanes): date, run, lane, item, area, rework, stalled, resolve, notes, asked.

runs= since=1970-01-01 areas= by_lane=
while [ $# -gt 0 ]; do
  case $1 in
    --area) areas=",$2,"; shift ;;
    --area=*) areas=",${1#--area=}," ;;
    --lanes) by_lane=1 ;;
    [0-9][0-9][0-9][0-9]-*) since=$1 ;;
    *) runs=$1 ;;
  esac
  shift
done
[ -n "$runs" ] || { echo 'usage: tally.sh <runs folder> [since YYYY-MM-DD] [--area a,b] [--lanes]' >&2; exit 2; }
runs=${runs%/}
project=$runs/../..
store=${COCKPIT_STORE:-$HOME/.cockpit/runs}

day_of() { date -r "$1" +%F 2>/dev/null || stat -f %Sm -t %F "$1"; }
dirs() { n=0; for d in "$@"; do [ -d "$d" ] && n=$((n + 1)); done; echo "$n"; }
files() { n=0; for f in "$@"; do [ -f "$f" ] && n=$((n + 1)); done; echo "$n"; }

# "01 014" per ticket: its lane id and its backlog item, from tickets.json.
items_of() {
  [ -f "$1/tickets.json" ] || return 0
  tr -d '\n' < "$1/tickets.json" | tr '}' '\n' | awk '
    function val(key,   s) {
      if (!match($0, "\"" key "\" *: *\"[^\"]*\"")) return ""
      s = substr($0, RSTART, RLENGTH); sub(/^[^:]*: *"/, "", s); sub(/"$/, "", s); return s
    }
    { id = val("id"); if (id != "") print id, val("item") }'
}

# The area of a backlog item, from the item file picks.txt names. picks.txt holds the references
# backlog.sh writes, which for the files in docs/backlog/ are the items' repo paths.
area_of() {
  [ -n "$2" ] && [ -f "$1/picks.txt" ] || { echo '?'; return; }
  path=$(grep "/$2-" "$1/picks.txt" | head -n 1)
  a=$(sed -n 's/^area: *//p' "$project/$path" 2>/dev/null | head -n 1)
  echo "${a:-?}"
}

# The commits a review covered, from its "Range: `a..b`" line.
range_of() { [ -f "$1" ] && grep -o 'Range: `[^`]*`' "$1" | head -n 1; }

# A range whose two ends are the same commit: the review had nothing to look at.
empty_range() {
  r=${1#*\`}; r=${r%\`*}
  [ -n "$r" ] && [ "${r%%..*}" = "${r##*..}" ]
}

# Rounds sent back with nothing new to review: the review covered no commits, or the same
# commits as the round before it.
stalled_of() {
  n=1 last= stalled=0
  while [ -d "$1/rounds/review-$n" ]; do
    r=$(range_of "$1/rounds/review-$n/review-code.md")
    if empty_range "$r" || { [ -n "$r" ] && [ "$r" = "$last" ]; }; then stalled=$((stalled + 1)); fi
    last=$r n=$((n + 1))
  done
  echo "$stalled"
}

# From Cockpit's record: the run's state, then the failure gates answered, by step.
record_of() {
  [ -f "$store/$1.json" ] || { echo '- -'; return; }
  tr -d '\n' < "$store/$1.json" | awk '
    { state = "-"
      if (match($0, /"state" *: *"[^"]*"/)) { state = substr($0, RSTART, RLENGTH); sub(/^[^:]*: *"/, "", state); sub(/"$/, "", state) }
      n = split($0, part, /\{ *"gate"/)
      for (i = 2; i <= n; i++) {
        c = substr(part[i], 1, index(part[i], "}"))
        if (c !~ /"kind" *: *"failure"/ || !match(c, /"step" *: *"[^"]*"/)) continue
        s = substr(c, RSTART, RLENGTH); sub(/^[^:]*: *"/, "", s); sub(/"$/, "", s); failed[s]++
      }
      out = ""
      for (s in failed) out = out (out == "" ? "" : ",") s ":" failed[s]
      print state, (out == "" ? "-" : out) }'
}

if [ -n "$by_lane" ]; then
  printf 'date\trun\tlane\titem\tarea\trework\tstalled\tresolve\tnotes\tasked\n'
else
  printf 'date\trun\tkind\ttickets\trework\tstalled\tresolve\tfix\tgates\tnotes\tasked\tfailures\tend\n'
fi

for dir in "$runs"/*/; do
  dir=${dir%/}
  [ -d "$dir" ] || continue
  day=$(day_of "$dir")
  # ISO dates sort as text.
  [ "$(printf '%s\n%s\n' "$since" "$day" | sort | head -n 1)" = "$since" ] || continue
  id=${dir##*/}

  if [ -f "$dir/diagnosis.md" ]; then kind=bug
  elif [ -f "$dir/preflight-notes.md" ] && [ -f "$dir/tickets.json" ]; then kind=idea-shipped
  elif [ -f "$dir/preflight-notes.md" ]; then kind=idea-backlog
  elif [ -f "$dir/picks.txt" ]; then kind=backlog
  else kind=other; fi

  items=$(items_of "$dir")
  all=0 tickets=0 rework=0 stalled=0 resolve=0 notes=0 asked=0 stuck= gates=
  for lane in "$dir"/lanes/*/; do
    lane=${lane%/}
    [ -d "$lane" ] || continue
    all=$((all + 1))
    lid=${lane##*/}
    item= area='?'
    if [ -n "$areas" ] || [ -n "$by_lane" ]; then
      item=$(printf '%s\n' "$items" | awk -v id="$lid" '$1 == id { print $2; exit }')
      area=$(area_of "$dir" "$item")
    fi
    if [ -n "$areas" ]; then
      case $areas in *",$area,"*) ;; *) continue ;; esac
    fi
    tickets=$((tickets + 1))
    sent=$(dirs "$lane"/rounds/review-*/)
    l_stalled=$(stalled_of "$lane")
    l_rework=$((sent - l_stalled))
    l_notes=$(files "$lane"/note-[0-9]*.md)
    l_resolve=0 l_asked=0
    if [ -f "$lane/resolve.md" ]; then
      l_resolve=1
      grep -q "Couldn't resolve" "$lane/resolve.md" && stuck=+
    fi
    [ -f "$lane/question.md" ] && l_asked=1
    for g in "$lane"/gate-*.md; do
      [ -f "$g" ] || continue
      name=${g##*/gate-}
      gates="$gates${gates:+,}${name%.md}"
    done
    rework=$((rework + l_rework)) stalled=$((stalled + l_stalled)) resolve=$((resolve + l_resolve))
    notes=$((notes + l_notes)) asked=$((asked + l_asked))
    [ -n "$by_lane" ] && printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
      "$day" "$id" "$lid" "${item:--}" "$area" "$l_rework" "$l_stalled" "$l_resolve" "$l_notes" "$l_asked"
  done
  [ -n "$by_lane" ] && continue
  # Under --area a run with no lane in the areas is left out.
  [ -n "$areas" ] && [ "$tickets" = 0 ] && continue

  # Bug 2 Shipped has no lanes: its rounds are in the run folder.
  if [ "$all" = 0 ]; then
    sent=$(dirs "$dir"/rounds/review-*/)
    stalled=$(stalled_of "$dir")
    rework=$((sent - stalled))
  fi
  fix=$(dirs "$dir"/rounds/final-review-*/)
  # One final review, never run again, leaves no round: its first line says whether Fix ran for it.
  if [ "$fix" = 0 ] && head -n 1 "$dir/final-review.md" 2>/dev/null | grep -q '^OUTCOME: *CHANGES'; then fix=1; fi
  # The re-check of Fix's commits asked for changes: Fix again ran.
  if [ -f "$dir/fix-again.md" ]; then fix=$((fix + 1)); fi
  shown=$tickets
  if [ -n "$areas" ] && [ "$tickets" != "$all" ]; then shown="$tickets/$all" fix="$fix*"; fi

  for g in "$dir"/gate-*.md; do
    [ -f "$g" ] || continue
    name=${g##*/gate-}
    gates="$gates${gates:+,}${name%.md}"
  done

  set -- $(record_of "$id")
  end=$1 failures=$2
  if [ "$end" = - ]; then
    if [ -f "$dir/land.log" ]; then end='landed?'; else end='open?'; fi
  fi

  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
    "$day" "$id" "$kind" "$shown" "$rework" "$stalled" "$resolve" "$stuck" "$fix" "${gates:--}" "$notes" "$asked" "$failures" "$end"
done | sort | if [ -n "$by_lane" ]; then
  awk -F '\t' '
    { print; lanes++; rework += $6; stalled += $7; resolve += $8; notes += $9; asked += $10 }
    END { printf "total\t\t%d lanes\t\t\t%d\t%d\t%d\t%d\t%d\n", lanes, rework, stalled, resolve, notes, asked }'
else
  awk -F '\t' '
    { print; runs++; tickets += $4; rework += $5; stalled += $6; resolve += $7; fix += $8; notes += $10; asked += $11
      if ($5 > 0) reworked++; if ($7 + 0 > 0) conflicted++; if ($8 + 0 > 0) fixed++
      if ($12 != "-") failed++; if ($13 == "done" || $13 == "landed?") ended++ }
    END { printf "total\t%d runs\t\t%d\t%d in %d runs\t%d\t%d in %d runs\t%d in %d runs\t\t%d\t%d\t%d runs\t%d done\n",
      runs, tickets, rework, reworked, stalled, resolve, conflicted, fix, fixed, notes, asked, failed, ended }'
fi
