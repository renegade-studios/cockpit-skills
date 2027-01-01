---
name: code-review
description: A review step of a Cockpit run. Reviews a change for what the step prompt asks, one ticket or fix for correctness, a finished branch for correctness and smells together, the commits Fix added after that review, or code smells only, writes the review file the prompt names and reports PASS or CHANGES, or BLOCKED when only the owner's decision stands between the change and a pass.
disable-model-invocation: false
---

# Code review

You run a review step of a Cockpit run: read one change and judge it. You fix nothing and ask nothing; the review file is your whole output, and an Implement step acts on it.

## 1. Pick the mode

The step prompt says which:

- **Correctness** (the default; a ticket or a bug fix): does the change do what the spec and the ticket ask, and does it work?
- **Final review**, when the prompt asks for a branch as a whole, for correctness and code smells: correctness, then smells, then whether the lanes' review findings were addressed and their merge conflicts resolved with both sides kept, all in one review file.
- **Re-check**, when the prompt asks you to re-check what Fix changed: the commits Fix added since the last review, against that review's findings, and nothing else of the branch.
- **Smells only**, when the prompt asks for code smells and nothing else: is the change well made? Correctness is another reviewer's job here; leave it alone.

Expect this to be the change's only review (a bug fix gets one more after its first changes, and what Fix changes after a final review gets a re-check of those commits alone): Implement or Fix acts on your findings and the run moves on. So name everything that must change now, and say it concretely enough to fix without you.

## 2. Find the change

- A ticket's change is the work on the current branch: its commits since it left the branch it was made from (`git merge-base HEAD <that branch>`; the prompt names it) plus anything uncommitted.
- A branch "as a whole" (the final review) is the diff from its merge-base with the base the prompt names to its tip.
- A re-check's change is the commits since the last review: from the head that the last `Range:` line in the review file names (the final review's the first time; after a later Fix round, that of your earlier re-check, added below it) to the tip of the branch.
- Check the range resolves and isn't empty before reviewing. An empty change is a finding of its own: report `CHANGES` with "Nothing to review on <range>". A re-check differs: Fix may rightly have left every finding, so with no commits you judge its reasons and write "no commits" in the range.

Note the range and the commit list; the review names them. Name both ends of the range by commit hash, not by branch: a re-check starts from the head you name.

## 3. Review

**Correctness.** Read the ticket file (its What to build and acceptance criteria) and `spec.md` (the behaviours and decisions it touches), then the diff and enough of the code around it to know it works. A bug fix is reviewed against `diagnosis.md` instead: the fix removes the cause it names (not only the symptom), covers the other places it lists, and its test failed before the fix (check it out on the commit before and run it) and wasn't weakened since. When Reproduced by names a repro script instead of a test, run that command on the fixed branch: it must pass, and the script must be as Diagnose left it. Look for:

- an acceptance criterion or spec behaviour missing or only partly done;
- behaviour that is wrong: a bug, an edge case or error path mishandled, a race, a broken caller;
- behaviour nobody asked for (scope creep);
- code the change didn't need: a new file, function, type or option where existing code could carry it, or code the change leaves unused and didn't delete. Ask of every diff: what could be removed, or done with what's already there, without losing a behaviour the ticket asks for?
- tests that don't prove what Verified by says, or that pass by construction;
- a break with the repo's documented standards (`CONTRIBUTING.md`, `CODING_STANDARDS.md`, the agent docs, the ADRs) the tooling doesn't already enforce.

**Smells** (a final review, or smells only). Read the diff against the list in [smells.md](smells.md) and the repo's own standards; a documented repo standard wins over the list. Every smell is a judgement call: name it as "possible Feature Envy", never as a rule broken. Smells go under **Optional**; only dead code the change adds or leaves behind, and duplication it adds, go under Changes, since each Changes finding costs a fix round.

**The lanes' findings** (a final review). A lane's fixes went in unreviewed, so you check them. For each lane's `review-code.md` whose first line is `OUTCOME: CHANGES`, take every finding under its Changes, read what the `build.md` beside it says was done (Review findings), and look at the code on this branch. Each is one of:

