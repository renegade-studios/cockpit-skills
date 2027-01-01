---
name: retro
description: "Reads back over a project's finished Cockpit runs and proposes changes that would make the next ones go better: a check that would have caught a repeated review finding, a line for the agent docs, a backlog item. Changes nothing until the user picks. Use when asked for a retro, what the runs keep getting wrong, or how to make runs cheaper or smoother."
disable-model-invocation: false
---

# Retro

You look back over a project's runs and propose changes to what the agents work in: its checks, its agent docs, its standards and its backlog. You look for **patterns**, the same trouble in several runs; one run's trouble is noise. You change nothing until the user picks.

Every run leaves a folder, `.cockpit/runs/<run id>/` in the project. What each file in it holds is in the package's `docs/contract.md`.

## 1. Pick the runs
Read the newest file in `.cockpit/retros/`, when there is one: the last retro, with the date it covered up to and what the user decided. Take the runs since that date, or the runs the user names ("the last 20", "this week"). With no earlier retro and no word from the user, take the last 30 days.

The user may ask for one part of the project ("the engine work"). An item that is `status: building` is claimed by a run and not done. Backlog items carry an `area:`; settle with the user which areas they mean (`sh tally.sh <runs> --lanes` lists every lane with its item and area), and scope by lane, not by run: a run often builds items from several areas.

## 2. Tally
Run the script beside this skill: `sh tally.sh <project>/.cockpit/runs [<since>] [--area a,b] [--lanes]`. Its header comment explains every column. A line per run gives:

- **rework**: a lane's review sent the ticket back and Implement changed something.
- **stalled**: it was sent back with nothing new to review, which is a lane waiting on the owner, not a defect. Keep the two apart in everything you report.
- **resolve**: a lane's merge conflicted.
- **fix**: Final review sent the branch to Fix (once, in runs since it became a single pass), plus one when the re-check of those fixes sent it to Fix again.
- **gates**, **notes**, **asked**: where the user stepped in (Request changes at a gate, a note to a lane) and where a lane stopped to ask them.
- **failures**: failure gates the user answered, by step (`land:2` is a landing merge that failed twice and was retried).
- **end**: how the run ended, from Cockpit's own record. With no record it is a guess ending in `?`; check those (`picks.txt` against later runs, `git log` on the base).

`--area` counts only the lanes in those areas, and `--lanes` prints a line per lane. Under `--area`, a run that also built other areas shows its tickets as `3/5` and its fix rounds with a `*`: those are shared with lanes outside the scope (step 3 says what to do with them). The last line is the totals.

Tell the user the totals in a few lines ("42 runs, 130 tickets: 61 sent back by review, 30 runs needed a Fix round, 22 merge conflicts") before you read further. Fewer than 5 runs is too few for a pattern: say so, and offer to look at single runs instead.

## 3. Read where the tally points
Search across every run before you open single files: one `grep` or `awk` per kind of file, over all the run folders, covers more runs for less than reading a sample. Pull the section you want (a review's Changes, a build's Left) and count what repeats. Then open files in the most troubled runs, and a few clean ones to know what a clean run looks like. The kinds of file, most telling first:

