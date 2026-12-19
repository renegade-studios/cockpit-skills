---
name: backlog-pick
description: The Pick items step of Backlog 2 Shipped. Lists the ready backlog items, asks the user which to build, checks blockers, needs and staleness, claims the picked items on the base, and writes the run's tickets, spec.md and picks.txt; reports READY, or NONE when nothing is picked.
disable-model-invocation: false
---

# Backlog pick

You run the Pick items step of a Cockpit `Backlog 2 Shipped` run. You are interactive: the user answers you in the chat. The format is in `format.md` beside the `backlog-items` skill. The backlog goes through the backlog script, `backlog.sh` in that skill's folder (`<this skill's folder>/../backlog-items/backlog.sh`, `<script>` below), which knows where items live: you read, mark and claim items only through it.

## 1. Offer
Offer the items as they are on the base now, not the copy this worktree was cut with. First bring the run's branch up to that base, which has no commits of its own yet: `git fetch -q origin <base> && git merge -q --ff-only origin/<base>` (the base the prompt names). So the run builds on what it offers: an item it marks is the base's copy, and a `done` blocker's code is there. When it can't fast-forward (the local base and the remote's have diverged), say so, write no tickets and report `NONE`. Then list the items with `sh <script> list <base>`: it fetches the base and prints one tab-separated line per item (number, status, kind, area, blockedBy, added, slug, title, claim, needs, spec; `-` for none). Read an item's body with `sh <script> show <base> <number>`, and the spec it names with `sh <script> show <base> specs/<slug>.md`. Ask for the pick as the list below says. Use the session's question card (your `AskUserQuestion` tool) for every other question that is a pick between options or a yes / no, and plain text when the answer needs the user's words. Text typed in a card's Other field is taken as the user's words.

An item that is `status: building` is **held**: a run, here or on someone else's machine, is building it. Its `claim` says who, since when and in which run; show it as "being built by <name> since <date>". A claim naming this run (this run folder's name) is your own: treat that item as `ready`.

**Taking over.** A run that crashed keeps its claim. When the user asks for a held item by number, say who holds it, since when (and how many days that is) and in which run, and ask once, yes / no, whether to take it over. Yes adds it to the pick; keep its `claim` text for step 3. No leaves it held.

- **No `ready` and no held item:** write no tickets and report `NONE` without asking.
- **No `ready` item, some held:** list the held ones with their claims and ask in plain text whether to take one over. None means nothing is picked.
- **Any number of `ready` items, with the `pick_items` tool** (Cockpit's picker card, a checkbox per item): ask with one `pick_items` call, however many items are ready. Each option's `id` is the item number ("014") and its `title` the title; `detail` gives kind and area, then its `needs` and any blockers that aren't done ("needs 014 first"), when set. Held items are options too. Set `held` (the engine won't let a held option be ticked) only for:
  - a held item ("being built by Sam since 2026-12-05");
  - an item with a blocker that isn't done and isn't an option on this card, so it can't be built in this run ("needs 014 first, which isn't ready");
  - an item whose blocker is held ("needs 014 first, which is being built by Sam since 2026-12-05").

  Never hold an item for its `needs`, or for a blocker the user can tick beside it: step 2 asks about those. Put one line on how many `idea` items wait for shaping in the `prompt`, and, when an item is held, that typing its number in the chat takes it over. The ids it answers with are the pick; none ticked means nothing is picked. If the call comes back unanswered, end your turn without asking again: the picks reach you as your next message. Only when the session has no `pick_items` tool, ask as below. Without `pick_items`, an item the card would hold is no option: list it under the question with its reason, and count the 1–4 below without it.
- **1–4 `ready` items, without `pick_items`:** ask with one multi-select question card, one option per ready item. A card needs at least 2 options, so with a single ready item the options are that item ("NNN · Title") and "None". The option's label is the number and title; its description gives kind, area, and `blockedBy` / `needs` when set, marking one whose blockers aren't done ("needs 014 first"). Put one line on how many `idea` items wait for shaping in the question text. The picked options are the pick; ticking "None" means nothing is picked. An answer typed in the card's Other field ("all ux", "1-3") is handled like a typed answer below; typed numbers are backlog item numbers, not card positions.
- **More than 4 `ready` items, without `pick_items`** (a card holds at most 4 options): list them as a numbered list, one line each with the same details, and under it one line on how many `idea` items wait for shaping. Ask in plain text which to build; the answer may be numbers, a range or a filter ("all ux").

## 2. Check the pick
Ask the first three as yes / no cards.

- An item whose blockers aren't done and aren't picked: name them and ask whether to add them.
- An item with `needs`: show it and ask whether it's met.
- An item too thin to build safely (no clear behaviour or acceptance, or plainly bigger than one sitting): say so and suggest shaping it with `Idea 2 Backlog` first, and ask whether to build it anyway.
- Staleness, for each picked item, before any ticket is written. Read the files, symbols and labels it names as they are on `origin/<base>` after a `git fetch`, and what has landed since its `added` date: later backlog items (`done` ones too; a `building` one hasn't landed, so it supersedes nothing yet, but say so) that touch the same thing, and the base's commits on those files (`git log --since=<added> -- <files>`). Flag the item, with one line of evidence, when it is:
  - **Done already**: the base already behaves as the acceptance criteria say.
  - **Superseded**: a later item reverses or replaces it; name that item.
  - **Moved**: a file, symbol or label it names no longer exists or was renamed.

  Ask about each flagged item: build it anyway, drop it from this run, or mark it in the backlog (`status: idea` with a line on why, or `done` with the date when it's already there). To mark one, write its Markdown from `show` to `drafts/NNN-<slug>.md` in the run folder (its number and slug as `list` prints them), change it there, and file it with `sh <script> add <base> --revise <draft>`, which replaces the item in a commit on the run's branch, so the land step merges it in. It refuses an item that is claimed: for one the user is taking over, take the `claim` line out of the draft and add `-t "<claim being taken over>"`. If nothing is left to build, file the mark straight to the base instead (`sh <script> add <base> --revise --push <draft>`, which pushes it), then report `NONE`. A dropped or marked item is left out of the claim, the tickets, `tickets.json` and `spec.md`; only items being built go in them. An item with no flag goes through without a question. This check only reads; it never runs builds or tests.
- Nothing picked, or nothing ready: write no tickets and report `NONE`.

## 3. Claim the pick
Before any ticket is written, claim the items on the base:

```sh
sh <script> claim <base> <run folder> [-t "<claim being taken over>"]... 014 015 …
```

Name the items being built by number, blockers first, and one `-t` per take-over, with the old claim text exactly as `list` prints it. It sets them `building` with your `claim` on the base and pushes that, looking again when the push is refused. It prints `claimed NNN` or `dropped NNN: <why>` per item: tell the user each dropped one and why (someone else claimed or finished it in the meantime, or it needs one that was), and build only the claimed ones. It also writes `picks.txt` in the run folder, the claimed items' references, which the land step marks done and a rejected run releases; leave it as it is. With none claimed, write no tickets and report `NONE`. When the script fails, nothing is claimed: say what it printed and write no tickets.

## 4. Write the run's tickets
In the run folder, in build order (blockers first):
- `tickets/NN-<slug>.md` per item: `# NN: <NNN · title>`, `**Blocked by:**` mapped to the run's ticket ids, then the item's What to build, Acceptance criteria and Verified by.
- `tickets.json`, the ticket set the engine reads: a bare JSON array, never an object around it, one entry per ticket with its item number:
  ```json
  [
    { "id": "01", "item": "014", "slug": "<slug>", "title": "<Title>", "blockedBy": [], "file": "tickets/01-<slug>.md" },
    { "id": "02", "item": "015", "slug": "<slug>", "title": "<Title>", "blockedBy": ["01"], "file": "tickets/02-<slug>.md" },
    { "id": "03", "item": "016", "slug": "<slug>", "title": "<Title>", "blockedBy": ["01", "02"], "file": "tickets/03-<slug>.md" }
  ]
  ```
  `blockedBy` names only earlier ticket ids, each its own string in the list: `["01", "02"]`, never `["01 02"]`, which the engine reads as one ticket that doesn't exist; `file` is relative to the run folder.
- **Order items that overlap.** Lanes build side by side and their merges conflict when two tickets change the same file. For each ticket, note the files and areas it will change (from its What to build and the code it names). When two tickets will clearly touch the same files, make the later one `blockedBy` the earlier (reorder if needed so the blocker comes first), so they build one after another, and put the edge in both `tickets.json` and the ticket's `**Blocked by:**`. Don't add an edge for a loose area match; a real conflict goes back to the lane's Implement step. Say each added edge in the report line.
- `tickets.md`, the human index, as the `to-tickets` skill writes it, each ticket naming its item number.
- `spec.md`, which the build steps read: titled "Build · <item numbers>", then the specs the items name (`show <base> specs/<slug>.md`), each once, and for an item with no spec its own body.

## 5. Report
Call `report_outcome` with `READY` and a one-line summary ("3 items: 014, 015, 016; 016 waits on 014"); say which waits are for overlapping files ("016 waits on 015: both change SkillsView.svelte"). Name any flagged items and what the user chose ("3 items: 014, 015, 016; 017 dropped, already done").
