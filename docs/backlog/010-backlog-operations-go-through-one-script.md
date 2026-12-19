---
status: done
kind: feature
area: backlog
needs: A Cockpit release with the `{{package.folder}}` workflow variable
added: 2026-12-18
done: 2026-12-18
---

# 010 · Backlog operations go through one script

## What to build
How the backlog is stored is spread over the skills' prose
(`backlog-add`, `backlog-items`, `backlog-pick`), `claim.sh` and shell
copied between the workflow files. Put it behind one script, so that
where items live is known in one place and another store (GitHub Issues,
GitLab) can be added later without touching the skills or workflows.

This item changes no behaviour. Files in `docs/backlog/` stay the only
store, and it adds no setting to choose one.

- **One script, `backlog.sh`**, in plain `sh` that also runs on macOS,
  with these operations:
  - `list`: the items on the base, with the fields a pick needs.
  - `show`: one item, in the Markdown of `format.md`.
  - `add`: file new items and any spec, settling their numbers and
    stopping on a same-slug clash.
  - `claim`: what `claim.sh` does now, take-over included.
  - `release`: put a run's claimed items back to `ready`.
  - `done`: mark a run's items done.
- **Callers see items, not storage.** They pass and get back item
  numbers and the item Markdown. Paths under `docs/backlog/`, pushes to
  the base for a claim and renumbering stay inside the script. Where
  `picks.txt` holds paths today, callers treat its lines as opaque
  references that the script wrote.
- **Landing stays one push.** Backlog 2 Shipped and Idea 2 Shipped merge
  the code and mark the items done in the same push, and retry both
  together when the base moves. `done` must keep that: it marks items in
  the merge being made and does not push by itself.
- **Workflows call it in place.** Until now a `run:` step couldn't call
  a script kept in this package ("Known limit" in `docs/contract.md`).
  Cockpit's `{{package.folder}}` variable names the folder of the
  package the run's workflow came from, at the commit the run pinned, so
  `run:` and `on_stop` steps call the script there. That folder is
  Cockpit's read-only copy of the package and holds only its `skills/`,
  with files that aren't executable, so the script lives in a skill's
  folder and is called with `sh`
  (`sh {{package.folder}}/skills/<skill>/backlog.sh done …`). Nothing is
  copied into the run folder. Release items still does nothing when the run never
  picked anything.
- **A copied workflow copies the script too.** A project may copy
  Backlog 2 Shipped into its own package to add steps ("Your own steps"
  in the contract), and `{{package.folder}}` is then that package, not
  this one. So whoever copies a backlog workflow copies the skill
  folder holding `backlog.sh` into their package's `skills/` with it,
  under the same name. The contract and the `write-workflow` format say
  so, and the `write-workflow` skill copies the script when it copies
  such a workflow. A step whose package has no script fails and says
  which file to copy.
- **The copies go.** Add to backlog, marking done and Release items no
  longer carry their own copy of the backlog logic in each workflow
  file. The lane Merge isn't a backlog operation and stays as it is.
- **The docs follow.** `docs/contract.md` describes the script and its
  operations, and shortens the known limit to what is still copied. The
  `write-workflow` format lists `{{package.folder}}` with the other
  variables. `claim.sh` is removed.

Out of scope: a GitHub Issues store, the setting that picks a store, and
syncing files with issues.

## Acceptance criteria
- [ ] `backlog.sh` has `list`, `show`, `add`, `claim`, `release` and
  `done`, and its header says what each takes and prints.
- [ ] No workflow file edits item front matter, renumbers items or
  compares slugs itself; each calls the script through
  `{{package.folder}}`, and no step copies it into the run folder.
- [ ] A backlog workflow copied into a project's own package runs once
  `backlog.sh` is copied with it, and without it fails naming the file
  to copy; the contract and the `write-workflow` format say so.
- [ ] `backlog-add`, `backlog-items` and `backlog-pick` use the script to
  read, file and claim items, with no git commands of their own for it.
- [ ] Two runs claiming the same item: one gets it, the other is told
  who holds it.
- [ ] A run whose item number was taken on the base is renumbered when it
  lands, with its `picks.txt`, `tickets.json` and tickets rewritten; a
  same-slug clash still stops with both files named.
- [ ] A build landing while the base moves ends as one push with the
  merge and the `done` marks together.
- [ ] A failed land leaves the worktree clean on the run's branch, and a
  rejected or stopped run releases only its own claims.
- [ ] A project with an existing `docs/backlog/` works with no change.
- [ ] The workflow files and the skills' front matter still parse.

## Verified by
A test script in this repo that runs every operation against a throwaway
bare remote with two clones, covering the claim race, take-over,
renumbering, the same-slug stop, a base that moves during landing, and
release. By hand: one run each of Idea 2 Backlog, Backlog 2 Shipped and
Idea 2 Shipped in a scratch project, and one rejected at Ship.