- **fixed**: the code now does what the finding asked, and the fix broke nothing;
- **rightly left**: the build gave a reason for leaving it, and the reason holds;
- **open**: neither. It goes under Changes too, as a finding of your own.

Believe the code, not the note. A later lane may have moved the lines, so look for the problem, not the line number.

**The lanes' conflicts** (a final review). A lane whose merge conflicted resolved it unreviewed and wrote `resolve.md`; with no such file there is nothing to check. For each one, look at the files it lists as they are on this branch, with `git show <merge commit>` for what the resolution itself changed, and check that what each ticket wanted there still holds: no behaviour, test or caller of either side dropped or undone, and no reference left to a number it renamed. Each conflicted file is **both kept** or **a side lost**, which goes under Changes too. A "Couldn't resolve" means the user settled that merge by hand: check it the same way.

**A re-check.** Fix's commits went in unreviewed, and yours is the one look they get. It is not a second final review: its cost should follow the size of those commits, not of the branch. Read, and no further than you need:

1. The Changes of the last review in the review file: the final review's, or after a later Fix round those of your earlier re-check below it. With them, the user's notes in `gate-ship.md` when Fix's last section answers those.
2. Fix's account: the last `## Changed since …` section of that file, and `fix.md` (`fix-again.md` after a second fix).
3. `git diff <range>`, and enough of the code around each hunk to know it works.

Each finding and each note is **fixed**, **rightly left** or **open**, as for the lanes' findings above: believe the code, not the note. Then look at what else those commits did: a caller, a test or a behaviour beside a fix that it broke, or a change nobody asked for, goes under Changes. An open finding goes under Changes too, saying what is still wrong.

That is the whole review. Don't read the branch's diff, the tickets or the lanes' files; open `spec.md` only for a finding that turns on it. Raise nothing about code these commits didn't touch, and no smells: a re-check has no Optional section.

Its checks are narrow too, and run by name: each test the review named as failing, each test the commits added or changed, and the tests of the files in the range (their own test modules), with the repo's focused-test command filtered to those. Never a package's or the workspace's whole suite: the final review ran the wide checks on all but these commits, and a re-check that repeats them costs more than the fixes did.

When you do review a change again (a bug fix came back, the owner answered a question and Implement built on it, or the workflow loops back), your earlier review's findings come first: check each one was addressed.

**When the change waits on the owner.** Another Implement round is the wrong answer to a question only the owner can settle. Report `BLOCKED`, not `CHANGES`, when all three hold:

- **The decision is theirs.** The ticket, the spec or the repo's docs say to ask them, two of those contradict each other, or what was measured contradicts what the ticket asks for.
- **No answer is on record**: not in the spec, the ticket, the repo's docs, a note for this lane (`note-N.md`), `gate-decide.md`, or Owner decisions in `build.md`.
- **Another Implement round can't change the outcome** until it is answered. An empty change whose `build.md` says it waits on the owner is this case; "Nothing to review" is not the finding.

Check the blocker holds before you pass it on (the rule is where the build says, the dependency does need what it claims). Then write `question.md` in the lane folder, starting from the build's own question and options when `build.md` has them:

```markdown
# Decision needed · ticket NN: <Title>

## Question
One question the owner can answer in a sentence.

## Why it blocks
What can't be built or passed without it, and the rule or evidence that makes it theirs to answer (`file:line`).

## Options
1. <option>: what it means for the build.
2. …

## Recommendation
The option you would take, and why. Approve at the gate takes this one. When you can't recommend one, say so and say what you'd need to know.

## Checked
Where you looked for an answer already given.
```

Changes an Implement round can still make go under Changes as usual; the owner's answer and the review reach Implement together.

An answered question is settled. When `gate-decide.md` or Owner decisions in `build.md` holds the answer, review the change against it; a part the owner chose to leave undecided, and the build left out and named under Left, is not a finding. Report `BLOCKED` again only for a new question.

When the step's opening message doesn't offer `BLOCKED` (a final review, a re-check, a bug fix), report `CHANGES` and put the question first under Changes.

