---
status: ready
kind: bug
area: workflows
blockedBy: [010]
added: 2026-12-18
---

# 011 · Workflow docs list only the variables Cockpit accepts

## What to build
`skills/write-workflow/format.md` and `docs/contract.md` list workflow
variables that Cockpit refuses. A workflow using one of them does not
load ("is not a variable a workflow can use"), so the `write-workflow`
skill can write a workflow that fails the moment it is installed.

What Cockpit accepts (`VARIABLES` in `src/shared/workflows/keys.ts` and
`checkVariables` in `routes.ts`, on its `development` branch):
`{{run.folder}}`, `{{run.branch}}`, `{{run.base}}`,
`{{package.folder}}`, `{{<step>.file}}` for a step of the workflow, and
inside a fan-out `{{item.id}}`, `{{item.title}}`, `{{item.file}}`,
`{{item.branch}}` and `{{lane.folder}}`.

- **`format.md` lists those and no others.** Out go `{{project.path}}`,
  `{{<step>.outcome}}`, `{{<step>.files}}`, `{{<step>.answer}}`,
  `{{<step>.title}}`, `{{<step>.preface}}` and `{{item.slug}}`. It says
  that `{{<step>.file}}` is only filled for a step with `writes:`.
- **`docs/contract.md` matches.** Its Variables paragraph drops
  `{{<step>.title}}`, `{{<step>.preface}}` and `{{item.slug}}`, and the
  text that only explains them. The lane branch's name may still be
  described, without calling the slug a variable.
- **Step keys say what the app enforces.** `format.md` gives a pattern
  and five reserved names; Cockpit refuses only a step keyed `end` and a
  key made of digits alone. Keep the advice to start a key with a
  letter, as advice, and name `end` as the one refused key.
- **Nothing else relies on them.** Check the other skills, the README
  and the workflow files for the removed variables and for advice built
  on them, and fix what turns up.
- **The skill checks before it finishes.** `write-workflow` compares the
  variables in the workflow it wrote with the list in `format.md` before
  it reports, so a wrong one is caught there and not at install.

This item changes the docs to fit the app. A variable worth having that
the app lacks is an item for Cockpit, not this one. It waits on item
010 because both edit the variable list in `format.md`.

## Acceptance criteria
- [ ] Every variable `format.md` and `docs/contract.md` name is one
  Cockpit accepts, checked against its `keys.ts` and `routes.ts`.
- [ ] None of the seven removed variables appears in the skills, docs,
  README or workflow files, outside `docs/backlog/`.
- [ ] `format.md` names `end` as the refused step key and no longer
  states a pattern the app doesn't enforce as a rule.
- [ ] The `write-workflow` skill tells its reader to check the written
  workflow's variables against the list.
- [ ] The skills' front matter and the workflow files still parse.

## Verified by
A search of the repo for `{{…}}` whose results are all in the accepted
list. By hand: a workflow written with the `write-workflow` skill that
uses step and lane variables loads in Cockpit.
