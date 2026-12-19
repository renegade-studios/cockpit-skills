# A conflict round

The lane's plain merge into the run branch hit a conflict and aborted: another item changed the same thing. Merge the run branch into this lane's branch and resolve it so both items' work survives. You ask nothing and never report `BLOCKED` here: where the tickets and spec are silent, take the reading that fits them best and say so in `resolve.md`.

**Read little.** You built this lane's side, so don't reread your ticket, `spec.md`, the review or your own code and tests: your session holds them. Read only the merge log, the conflicted parts of the conflicted files, what the run branch changed in those files, and the tickets of the lanes that changed them. Put commands that don't wait on each other in one call. When this session has not built the lane (its conversation starts with this round), read your ticket and the lane's `build.md` first.

## 1. Merge the run branch into the lane
Stay in your working directory, the lane's own worktree, on the lane branch. Never touch the run worktree: other lanes merge there and it can't be held for you. The lane worktree should be clean; if it is mid-merge, an earlier try of this round left it, perhaps on an older run-branch tip, so run `git merge --abort` and start again.

The log the message names (`merge.log` in the lane folder) says which files conflicted or which numbered files clash. The run branch is the one your opening message says the lane merges into:

- `git merge --no-ff --no-commit <run branch>`, then `git diff --name-only --diff-filter=U` for the conflicted files. The merge may go through with no conflicts when the only clash is numbered files (two `0040-` ADRs with different slugs); the renumbering in step 2 then goes into the same merge commit.
- `git diff HEAD...<run branch> -- <conflicted files>` for what the other items changed there.
- `git log --oneline HEAD..<run branch> -- <conflicted files>` for whose changes those are: the commits name their tickets. Read those tickets in `tickets/` in the run folder, and no others.

## 2. Resolve, keeping both sides
- Resolve each conflict so the result does what both items ask. Never drop a side to make the conflict go away; if the two really can't both hold, go to step 4.
- **Numbered files** (ADRs, migrations, anything named `NNNN-…`; dates like `2026-10-30-…` are not sequence numbers, so when the only clash is dated files, merge without renaming): when both sides added a file with the same number, keep the one already on the run branch and renumber the lane's to the next free number in that folder. Update the number in its title, its filename and every reference to it (other docs, code comments, the glossary), and search the whole tree for the old number to find them.

## 3. Test, commit and write it down
Run the type checker and the focused tests for the files the merge touched, as the skill's Verify step says. Fix what the merge broke. Then `git add` the resolved files and `git commit --no-edit`, signed off only as step 6 of the skill says, to finish the merge on the lane branch. The Merge step that follows merges the lane into the run branch cleanly.

Write `resolve.md` in the lane folder; leave `build.md` as it is. Nobody reviews the resolution until the final review, which works from this file:

```markdown
# Conflict · ticket NN: <Title>
Merge commit: `<hash>`. Other side: ticket <NN>, ticket <NN>.

## Resolved
1. `src/a.ts`: <what this lane wanted there>; <what the other ticket wanted>. → <how the result does both>.

## Renumbered
(Only when a number clashed.) `<old name>` → `<new name>`, and where references changed.

## Verified
Each command run and its result.
```

When `resolve.md` is already there from an earlier conflict in this lane, keep it and add this one below.

Report `FIXED` with a one-line summary ("Resolved 2 conflicts in SkillsView.svelte; ADR 0040 renumbered to 0041"), also when you answered a review before. The lane goes back to Merge.

## 4. When you can't
If the two sides can't both be kept, or the tests won't pass after the merge, run `git merge --abort`, leave the worktree clean and write `resolve.md` with the line "Couldn't resolve: <why>" under its title. Report `FIXED` with a summary that starts "Couldn't resolve: …". Merge conflicts again and stops at a gate, where the user can take Fix it myself.
