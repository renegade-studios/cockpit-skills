# The workflow file format

A workflow is one YAML file: `name:`, `description:` (both optional) and `steps:`, a mapping of step keys in run order. Unknown keys are errors. The app reports the first error it finds, with its line.

```yaml
name: Quick fix
description: Implement a small change, review it, and merge it.

steps:
  implement:
    name: Implement
    agent: Grunt                 # local workflows; a package uses role: implementer
    skill: cockpit:skill:implement
    prompt: Implement what `{{run.folder}}/task.md` asks; write what you built to `{{run.folder}}/build.md`.
    reads: [task.md]
    writes: [build.md]

  review:
    name: Review
    parallel:
      code:  { agent: Hard Worker, skill: cockpit:skill:code-review, prompt: Review for correctness; write review-code.md. }
      smell: { agent: Grunt, skill: cockpit:skill:code-review, prompt: Review for code smells only; write review-smell.md. }
    writes: ['review-*.md']
    outcomes: [PASS, CHANGES]
    on:
      CHANGES: { to: implement, max: 2 }

  ship:
    name: Ship
    gate: approval
    shows: build.md
    on:
      CHANGES: implement
      REJECT: end

  # Merges the run's branch into the base and pushes it.
  land:
    name: Merge
    run: sh -c 'git fetch -q origin "$2" && git checkout -q --detach "origin/$2" || exit 1; git merge --no-ff --no-edit "$1" && git push -q origin "HEAD:$2"; s=$?; git merge --abort 2>/dev/null; git checkout -q "$1"; exit $s' sh {{run.branch}} {{run.base}}
```

A `run:` step that merges into the base cleans up when it fails, so Retry really retries: abort a merge that conflicts and check the run's branch out again, as above. Its log should name the conflicted files, which git's own `CONFLICT` lines do. A step that commits or merges signs off only where the project does: add what `sh {{package.folder}}/skills/backlog-items/backlog.sh signoff {{run.base}}` prints (`--signoff` or nothing) to its `git commit` or `git merge`, as the packaged Merge steps do.

The backlog's own operations go through one script, `backlog.sh` in the `cockpit` package's `skills/backlog-items/` folder, which a step calls where it is: `sh {{package.folder}}/skills/backlog-items/backlog.sh <operation> …` (its header lists the operations). `{{package.folder}}` is the package the workflow is in, so a workflow copied from the `cockpit` package needs that whole folder copied into its own package's `skills/` too, under the same name; check for the file first and fail saying which folder to copy, as the packaged steps do. The same goes for any script a step calls by `{{package.folder}}`.

A workflow that lands new backlog items settles their numbers in that `run:` step: a number is only real once it is on the base. Copy Add to backlog from the `cockpit` package's Idea 2 Backlog, whose `backlog.sh add --land` renumbers the branch's items when the base has taken a number, in place of the plain merge above. It also stops, merging nothing, when the base already has an item with the same slug or a different spec at the same path, and leaves the user to drop or rename the copy of the run. Idea 2 Shipped also runs it right after Approve items, with `{{run.folder}}` as a fourth argument so its tickets are renumbered too; its closing Merge, once the build is shipped, is the one that marks items done (`backlog.sh done`, in the merge, so both land in one push) and renumbers nothing.

A workflow that builds backlog items claims them on the base (`status: building` and a `claim` line): `cockpit:skill:backlog-pick` does it, and Add to backlog does it when given `{{run.folder}}`. Copy with it what lets the claim go: Merge drops the `claim` line as it marks an item done; a gate's `REJECT` routes to a Release items step (`backlog.sh release`) instead of `end`, which sits last, with `on: { PASS: end }` on Merge so a landed run never reaches it; and Merge's `on_stop` releases too. A run that ends any other way keeps its claim until someone takes it over in Pick items.

## Order and routing
- Steps run in document order. Each flows to the next unless its outcome is routed.
- `on:` maps an outcome to a later step (a skip) or an earlier one (a loop). A loop from an agent step or a group needs `max:` (`{ to: build, max: 2 }`); a route out of a gate doesn't. Hitting `max` raises a gate: a used-up loop never goes on by itself. For "check once more, then go on whatever it finds", don't loop: put the second check and a second fix step after the first, in order, as Re-check and Fix again are in Backlog 2 Shipped.
- `end` finishes the run there (`REJECT: end`). Not inside a fan-out.

