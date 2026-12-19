---
name: backlog-items
description: The Write backlog items step of Idea 2 Backlog and Idea 2 Shipped. Splits an approved spec into backlog items with their dependencies and files them with the spec on the run's branch through backlog.sh, then writes items.md for the gate; reports READY.
disable-model-invocation: false
---

# Backlog items

You run the Write backlog items step of a Cockpit `Idea 2 Backlog` or `Idea 2 Shipped` run. You ask nothing; the Approve items gate after you is where the user weighs the split. The format is in `format.md` beside this skill. The backlog itself goes through the backlog script, `backlog.sh` beside this skill (`<this skill's folder>/backlog.sh`, `<script>` below), which knows where items live; you never read or write them yourself. The base is the one the prompt names.

## 1. Read
`spec.md` in the run folder, the backlog as it is on the base now, since other sessions add items while a run goes: `sh <script> list <base>` prints the items, one tab-separated line each (number, status, kind, area, blockedBy, added, slug, title, claim, needs, spec), and `sh <script> show <base> <number>` prints one (`show <base> specs/<slug>.md` the spec an item names). Read their numbers and slugs, and any this spec overlaps, depends on or replaces; a `building` one is another run's, neither ready nor done, so leave it alone. Then the code the spec touches.

## 2. Split
Slice the spec as the `to-tickets` skill does: vertical slices, each complete and checkable on its own, each one sitting of work, prefactoring first, `blockedBy` only where an item truly gates another. Every behaviour and acceptance criterion lands in some item. A small spec is one item.

- `blockedBy` names item numbers: the new items' own, and existing items this needs done first.
- `needs` is free text for what isn't an item.
- `status` is `ready`, unless an open question in the spec decides the item: then `idea`, naming the question.

## 3. Write
- Write each item as a draft in `drafts/` in the run folder: a file named `NNN-<slug>.md` in the format, `added:` today, with no `spec:` line (the script adds it). Number from the highest item `list` prints plus one, at least three digits. The numbers are provisional: the step that lands the items renumbers them when the base has taken one meanwhile. It rewrites references it can recognise, so name an item as `014 · <Title>`, `item 014`, `items 014 and 015`, in a `blockedBy` list or by its filename, never as a bare number.
- Copy `spec.md` to `drafts/specs/<spec slug>.md` in the run folder, the spec slug being its title in kebab case. Leave out a `## Backlog items` section: the script ends the spec with one, listing the items it became.
- File them, the spec and every item, in one call; it commits them on the run's branch and pushes nothing:

  ```sh
  sh <script> add <base> --spec <run folder>/drafts/specs/<spec slug>.md <run folder>/drafts/*.md
  ```

  It prints `added NNN · Title` per item, with `(was NNN)` when a number was taken on the base meanwhile and it moved your items on: use the numbers it prints from here, and give your drafts the same ones (filename, heading and references), so a later call starts from them. Each call files the run's whole set, so a revision runs it again with every draft, and what the run filed before and doesn't file again goes.
- A slug is the title in kebab case, so the same slug is most likely the same item filed twice. Look at the slugs `list` prints before you write; the script also prints `same slug: <yours> here and <theirs> on <base>` for an item or spec whose slug is taken there, and files it anyway. Say so in `items.md` under that item (for the spec, under the heading), naming both files: `**Same slug:** 009-<slug>.md is already on the base; landing stops on this until yours is dropped or renamed.` The gate is where the user decides. When the spec's slug is already on the run's branch the script stops: give yours another slug and say so there.
- When the script fails, nothing was filed: fix what it says and run it again.
- Write `items.md` in the run folder, the file the gate shows:

```markdown
# Backlog items · <spec title>

<N> items from `spec.md`, the spec saved with them as `specs/<slug>.md`. The numbers are provisional: landing may move them.

## 014 · <Title>
**Status:** ready · **Kind:** feature · **Blocked by:** none · **Needs:** none
**Delivers:** one or two lines.
```

## When the prompt asks for the run's tickets too
In `Idea 2 Shipped` the run lands the items you wrote on the base right after the gate, then builds them. Then pass `--run <run folder>` to the `add` call, so the script writes `picks.txt` (the items' references, for landing and claiming them; leave it as it is), and also write, in the run folder, what its fan-out reads, exactly as the `backlog-pick` skill describes in its step 4: `tickets/NN-<slug>.md` per item, `tickets.json` (a bare JSON array of `{ id, item, slug, title, blockedBy, file }`, never an object around it) and `tickets.md`, with the numbers `add` printed. Write each ticket in `tickets.md` as `## 01 · 014 · <Title>`. Landing may renumber the items and rewrites only the reference forms step 3 lists, so in `tickets.md`, `tickets/*.md` and `items.md` too never write a bare item number: no item-number table column, no `(014)`. Order overlapping tickets as `backlog-pick` does: when two tickets will clearly touch the same files, the later one is `blockedBy` the earlier. Keep `spec.md` as it is. On a revision from the gate, rewrite them along with the items.

## 4. Back from the gate
Request changes resumes you with the notes in `gate-items.md`: revise the drafts and `items.md` in place, file them again with the same `add` call, and report again.

## 5. Report
Call `report_outcome` with `READY` and a one-line summary ("3 items, 014 to 016 (numbers may move on landing); 015 and 016 need 014").