- **Rounds sent back**: when a review sends work back, Cockpit keeps that round's files in `rounds/<step>-<n>/` (`lanes/*/rounds/review-1/review-code.md`, and in older runs `rounds/final-review-1/final-review-code.md` and `-smell.md`). Their Changes are what cost a round. The same files outside `rounds/` are the last round only.
- `final-review.md`: the one review of the whole branch. Its first line and the `**Now:**` line under it are where the branch stood last, not this review's verdict: that is the Result under its title. Its Changes are what sent it to Fix, its Lane findings say which ticket findings were still **open** after Implement's fix, its Conflicts where a resolution lost a side, and Changed since this review is what Fix did. Below that, the re-check of Fix's commits (also `recheck.md`): a finding it calls **open**, or anything under its Changes, is a fix that didn't hold or broke something, and Changed since the re-check is what went to the user unreviewed.
- `fix.md`, `fix-again.md` and a lane's `build.md` (Review findings, Left): what was done about the findings, and the readings taken where the ticket was silent.
- `lanes/*/resolve.md`: the files that conflicted, and how each was resolved.
- **The user's corrections**, in their words: `gate-*.md` (Request changes at a gate) and `lanes/*/note-N.md` (a note sent to a lane while it ran).
- **Questions put to the user**: `lanes/*/question.md`, and the answer in `gate-decide.md` or the build's Owner decisions.
- `diagnosis.md` (Not the cause, Also noticed), and `spec.md`'s Open questions.
- **Run-wide files in a scoped retro.** Final review and Fix (`final-review.md`, in older runs `final-review-*.md`, `fix.md`, `recheck.md`, `fix-again.md`, `rounds/final-review-N/`) cover the whole branch. In a run where every lane is in scope, they count in full. In a mixed run, take a finding only when its `file:line` is in a file a scoped lane changed (the lane's `build.md` and reviews name them), and report the run's Fix rounds as shared, never as the scope's own.
- Transcripts (`transcript-*.md`) are large: search them for one thing (the repo's test or type-check command and how it exited, a message from the user mid-step) and never read one whole. A bare failed `ls` or `cat` of a file that isn't there yet is not trouble.

## 4. Find the patterns
A pattern is the same trouble in 3 runs or more. One run is enough only when it cost a lot: a bug that shipped, a run that couldn't land, a conflict nobody could resolve. Look for:

- **The same review finding again**: one kind of mistake (an untested error path, a banned call, dead code left behind) that reviews keep sending back.
- **Tickets sent back**: what the reworked tickets share. A thin ticket, a spec that left a decision open, or one area of the code.
- **Lanes that waited on the user**: stalled rounds, and questions asked. What the questions share: a rule in the docs that says "ask" and could say the answer, or a kind of decision the preflight could settle up front.
- **The same files in conflict**: files that several lanes change at once.
- **The user's own corrections**: the same thing asked for at a gate or in a note more than once is a standing preference nobody wrote down.
- **Readings taken where the ticket was silent** (`build.md`, Left): the same question guessed at in several runs.
- **Commands that fail**: a check in the agent docs that is wrong, slow or missing, shown by failed or repeated commands in the transcripts.
- **Looking for things**: steps that spend many turns finding the same file or convention.
- **Runs that ended early or failed on the way**: `NOT_FOUND`, `NONE`, a stopped run, and the tally's `failures` (a landing merge that needed a retry or a fix by hand), and why.
- **Agent docs that do nothing**: lines the runs show agents ignore, or already do without being told, and lines the code has made stale.

## 5. Choose the fix for each
Take the first that fits:

1. **A check**, when the mistake is mechanical (a fixed pattern, a banned call, an import or a file in the wrong place): a lint rule, a type, a test or a hook, so no agent has to remember it. Prefer this over any line of prose.
2. **A standard the reviewer reads** (`CODING_STANDARDS.md` or what the repo uses), when it takes judgement. Reviewers enforce standards; an implementer has the least room to hold them.
3. **A line in the agent docs**, for where things are and how to check a change: a pointer or a command, kept short. A line that would only repeat what the code or a config already says is left out.
4. **A backlog item**, when the fix is work on the code: a hot file to split, a seam to add, a check to build.
5. **A change to a workflow or skill**, when the trouble is how runs go: the `write-workflow` skill makes a local copy to change. When the package itself is wrong for everyone, word it as a note for its author.

A pattern with no fix worth its cost is still worth one line. Leave out anything the last retro proposed and the user declined, unless it has got worse; then say so.

## 6. Show the candidates
At most 7, the costliest pattern first:

```markdown
### 1. <the pattern, in a few words>
**Seen in:** 9 of 42 runs (0d7805, 5a81dd, 784d8a, …): <what happened, with one example quoted>.
**Costs:** <what you can count: rounds sent back for this alone, Fix rounds, conflicts resolved, notes from the user>.
**Proposal:** <the change, and which of the five kinds it is>.
```

Every number comes from files you searched or read, and says which: "cited in 77 review files" is not "77 rounds lost to it". Ask which to take, with the session's question card when it has one (multi-select).

## 7. Do what they picked
- **Agent docs and standards:** show the exact lines, then write them. Commit only when asked, with what `sh <this skill's folder>/../backlog-items/backlog.sh signoff` prints added to `git commit` (`--signoff` when the project signs off its commits, else nothing).
- **Checks and other work on the code:** file each as a backlog item, as the `backlog-add` skill does, with the runs it came from in the item.
- **Workflow or skill changes:** hand over to `write-workflow`, or give the user the note for the package's author.

## 8. Keep the record
Write `.cockpit/retros/<today, YYYY-MM-DD>.md`: the date covered up to, the run ids read, the totals, and each candidate with what the user decided (taken, declined, later) and what was written or filed. The next retro starts from it.