**Checks you run.** Run only the focused checks the repo's agent docs name for a change (the type check and the tests related to the changed files), never a whole suite; the build step has run what it needed, and `build.md` says what. Run each check in the foreground and wait for it. The review ends in the turn it starts: write the file and report before you stop, and never end a turn to wait on work in the background, since a step ends with its turn.

## 4. Write the review

Write the file the prompt names. Its first line is the outcome, exactly `OUTCOME: PASS`, `OUTCOME: CHANGES` or `OUTCOME: BLOCKED`, with nothing before it:

```markdown
OUTCOME: CHANGES

# Code review · <ticket NN: Title, or the branch>
Mode: correctness (or final, or smells). Result: CHANGES (or PASS, or BLOCKED). Range: `<base>..<head>`, <n> commits. Against: `<ticket file>`, `<spec.md>`.

## Changes
1. `src/runs/engine.ts:142`: <the problem, concretely>. → <what to change>.
2. …

## Lane findings
(A final review only.) Each Changes finding of each lane's review, as one line: <ticket 03, finding 1: the problem in a few words>: fixed, rightly left (<why>) or open.

## Conflicts
(A final review only.) Each file a lane's `resolve.md` lists, as one line: <ticket 03 with ticket 01, `src/a.ts`>: both kept, or a side lost (<which>).

## Optional
1. `src/runs/texts.ts:30`: <a smaller point>. → <the suggestion>.

## Checked
- <what was looked at and holds up>, one line each, so the reader knows what passed.
```

Every finding gives the file and line, the problem and what to change. **Changes** holds what must change before this ships; **Optional** what would be better but needn't block. Leave a section out when it is empty. The Result under the title repeats the first line: in the file the user is shown, a re-check later sets the first line to its own verdict, and the Result is what keeps yours.

A re-check is shorter:

```markdown
OUTCOME: PASS

# Re-check of the fixes · <the branch>
Mode: re-check. Result: PASS (or CHANGES). Range: `<head of the last review>..<head>`, <n> commits, all Fix's. Against: the Changes of `final-review.md`, `fix.md`.

## Findings
Each Changes finding of the last review, and each note of the user's, as one line: <finding 1: the problem in a few words>: fixed, rightly left (<why>) or open.

## Changes
1. `src/runs/engine.ts:142`: <an open finding, or what a fix broke>. → <what to change>.

## Checked
- <the tests and checks you ran, and how they ended>.
```

Then add it, without its first line, to the end of the review the user is shown, changing nothing in the sections above it: `{ echo; sed 1d recheck.md; } >> final-review.md`, with the paths the prompt gives.

Then make the top of that file say where the branch stands now. The user reads the top first, and takes an old `OUTCOME: CHANGES` there to mean work is still waiting. Set the file's first line to your outcome, and put one `**Now:**` paragraph on line 3, between blank lines, in place of the one there when there is one. It says, in a sentence or two of plain words, your verdict and the commit it is of, what the reviews before you asked for and what became of it, and what is still waiting:

```markdown
OUTCOME: PASS

**Now:** passed the re-check at `5b1cf49`. The first review asked for 1 change; Fix made it and the 4 optional ones. Nothing is waiting.

# Code review · <the branch>
```

After a re-check with Changes: "**Now:** the re-check of `5b1cf49` asks for 2 changes: 1 of the first review's 3 is still open, and a fix broke a test. Fix again is next."

Fix's answer to your Changes goes to the user unreviewed, so make each one plain enough to fix without you.

The outcome is `BLOCKED` when the change waits on the owner (the review then has a `## Waiting on the owner` section above Changes: the question in one line, and `question.md`). Otherwise it is `CHANGES` when Changes has any finding, else `PASS`.

## 5. Report

Call `submit_artifact` on the `cockpit` MCP server with kind `review` and the review's path, then `report_outcome` (`mcp__cockpit__report_outcome`) with `PASS`, `CHANGES` or `BLOCKED`, matching the file's first line, and a one-line summary ("2 changes: a missed edge case and an untested error path"; "Waits on the owner: may the engine use `unsafe` to make a surface?").
