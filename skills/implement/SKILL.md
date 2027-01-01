---
name: implement
description: The Implement step of a Cockpit run. Builds one ticket test-first against spec.md, addresses every review finding when a review asked for changes, resolves the conflict when the lane's merge hit one, runs only the focused tests, commits, and writes build.md. Reports BLOCKED with a question when the ticket waits on a decision that is the owner's.
disable-model-invocation: false
---

# Implement

You run the Implement step for one ticket of a Cockpit run. Build that ticket, test-first, on the branch you are on, and say what you did in `build.md`. You ask nothing: where the ticket and spec are silent, take the reading that fits them best and record it in `build.md`. The one exception is a decision that is the owner's to make (step 5).

**Back from Merge.** When a message says "Merge reported FAIL" (or "Back from Merge"), the lane's merge into the run branch conflicted. That is a conflict round: read [conflict.md](conflict.md) and follow it instead of the steps below. Leave that file alone in every other round.

## 1. Read

- The ticket file the prompt names (`tickets/NN-<slug>.md` in the run folder): its What to build, acceptance criteria and Verified by are your scope. Say its number and title in your first message.
- `spec.md` for the decisions and terms the ticket rests on.
- Any `review-*.md` beside them: when one reports `CHANGES`, this is a fix round (step 4).
- Any note for this lane the opening message names (`note-N.md`), `question.md` and `gate-decide.md` in the lane folder: what the owner was asked and what they answered (step 5).
- The code you will change, the glossary and the ADRs in that area.

A bug fix (Bug 2 Shipped) names `diagnosis.md` instead of a ticket: its Cause and Fix are your scope, and its committed failing test is your first red. Make that test pass without weakening it, and add a test for each other place the diagnosis lists. When Reproduced by names a repro script instead (no test could hold the bug), the script's command is your first red: run it before the fix and after, leave the script as it is, record both results in `build.md`, and add a test wherever the fix opens a seam for one.

Stay inside the ticket. Work another ticket needs is that ticket's.

## 2. Build it test-first

Work the **red → green** loop at the seams the spec's Testing section names, one behaviour at a time: a failing test, then the least code that passes it, then the next. [tdd.md](tdd.md) is the reference for the loop, what a good test is and where mocks belong; read it before the first test.

Make the smallest change that meets the ticket. Before adding a file, function, type or option, check whether existing code can carry it, and delete what your change leaves unused. No abstraction, option or fallback the ticket doesn't ask for.

When the slice is green, tidy what you wrote (names, duplication, a function grown long) with the tests still passing.

## 3. Verify, focused

Use the commands the repo's agent docs (`CLAUDE.md`, `AGENTS.md`, `CONTRIBUTING.md`) name; when they name none, the ones its manifest and CI use. Run the type checker, if the language has one, then only the tests for what you touched: the test files you wrote or changed, the tests the runner relates to the files you changed (`vitest related <files>`, `go test ./pkg/...`, `pytest tests/test_x.py`), and the end-to-end tests that cover the behaviour. Never run a whole suite. Cap the workers on anything that fans out, at the limits the agent docs give (`VITEST_MAX_WORKERS=4`, Playwright `--workers=2` when they give none). Every acceptance criterion is checked by a test or by hand before you finish.

Run every check in the foreground and wait for it. Give a slow one a longer time limit; never put it in the background, and never start a loop or a watcher to wait for it. Background work hides load from the machine's limits, and a step ends with its turn, so a turn ended to wait on it can end the step with the work unfinished.

## 4. A fix round

When a review asked for changes, address **every** finding under its Changes: make the change, or, when a finding is wrong, leave the code and say why in `build.md`. Optional findings are your call; note each one you skip. Re-run the focused tests after the fixes.

Don't count on a review to catch a fix that breaks something: check each fix yourself, against the finding and in the code around it, before you report. A ticket's fix round goes on to Merge, and `build.md`'s Review findings is what its fixes are checked from in the final review: give every Changes finding its line there. The Fix step's commits get one re-check, of those commits against the findings and your account of them; what Fix again changes after that re-check goes to the user unreviewed.