## Step types (the keys decide)
- **Agent step:** `role:` or `agent:`, plus `skill:`. Optional: `name`, `prompt` (a template), `context` (`files` by default; `{ transcript: <step> }` passes that step's conversation; `{ continue: <step> }` resumes its session), `reads`, `writes`, `outcomes` (best to worst), `on`, `interactive` (true for a step that talks with the user), `tools` (what its session has beyond the default tools, below), `pause`, `permissions`.
- **Parallel group:** `parallel:` with child agent steps inline. The group, not the children, carries `writes`, `outcomes` and `on`; it reports its worst child's outcome.
- **Fan-out:** `foreach: tickets.frontier` with child steps under `steps:`. It reads `tickets.json` in the run folder; each ticket becomes a lane with its own branch (`{{item.branch}}`), worktree and lane folder, and starts when its `blockedBy` tickets have merged. The child keyed `merge` counts the ticket as merged. A child may be a parallel group, nothing deeper.
- **Gate:** `gate: approval`, the only kind: it shows a file (`shows:`, required) under an optional `prompt:`; outcomes APPROVE, CHANGES, REJECT. Request changes writes the user's notes to `gate-<step>.md` and resumes the step it routes to with them; a step that Approve or Reject routes back to is told `<gate name> reported APPROVE` (or `REJECT`). A gate may sit in a fan-out's lane, where `shows:` and its notes file are the lane's: that is how a lane stops to ask the user (Owner decision in Backlog 2 Shipped).
- **Shell step:** `run:` a command the app runs in the run worktree through the user's login shell. Exit 0 is the first outcome (`PASS`), anything else the last (`FAIL`); an unrouted FAIL raises a failure gate. Optional `on_stop:` runs when it's stopped. Output goes to `<step>.log`.

## Tools a step has
A step's session on Claude starts with Bash, Read, Write and Edit, the `cockpit` server's tools and the login's own MCP servers, and nothing else. `tools:` on an agent step, or on a child of a parallel group (not on the group), adds to that. It is a list of any of:
- `AskUserQuestion`: the question card, for a step that asks the user to pick between options.
- `Agent`: subagents.
- `Skill`: loading other skills while it works. The step's own `skill:` needs no entry.
- `WebSearch`: searching the web.
- `artifact`: the Artifact tools, which open a claude.ai artifact such as a design board.
- `connectors`: the claude.ai connectors of the login.

```yaml
tools: [AskUserQuestion, artifact]
```

Any other value is an error, `WebFetch` too: a step reads a public page with `curl` in Bash. Name only what the step's skill uses, since every tool adds to what each of its model calls reads. Nothing outside the workflow adds tools to a step, so a step that must open a design board has to name `artifact`. A Cockpit from before this field refuses a workflow that has it.

## Files
- `reads`, `writes` and `shows` are relative to the run folder (`.cockpit/runs/<run-id>/` in the project). An entry starting with `/` is a repo path (`/docs/adr/*.md`). Globs are fine; `..` is an error.
- Inside a fan-out a bare `writes` entry lands in the lane folder, and a bare `reads` entry looks there first, then in the run folder.

## Variables (a closed list)
`{{run.folder}}`, `{{run.branch}}` (the integration branch), `{{run.base}}` (the branch the run started from), `{{package.folder}}` (the folder of the package the workflow is in, at the run's commit: a read-only copy of its `skills/` only, so call a script there with `sh`), `{{project.path}}`, `{{<step>.outcome}}`, `{{<step>.file}}` (its first written file), `{{<step>.files}}`, `{{<step>.answer}}`, `{{<step>.title}}`, `{{<step>.preface}}`; inside a fan-out `{{item.id}}`, `{{item.slug}}`, `{{item.title}}`, `{{item.file}}`, `{{item.branch}}` and `{{lane.folder}}`. In a `run:` command each variable is quoted as one shell word. Step keys are a letter then letters, digits, `-` or `_`; `run`, `project`, `item`, `lane` and `end` are reserved.

## Skills a step can use
Any installed skill, by `<skillset>:skill:<id>` (for example `cockpit:skill:implement`). The `cockpit` skillset has `design-intake`, `preflight`, `write-spec`, `to-tickets`, `backlog-items`, `backlog-pick`, `implement`, `code-review` (correctness; correctness and smells for a branch as a whole; a re-check of the commits a fix step added; smells only when the prompt asks for nothing else), `diagnose` and, for chat, `backlog-add`, `airworthy` and this one. A skill reports its outcome with `report_outcome`; review skills also start their file with `OUTCOME: PASS` or `OUTCOME: CHANGES`.
