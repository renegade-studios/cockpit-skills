# How the skills and workflows fit together

The reference for anyone changing a skill or a workflow: how Cockpit runs a step, which files each step reads and writes, and the outcome words it reports. The friendly overview is in the [README](../README.md).

## How a step runs a skill

- **Invocation.** The step's opening message is the skill's slash command, `/cockpit:skill:<id>`, then the step's resolved `prompt:`, then (for a step with `context: { transcript: <step> }`) "The conversation so far is in `<file>`; read it first.", then the step contract footer naming the step number, the run folder and the outcomes.
- **The run folder** is `.cockpit/runs/<run-id>/` in the project. `reads`, `writes` and `shows` are relative to it; the prompts name it as `{{run.folder}}`.
- **Tools.** A step's session on Claude has Bash, Read, Write and Edit, the `cockpit` server's tools and the login's own MCP servers, plus what its step names in `tools:` (the values are in `skills/write-workflow/format.md`). Design names `AskUserQuestion`, `artifact` and `connectors`; Preflight `AskUserQuestion` and `Agent`; Pick items and Diagnose `AskUserQuestion`. The other steps name none, so they can't open a design board: they work from what `design.md`, the spec or the ticket wrote down. A skill that starts using another tool needs it added to every step that runs the skill.
- **Outcomes.** A skill calls `report_outcome` (`mcp__cockpit__report_outcome`) with one of its step's declared outcomes and a one-line summary, or with a summary alone when the step declares none. Without the call, the engine reads the first line of the step's first written file (`OUTCOME: PASS`), which is why review files start with that line.
- **Artifacts.** `write-spec`, `to-tickets` and `code-review` also call `submit_artifact` with kind `spec`, `tickets` or `review`.
- **Back from a gate.** Request changes resumes the step's session with the notes and writes them to `gate-<step>.md` in the run folder; the skill revises its files in place. A step the gate sends to fix what it found in another step's file (Fix, from Ship) gets them in the gate's own file instead, `gate-ship.md`, and starts with them in its opening message if it hasn't run yet.
- **The lane folder.** Inside the fan-out each ticket runs in its own lane, with a lane folder `lanes/<item.id>/` in the run folder, named `{{lane.folder}}`. A bare `writes:` entry in a lane lands in the lane folder; a bare `reads:` entry looks in the lane folder first, then in the run folder. So a lane's `reads: [spec.md, 'tickets/*.md', 'review-*.md']` finds the run's spec and tickets and the lane's own reviews, and a lane never overwrites `spec.md`. A lane step's `gate-<step>.md`, `transcript-<step>.md` and `<step>.log` also go in the lane folder.
- **Variables.** Besides `{{run.folder}}`, `{{run.branch}}` (the run's integration branch), `{{run.base}}` (the branch the run was cut from, which the pull request targets), `{{package.folder}}` (the folder of the package the run's workflow came from, at the commit the run pinned: Cockpit's read-only copy of it, holding only its `skills/`, so a script there is called with `sh`) and `{{<step>.file}}`, `{{<step>.title}}` (the step's first file's first heading, else the run's branch, with ` (#N)` after it when that file has an `Issue: #N` line in its head) and `{{<step>.preface}}` (the paragraphs a pull request's description opens with: `Closes #N` when the file names an issue, then `Opened by Cockpit run <id> (<workflow>).`, each its own word in a command), a lane's prompts and commands take `{{item.id}}`, `{{item.slug}}`, `{{item.title}}` and `{{item.file}}` (from `tickets.json`), `{{item.branch}}` (the lane's ticket branch, `cockpit/<run-id>/<item.id>-<item.slug>`, made from the integration branch when the lane starts) and `{{lane.folder}}`. For a step that works outside the run folder's root, `{{run.folder}}`, `{{lane.folder}}` and the step file variables print as absolute paths.
- **`run:` steps.** A `run:` step is a shell command Cockpit runs itself, in the run worktree, through the user's login shell, so `git` and `gh` are the login shell's own, with its sign-in. Exit 0 is `PASS`, any other exit `FAIL`; an unrouted `FAIL` opens the step's failure gate. Its output goes to `<step key>.log` (in the lane folder inside a lane). `on_stop:` is a command run first when the owner stops the lane or run from that failure gate; its exit code is ignored.

## File contract

Paths are in the run folder unless they start with `/` (the project folder). "Engine" files are written by Cockpit, not by a skill.

| Step (id) | Skill | Reads | Writes | Outcomes |
|---|---|---|---|---|
| Design (`design`) | `design-intake` | `transcript-design.md` (engine: the home chat, when passed) | `design.md`, always, a one-liner when there is no design | `DESIGN`, `NONE` |
| Preflight (`preflight`) | `preflight` | `transcript-design.md` (engine), `design.md`, the repo's glossary, ADRs, spec and code | `preflight-notes.md`: the idea as settled, decisions with reasons, terms, facts from the repo, possible ADRs, open questions | none (summary only) |
| Write spec (`spec`) | `write-spec` | `preflight-notes.md`, `transcript-preflight.md` (engine), `transcript-design.md` (engine), `design.md`, `gate-spec.md` (engine, on a revision) | `spec.md`: a title, an `Issue: #N` line when the idea builds a GitHub issue, then Goal, Non-goals, Behaviour, Decisions, Testing, Acceptance, Open questions | none (summary only) |
| Review spec (`review-spec`) | gate | shows `spec.md` | `gate-spec.md` (engine, on Request changes) | `APPROVE`, `CHANGES`, `REJECT` |
| Implement › Implement (`implement`, per ticket) | `implement` | `spec.md`, the ticket's `tickets/NN-<slug>.md` (both from the run folder), `review-*.md`, `question.md`, `gate-decide.md` (the lane's) | lane folder: `build.md`: Built, Verified, Review findings, Owner decisions, Left; commits on `{{item.branch}}`; `question.md` when it reports `BLOCKED` | `DONE` (to Code review), `FIXED` (the round answered the review's `CHANGES`: to Merge, with no second review), `BLOCKED` (to Owner decision) |
| Implement › Code review | `code-review`, correctness | the ticket file, `spec.md`, the lane's diff | lane folder: `review-code.md`; `question.md` when it reports `BLOCKED` | `PASS`, `CHANGES` (to Implement, once), `BLOCKED` (to Owner decision) |
| Implement › Owner decision (`decide`, per ticket, only after `BLOCKED`) | gate | shows the lane's `question.md`: Question, Why it blocks, Options, Recommendation, Checked | lane folder: `gate-decide.md` (engine, on Request changes: the user's answer) | `APPROVE` (the recommendation), `CHANGES` (the user's own words), `REJECT` (undecided); all three go back to Implement |
| Implement › Resolve merge (`resolve`, per ticket, only after a conflict) | `resolve-merge` | `spec.md`, `tickets/*.md` | lane folder: `resolve.md`; the merge commit on the lane branch (the run branch merged into it, in the lane's worktree) | `DONE` |
| Implement › Merge (`merge`, per ticket) | `run:` `git merge --no-ff --no-commit {{item.branch}}`; aborts, leaving the worktree clean, on a conflict or a numbered-file clash (the rule is in the script), else commits; it counts the ticket merged. `on_stop: git merge --abort` | | lane folder: the step's log (engine) | `PASS`, `FAIL` (to Resolve merge, once) |
| Final review (`final-review`) | `code-review`, the branch as a whole: correctness, smells, and the lanes' findings | `spec.md`, `tickets/*.md`, each lane's `review-code.md` and `build.md`, the integration branch's diff | `final-review.md`: the review, with a Lane findings line per Changes finding of each lane (fixed, rightly left or open; an open one is under Changes too) | `PASS`, `CHANGES` |
| Fix (`fix`) | `implement` | `final-review.md`, `spec.md`, `gate-ship.md` (engine, after Ship's Request changes) | `fix.md`: what it changed and why; a `## Changed since this review` section at the end of `final-review.md`; commits on the integration branch | `DONE` |
| Ship (`ship`) | gate | shows `final-review.md`, with what Fix changed at its end | `gate-ship.md` (engine, on Request changes) | `APPROVE`, `CHANGES`, `REJECT` |

**In Idea 2 Shipped** Write backlog items and Approve items come after Review spec; Write backlog items also writes the run's tickets (`picks.txt`, `tickets.md`, `tickets.json`, `tickets/*.md`), which the fan-out builds. There is no Pick step. After Approve items, Add to backlog (`add-items`) lands the items on `{{run.base}}` as Idea 2 Backlog's does, so numbers are settled before any ticket is built, and, given the run folder (`backlog.sh add --land --run`), claims them for the run (`status: building` and `claim`); when it renumbers, it also rewrites `picks.txt`, `tickets.json`, `tickets.md`, `tickets/*.md`, `items.md` and `spec.md` in the run folder. The closing Merge then lands the build and marks the items done.

**Routes after the fan-out.** Final review runs once: its `PASS` skips to Ship and `CHANGES` goes to Fix, whose `DONE` goes to Ship. Nothing reviews what Fix changed, so Fix adds it to the end of `final-review.md`, below the review, and Ship shows both in the one file a gate can show. (Fix's `writes` leaves that file out: a step that lists the file a gate shows gets the gate's notes as `gate-<step>.md`, not `gate-ship.md`.) Ship's Request changes goes to Fix with the notes in `gate-ship.md`, and back to Ship; Approve runs Merge, whose `PASS` ends the run; Reject runs Release items (`release`), the last step, which sets the run's claimed items back to `ready` on `{{run.base}}`. A failed Merge opens its failure gate. A conflict in a lane's merge goes to Resolve merge first; when it can't, it reports `DONE` with a summary starting "Couldn't resolve", Merge conflicts again and fails, and the lane's failure gate opens with Fix it myself.

**`tickets.json`** is a JSON array in build order, blockers first:

```json
[
  { "id": "01", "slug": "pause-on-failure", "title": "Pause the run when a step fails", "blockedBy": [], "file": "tickets/01-pause-on-failure.md" },
  { "id": "02", "slug": "resume-a-paused-run", "title": "Resume a paused run", "blockedBy": ["01"], "file": "tickets/02-resume-a-paused-run.md" }
]
```

`id` is two digits; `blockedBy` names earlier ids only; `file` is relative to the run folder. Idea 2 Shipped's fan-out (`foreach: tickets.frontier`) runs these, and its prompts use `{{item.id}}`, `{{item.title}}` and `{{item.file}}` from them, with `{{item.branch}}` and `{{lane.folder}}` from Cockpit. A lane's own files (`build.md`, `review-*.md`) sit in its lane folder, `lanes/<item.id>/`.

**Each ticket is reviewed once.** A lane's Code review is a single pass, on the `ticket-reviewer` role. On `CHANGES`, Implement fixes in the session it had and reports `FIXED`, which goes to Merge; Final review, on the `reviewer` role, then checks each of those findings against the code. Implement reports `FIXED` only when the review file says `OUTCOME: CHANGES`; every other finished round is `DONE` and gets its review. Bug 2 Shipped reviews once more (below).

**A lane that waits on the user.** Implement or Code review reports `BLOCKED` when the ticket turns on a decision that is the user's, no answer is on record and another round can't change that; the step writes `question.md` first. Owner decision then shows it. Implement's session gets the answer as its next message: the user's words after "Review requested changes:" (Request changes), or "Owner decision reported APPROVE" or "REJECT". A `BLOCKED` round is not a send-back: it leaves no `rounds/review-N/` and doesn't count toward the review's one. Work built on an answer to a question from Code review is `DONE`, so it is reviewed; an answer to a question Implement raised while fixing a review's `CHANGES` ends in `FIXED`. Final review, Fix and Bug 2 Shipped don't offer `BLOCKED`; there the question goes first under Changes or Left.

**A review file** starts with the line `OUTCOME: PASS`, `OUTCOME: CHANGES` or `OUTCOME: BLOCKED`, then its findings under Changes (must change) and Optional, each as `file:line`, the problem and what to change.

## The backlog workflows

`Idea 2 Backlog` and `Backlog 2 Shipped` share the steps above where they have the same keys, and add these. The backlog's format is `skills/backlog-items/format.md`; items live in `docs/backlog/` in the project, committed like code. Every step reads and writes them through the backlog script (below), never by path.

| Step (id) | Skill | Reads | Writes | Outcomes |
|---|---|---|---|---|
| Write backlog items (`items`, Idea 2 Backlog) | `backlog-items` | `spec.md`, the backlog on the base (`backlog.sh list`, `show`), `gate-items.md` (engine, on a revision) | the items and their spec as drafts in `drafts/`, filed on the run's branch with `backlog.sh add` (it commits them there); `items.md` (the index the gate shows) | `READY` |
| Approve items (`approve-items`) | gate | shows `items.md` | `gate-items.md` (engine, on Request changes) | `APPROVE`, `CHANGES`, `REJECT` |
| Add to backlog (`land`, Idea 2 Backlog) | `run:` `backlog.sh add --land` settles the item numbers (see below), then the step merges the run's branch into `{{run.base}}` (`--no-ff`, in the run worktree) and pushes it | the backlog on the fetched base | a renumber commit on the run's branch when a number was taken; the step's log (engine) | `PASS`, `FAIL` |
| Pick items (`pick`, Backlog 2 Shipped) | `backlog-pick`, interactive | the backlog on the fetched base (`backlog.sh list`, `show`; the run's branch is first fast-forwarded to it) | the picked items claimed on `{{run.base}}` with `backlog.sh claim` before any ticket, which writes `picks.txt`; `spec.md`, `tickets.md`, `tickets.json`, `tickets/*.md`; a revision filed on the run's branch (`backlog.sh add --revise`) for each item the user marks `idea` or `done` | `READY`, `NONE` (ends the run) |
| Ship (`ship`, Backlog 2 Shipped) | gate | shows `final-review.md` | `gate-ship.md` (engine, on Request changes, read by Fix) | `APPROVE`, `CHANGES`, `REJECT` |
| Merge (`land`, Backlog 2 Shipped) | `run:` merges into the fetched `{{run.base}}` (`--no-ff`); `backlog.sh done` sets the picked items to `status: done` with a `done:` date and no `claim` in a commit on top; one push lands both | `picks.txt` | the step's log (engine) | `PASS` (ends the run), `FAIL` |
| Release items (`release`, after Ship's Reject; also Merge's `on_stop`) | `run:` `backlog.sh release` sets the items this run claims back to `ready` with no `claim` on `{{run.base}}` | `picks.txt` | the step's log (engine) | `PASS`, `FAIL` |

**Land settles item numbers.** The numbers `backlog-items` writes are provisional. Inside its fetch, merge and push loop, Add to backlog compares the items the run's branch adds in `docs/backlog/` with the fetched base. When any of their numbers is taken there, it renumbers all of the run's items to the next free numbers, in their order, and commits that on the run's branch before merging: filenames, headings, `blockedBy` and other references in those items, and the specs the branch adds or changes. Items on the base are never renumbered. A refused push goes round and checks again. A reference is a number in an item's filename, before ` ·`, in `"item": "…"`, in a `blockedBy` / `Blocked by:` list, or after "item" / "items"; other numbers in the text stay.

**A same slug stops the landing.** A slug is the title in kebab case, so before renumbering, Add to backlog (in both workflows) compares the slugs of the items the run's branch adds with those on the fetched base, whatever their numbers, and the specs it adds with the same paths there. An item slug the base has, or a spec the base has with other content, fails the step with both files named and nothing merged. The user drops the run's copy, or renames it when the two really differ, commits on the run's branch and retries; the step never picks, merges or renames.

**A failed land leaves the worktree clean.** In every workflow's `land` step (and `add-items`), a merge that conflicts is aborted with the conflicted files in the log, and any failure checks out the run's branch again, so Retry starts over.

**A pick is a claim.** The base branch on the remote is what every machine shares, so Pick items marks its items there (`backlog.sh claim`): `status: building` and `claim: <git user.name> · <date> · run <id>`. A refused push is looked at again, and an item claimed or finished meanwhile is dropped from the pick. A `building` item is shown held and can only be taken over by asking for its number. The claim goes when the item lands, or when the run is rejected at Ship or its Merge is stopped; a run that ends any other way keeps it until taken over. A released item is `ready`, also one Idea 2 Shipped claimed while it was `idea`.

**Your own steps.** A project that wants more (its full test suites, screenshots to look at) copies Backlog 2 Shipped into its local package and adds `run:` steps there. `{{package.folder}}` then names that package, not this one, so it copies the `skills/backlog-items/` folder, `backlog.sh` in it, into that package's `skills/` too, under the same name (the `write-workflow` skill does this when it copies a backlog workflow). Without it the copy's backlog steps fail naming the file to copy. The same goes for Idea 2 Backlog and Idea 2 Shipped.

### The backlog script

`skills/backlog-items/backlog.sh`, plain `sh` that runs on macOS too, is the one place that knows where items live; its header says what each operation takes and prints. The skills call it by path from their own folder (`backlog-pick` and `backlog-add` as `../backlog-items/backlog.sh`), the workflows as `sh {{package.folder}}/skills/backlog-items/backlog.sh`, in the run worktree, so nothing is copied into the run folder. Callers pass and get back item numbers and item Markdown; paths under `docs/backlog/`, the pushes to the base for a claim and renumbering stay inside it.

- `list <base>`: the items on the fetched base, one tab-separated line each with the fields a pick needs.
- `show <base> <number | specs/<slug>.md>`: an item, or the spec an item names, in the Markdown of the format.
- `add <base> [--push] [--spec <file>] [--run <folder>] <draft>…`: files drafts (items written as `NNN-<slug>.md` files anywhere) and their spec, on the run's branch (`backlog-items`; each call files the run's whole set, provisional numbers) or with `--push` straight onto the base (`backlog-add`). A taken number moves the new items on with their references. With `--push` a same slug stops it; on the branch it is said and landing stops on it. `--run` writes the run's `picks.txt`.
- `add <base> --revise [--push] [-t <claim>]… <draft>…`: replaces items already filed (`backlog-pick` marking one `idea` or `done`); a claimed one only when given its claim.
- `add <base> --land [--run <folder>]`: settles the numbers of the items the branch adds, as below, and with the run folder claims them for the run. It merges and pushes nothing: the step does.
- `claim <base> <run folder> [-t <claim>]… <number>…`: the claim push below; writes `picks.txt`.
- `release <base> <run folder>`: the items this run still claims back to `ready`, pushed. Nothing when the run has no `picks.txt`.
- `done <run folder>`: marks the items in `picks.txt` done in a commit on the merge being made, and pushes nothing, so Merge lands the merge and the marks in one push and retries both together when the base moves.

The lines of `picks.txt` are references the script writes; callers don't read them. For the files in `docs/backlog/` they are the items' repo paths, which the retro's `tally.sh` follows to an item's `area:`. `tests/backlog-test.sh` runs every operation, and the workflow steps that call it, against throwaway remotes.

## Bug 2 Shipped

No pick, spec or fan-out: every step works on the run's branch in the run worktree. No final review follows its Code review, so that is on the `reviewer` role and looks at its fixes once more: after the first `CHANGES` Implement reports `DONE`, which is reviewed. After a second `CHANGES` (`rounds/review-2/` exists) or Ship's Request changes it reports `FIXED`, which goes to Ship unreviewed, as Fix's work does in the other workflows.

| Step (id) | Skill | Reads | Writes | Outcomes |
|---|---|---|---|---|
| Diagnose (`diagnose`) | `diagnose`, interactive | `transcript-diagnose.md` (engine: the home chat, when passed), the repo's agent docs and code | `diagnosis.md`: Bug, Reproduced by, Cause, Fix, Not the cause, Also noticed (when there is any); the failing test, committed alone on the run's branch, or `repro.<ext>` in the run folder when no test can hold the bug | `FOUND`, `NOT_FOUND` (ends the run) |
| Implement (`implement`) | `implement` | `diagnosis.md`, `repro.*` (when Diagnose wrote one), `review-*.md`, `gate-ship.md` (engine, after Ship's Request changes) | `build.md`; a `## Changed since this review` section at the end of `review-code.md` in a `FIXED` round; commits on the run's branch | `DONE` (to Code review), `FIXED` (the round answered the second `CHANGES` or Ship's Request changes: to Ship) |
| Code review (`review`) | `code-review`, correctness against `diagnosis.md` | `diagnosis.md`, `repro.*` (when Diagnose wrote one), the run branch's diff | `review-code.md` | `PASS`, `CHANGES` (to Implement, at most twice; only the first is reviewed again) |
| Ship (`ship`) | gate | shows `review-code.md`, with what changed after it at its end | `gate-ship.md` (engine, on Request changes, read by Implement) | `APPROVE`, `CHANGES`, `REJECT` |
| Merge (`land`) | `run:` merge the run's branch into `{{run.base}}` (`--no-ff`) and push it | | the step's log (engine) | `PASS`, `FAIL` |

## The retro

The `retro` skill is run from the chat, not by a workflow. It reads the run folders above (never whole transcripts), writes nothing in them, and keeps its own record in `.cockpit/retros/<date>.md`. Its `tally.sh` counts from names the engine and the skills write: a lane folder per ticket, `rounds/<step>-<n>/` (engine: a round's files, copied when a step sends work back, so `review-N` is a ticket sent back, and in runs from before Final review became one pass `final-review-N` is a Fix round), `final-review.md` (its first line `OUTCOME: CHANGES` is a branch sent to Fix), the `Range:` line of a review file (two rounds with the same range, or a range of no commits, are a stalled round), `resolve.md`, `gate-*.md`, `question.md`, a lane's `note-N.md` (engine: a note the user sent the lane) and `land.log`. To scope by area it follows `picks.txt` (the items' repo paths, as `backlog.sh` writes them) to each item's `area:` and `tickets.json` (`id`, `item`) to the lane. How a run ended and the failure gates the user answered come from Cockpit's own record of the run, `~/.cockpit/runs/<id>.json` (`state`, and `gates` entries with `kind: failure`), since a retried step overwrites its log. Change one of those and change the script.

## Known limit: the merge steps are copied

A `run:` executes in the run worktree, and reaches a script in this package only through `{{package.folder}}`. The backlog's operations are in `backlog.sh`, called that way; what merges and pushes is still written into each workflow, and a comment above every copy names the others:

- the lane Merge, in Backlog 2 Shipped and Idea 2 Shipped;
- the closing Merge's fetch, merge and push loop around `backlog.sh done`, in the same two;
- Add to backlog's loop around `backlog.sh add --land`, in Idea 2 Backlog and Idea 2 Shipped (which also passes the run folder);
- the check that names the folder to copy when the package has no `backlog.sh`, in every step that calls it.

Release items and Merge's `on_stop` are one call to `backlog.sh release`. Bug 2 Shipped's Merge, a plain merge-and-push, has no copy.

Change every copy together.
