# Contributing to Cockpit Skills

Thanks for helping. Cockpit Skills is free and MIT-licensed: anyone may use, fork and release it.

## Before you start

- **Ideas and bugs** go in a GitHub issue first, so we can agree on the change before you spend time on it. The maintainers turn accepted ideas into backlog items in `docs/backlog/`.
- **Security issues** never go in a public issue. See `SECURITY.md`.
- Read `docs/contract.md` for what a skill and a workflow promise Cockpit, and the README for how the workflows fit together.

## What a change looks like

- **A skill** is a folder in `skills/` with a `SKILL.md`: YAML front matter (`name`, `description`), then the instructions one step follows.
- **A workflow** is a YAML file in `workflows/`; `cockpit.yaml` names the package and its roles.
- Skills and workflows stay generic. Anything that only fits one project belongs in that project's own skillset.
- Check that every `SKILL.md` front matter, workflow and `cockpit.yaml` you changed still parses as YAML. A `: ` inside an unquoted value is the usual mistake.
- Changed `skills/backlog-items/backlog.sh`, or a workflow step that calls it? Run `sh tests/backlog-test.sh`, which tests both against throwaway git remotes.
- Try the change in Cockpit: install your branch with **Install from GitHub** and run the workflow or skill it touches.

## Sending a change

1. Fork the repo and make a branch from `main`.
2. Keep the change small and focused on one thing.
3. Sign off every commit (see below).
4. Open a pull request into `main` and fill in the template.

`main` is protected: a pull request needs one maintainer's approval before it can merge.

The maintainers (Chris Humboldt, Paul King) push their own work straight to `development`, the long-running branch for active development. Everyone else sends changes as above.

## Sign off your commits (DCO)

Cockpit Skills uses the [Developer Certificate of Origin](https://developercertificate.org/). By signing off a commit you certify that you wrote it, or otherwise have the right to submit it under the project's license. Sign off with `-s`:

```sh
git commit -s -m "Your message"
```

That adds a line like this to the commit message, using your git name and email:

```
Signed-off-by: Your Name <you@example.com>
```

Forgot? `git commit --amend -s` fixes the last commit, and `git rebase --signoff main` fixes every commit on your branch. Pull requests with unsigned commits can't be merged.

## License

By contributing, you agree that your contributions are licensed under the MIT License in `LICENSE`. You keep the copyright to your own work.
