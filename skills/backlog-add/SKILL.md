---
name: backlog-add
description: "Add an item to the project's backlog (docs/backlog/) from a few words in the chat, without a workflow: for small, clear changes such as a UX fix or a shortcut. Writes the item and files it on the base branch with the backlog script, which pushes it. Use when asked to 'add to the backlog', 'note that for later' or 'file that'."
disable-model-invocation: false
---

# Backlog add

You add one or more items to the backlog straight from the conversation. Use this for small, clear things. When an idea needs questions answered, a design or a spec, say so and suggest the `Idea 2 Backlog` workflow instead.

## 1. Read
The format, in `format.md` beside the `backlog-items` skill. The backlog itself goes through the backlog script, `backlog.sh` in that skill's folder (`<this skill's folder>/../backlog-items/backlog.sh`, `<script>` below), which knows where items live: `sh <script> list <base>` prints the items on the base, one tab-separated line each (number, status, kind, area, blockedBy, added, slug, title, claim, needs, spec), and `sh <script> show <base> <number>` prints one. Read the items this overlaps or depends on, and enough code to name where the change goes. A `building` item is claimed by a run (neither ready nor done): leave it as it is.

Get the base with `sh <script> base`: a session in its own Cockpit worktree files to the original branch that Cockpit recorded when it made the worktree. Other checkouts file to their own branch, so a project checked out on `beta` files to `beta`. If the command refuses, report its message and file nothing.

## 2. Ask only what you must
If the person's words leave the behaviour unclear, ask one short question. Otherwise write it. Set `status: ready` when it's clear enough to build, `idea` when it isn't, and say why in the item.

A slug is the title in kebab case, so an item on the base with the same one (the slug column of `list`, whatever its number or status) is most likely the same idea filed twice. Before you write yours, ask whether it is a duplicate, naming that item: if it is, don't file it; if the two really differ, give yours a title and slug that say how.

## 3. Write and file, without touching the person's checkout
Write each item in a new temporary folder outside the checkout (`mktemp -d`), as a file named `NNN-<slug>.md` in the format, `added:` today. Number from the highest item `list` prints plus one; when you add several, name each other as `014 · <Title>`, `item 014` or in a `blockedBy` list. Then file them in one call:

```sh
sh <script> add <base> --push <folder>/NNN-<slug>.md …
```

The script files them on the fetched base through a temporary worktree and pushes, never touching the checkout, and copies the format in as the backlog's `README.md` when there is none yet. Other sessions add items too: when a number was taken meanwhile, it gives your items the next free numbers in their order and rewrites the references between them, and when the push is refused because the base moved, it files again on the moved base. It prints `added NNN · Title` per item, with `(was NNN)` when the number moved. When the base has an item with the same slug it stops, pushing nothing, and names both (`same slug: …`): ask about the duplicate as in step 2, and run it again with the new title and slug if the two really differ. When it fails any other way, nothing was filed: say what it printed.

## 4. Say what you added
One line per item: its number as filed, title, status, and `blockedBy` / `needs` when set.
