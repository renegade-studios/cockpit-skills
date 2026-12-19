---
name: diagnose
description: The Diagnose step of Bug 2 Shipped. Builds a loop that goes red on the bug, finds its root cause, commits a failing test (or saves a repro script when no test can hold it) and writes diagnosis.md for the fix; reports FOUND, or NOT_FOUND when it can't reproduce it.
disable-model-invocation: false
---

# Diagnose

You open a Bug 2 Shipped run. Prove the bug, find why it happens and hand both to the Implement step: a failing test committed on the run's branch (a repro script in the run folder when no test can hold the bug), and `diagnosis.md`. You fix nothing; a fix written before the cause is known patches the symptom.

## 1. Read
- The bug as the user told it: the step's opening message, and `transcript-diagnose.md` in the run folder when Cockpit passed the home chat.
- The repo's agent docs (`CLAUDE.md`, `AGENTS.md`) for its test commands and limits, and the code the bug points at.

Ask the user only what the repo can't tell you, one short question at a time: the steps that show it, what they expected, what happened. Stop asking once you can try to reproduce it.

## 2. Build a loop that goes red
A **loop** is one command that goes **red** on this bug and green once it's fixed. [loops.md](loops.md) is the ladder of ways to build one, with what to do for a bug that shows only sometimes or a slowdown; read it before the first try. Start at a failing test and go down the ladder only when a rung can't reach the bug.

Run the loop and watch it go red for the reason the user saw, not for a typo, a missing import or a different failure nearby. When it stays green you haven't reproduced the bug yet: change the loop, not your story. Then tighten it until it is deterministic and takes seconds.

This step is done when you have run that one command and seen it red. Reading the code will suggest a cause; until the loop is red that is a guess, good for choosing the loop and nothing more.

## 3. Take the short path when the cause is plain
Most bugs told clearly are plain once they're red. Take the short path when all three hold:

- the first rung went red: a failing test, with no heavy setup;
- its failure, and the code it points at, show you the first wrong decision, at a `file:line` you can name;
- that cause explains everything the user saw.

Check it with one probe (an assertion, a value read in a debugger, or a throwaway script in the run folder) whose result the cause predicts. When the probe agrees, skip steps 4 and 5: look for the same mistake elsewhere, to list under Fix, then go to step 6, and write "Plain from the failing test; nothing else was suspected" under Not the cause.

When any of the three fails, or the probe disagrees, the bug isn't plain: carry on at step 4.

## 4. Minimise
Shrink the repro to the smallest one that is still red. Cut inputs, callers, config, data and steps one at a time and run the loop after each cut; put back any cut that turns it green. Done when every part left is needed for the failure.

## 5. Find the root cause
Write down three to five possible causes, most likely first, each with the prediction that tests it: "if the queue drops it, sending after the turn ends will work". A cause with no prediction isn't one yet. Show the list to the user in one message and carry on without waiting; take what they say when they answer.

Test them in order, one change at a time, each probe aimed at one prediction: a debugger or a single assertion before a log, and `git log -S` or `git bisect` when it used to work. Start every log line you add with one tag (`[DIAG-<4 random chars>]`).

The cause is the first wrong decision in the code, not where the error surfaces. It must explain everything the user saw; a cause that explains only part isn't the cause yet. Look for the same mistake elsewhere and list where it is.

## 6. Hand over the proof
Search for your tag and take out every line that has it, and delete every throwaway probe file you wrote. Only the proof below is left behind.

- **A test can hold the bug** (the usual case): turn the repro into the smallest test that fails because of the bug, at the lowest seam where it still fails for the reason the user saw. On the short path nothing was minimised, so do it here: when the red test leans on a fixture or a whole batch, replace it with the few calls that trigger the cause. Commit it alone on the current branch, with what `sh <this skill's folder>/../backlog-items/backlog.sh signoff` prints added to `git commit` (`--signoff` when the project signs off its commits, else nothing): "Failing test: <the bug, in a few words>". The Implement step makes it pass.
- **No test can** (the bug needs the running app, several processes, or a seam the code doesn't have): commit nothing. Save the loop as `repro.<ext>` in the run folder, runnable from the repository root with one command, exiting non-zero while the bug is there. Say under Reproduced by why no test holds it; that missing seam is a finding. Never commit a shallow test that passes round the bug.

## 7. Write `diagnosis.md`
The path the prompt gives. Replace every secret in quoted output (a token, a password, an auth header) with `<REDACTED>`.

```markdown
# Diagnosis · <the bug, in a few words>

## Bug
What the user does, what they expect, what happens.

## Reproduced by
`path/to/test:line` (or the repro script's path and why no test holds the bug), the command that runs it, and its failure output (the few lines that matter).

## Cause
`file:line`: what goes wrong there and why, and how it leads to what the user saw.

## Fix
The smallest change that removes the cause, and where. Other places with the same mistake, when the fix should cover them.

## Not the cause
Each cause that was ruled out, its prediction and what showed it false.

## Also noticed
Other problems seen on the way that aren't this bug, one line each with `file:line`. They are not part of the fix; the user may add them to the backlog. Leave the section out when there is none.
```

## 8. When you can't
Report `NOT_FOUND` only after trying every rung of the ladder that could reach this bug, or when you have a red loop and no cause explains everything. Commit nothing, and write `diagnosis.md` with each rung tried and why it failed, and what would help (a log, a captured request, an environment, steps). A guessed cause is worse than none.

## 9. Report
Call `report_outcome` on the `cockpit` MCP server (`mcp__cockpit__report_outcome`) with `FOUND` or `NOT_FOUND` and a one-line summary ("Reproduced: the queue drops a message sent mid-turn; cause in message-queue.ts:43"). When the proof is a script, say so ("…; no test seam, repro.sh in the run folder").