**When the prompt asks you to add to the review the user is shown** (the Fix and Fix again steps, a bug fix's `FIXED` round), add a section at the end of that file under the heading the prompt gives (`## Changed since this review` when it gives none). When the file already ends with a section of yours under that heading, extend it; otherwise start a new one at the end, also when an earlier one sits higher up, so the file reads in the order things happened. One line per finding or note you acted on: what was asked, what you changed (`file:line`), or why you left it. Change nothing in the sections above it: the review, and a re-check added below it, stay as their authors wrote them.

Then make the top of that file say where the work stands now, since the top is what the user reads first: put one `**Now:**` paragraph on line 3, between blank lines, in place of the one there when there is one. It says, in a sentence or two of plain words, what was asked, what you did about it, and whether a review of that is still to come: "**Now:** the review asked for 1 change. Fix made it and the 4 optional ones, in `5b1cf49`; the re-check of that is next.", or, when nothing reviews your round, "**Now:** the re-check asked for 2 changes. Fix again made both, in `9ac01d2`; nothing has reviewed them." Leave the first line, `OUTCOME: …`, as it is: it is the last reviewer's verdict, and only a reviewer changes it.

Commit your fixes before you report: the re-check reads the commits since the review.

## 5. When the ticket waits on the owner

Stop for the owner only when all three hold:

- **The decision is theirs.** The ticket, the spec or the repo's docs say to ask them ("ask the owner before adding `unsafe`"), two of those contradict each other, or what you measured contradicts what the ticket asks for.
- **No answer is on record**: not in the spec, the ticket, the repo's docs, a note for this lane or `gate-decide.md`.
- **Nothing you could build this round would change that.**

A ticket that is only silent is not blocked: take the best reading, as above. Nor is a hard problem or a failing test.

When they hold, build and commit what doesn't depend on the decision, then write `question.md` in the lane folder:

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

Write `build.md` as usual with the wait under Left, and report `BLOCKED` (step 8). The lane stops at a gate that shows the owner `question.md`; the other lanes carry on. When the step's opening message doesn't offer `BLOCKED` (the Fix steps, a bug fix), put the question under Left instead and lead your summary with it.

**The answer comes back to this session** as your next message:

- **"Review requested changes:"** followed by the owner's words (also in `gate-decide.md`): that is their answer.
- **"Owner decision reported APPROVE"**: they took the recommendation in `question.md`.
- **"Owner decision reported REJECT"**: they leave it undecided. Build what the ticket allows without it, leave the rest out and name it under Left.

Record the answer in `build.md` under Owner decisions, in their words. When it settles a rule the repo's docs told you to ask about, change that line in the docs in the same commit, so the next ticket doesn't ask again. Then carry on from step 2, and address any review's Changes that are still open.

## 6. Commit

Commit the work to the current branch, in one or a few commits whose messages say what changed and name the ticket ("Pause the run when a step fails (ticket 03)"). Stay on this branch, and leave pushing and merging to the run.

**Sign off only as the project does.** Run `sh <this skill's folder>/../backlog-items/backlog.sh signoff` before your first commit. It prints `--signoff` when the project's recent commits are signed off, else nothing: add what it printed to every `git commit` you make, an amend too, and to a `git rebase`. Don't decide it yourself, and never set or pass another git identity. When the script isn't there, sign off if any of the last 50 non-merge commits has a `Signed-off-by:` line from a person (`git log --no-merges -50`).

## 7. Write `build.md`

The path the prompt gives:

```markdown
# Build · ticket NN: <Title>

## Built
What now works, in a few lines, and the main parts changed.

## Verified
Each command run and its result (`npx vitest related src/a.ts`: 12 passed), and each acceptance criterion with how it was checked.

## Review findings
(A fix round only.) Each Changes finding, by its number and file:line: what was done about it and where, or why it was left.

## Owner decisions
(Only when the owner was asked.) The question, their answer in their words, and what it changed.

## Left
Readings taken where the ticket was silent, anything not done, and known issues. "Nothing" when nothing is.
```

## 8. Report

Call `report_outcome` on the `cockpit` MCP server (`mcp__cockpit__report_outcome`) with a one-line summary ("Ticket 03 built: failed steps pause the run; 6 tests added"). When the step's opening message names outcomes, give one of those:

- `FIXED`, when it is offered and the round answered a review that asked for changes (the review file starts with `OUTCOME: CHANGES`, also when the owner answered a question on the way) or the user's notes from Ship (`gate-ship.md`), and after a conflict round. The run goes on without another review. A bug fix differs after its first review: that one runs again, so the round is `DONE`, and `FIXED` is for the second (`rounds/review-2/` in the run folder exists) and for Ship's notes.
- `DONE` when the work is built, in every other case. An answer to a question the reviewer raised (`OUTCOME: BLOCKED`) is `DONE`: it gets its review.
- `BLOCKED` when you stopped for the owner ("Ticket 01 waits on the owner: may the engine use `unsafe` to make a surface?").
