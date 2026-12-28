# Working on agent-sandbox

`asb` makes one rootless Podman sandbox per project for AI coding agents. Read
[README.md](README.md) for what it does, [docs/design.md](docs/design.md) for how,
[docs/design-decisions.md](docs/design-decisions.md) for why, and [docs/notes.md](docs/notes.md)
for test results, before changing anything.

If `.private/CONTEXT.md` exists (the maintainer's notes, not in git), read it first and follow
it: it holds their rules, decisions and open items, and you keep it current.

## Rules

- **Never write into a sandbox's home or `/workspace` from the host.** The agent inside controls
  those folders and can plant a link where you'd write. Write with `write_in_sandbox` /
  `in_sandbox` (as the agent, inside the container). Copy from the host only after `no_links`,
  and prepare mount points only while the sandbox's containers are removed.
- **Never widen what a sandbox can reach** without saying so in the README's security model:
  no new mounts of host paths, no host devices from desktop logins (`/dev/dri`, sound, video), no
  Podman socket, no capabilities.
- **Keep the folder refusals** (`check_project`): home and above, `SENSITIVE`, this repository,
  and linked config.
- **Never copy anything from a sandbox back into the agent cache.**
- **One file, standard library only.** `asb` must run with `/usr/bin/python3` 3.8+ and Podman
  3.4+. Its user-facing messages say what happened and what to do.
- **Keep the docs current with every change:**
  - README (commands, settings, security model)
  - docs/design.md (how it works)
  - docs/design-decisions.md (a new decision or a changed one, with its reason and cost)
  - docs/notes.md (what was tested)
  - `asb help` (the docstring)
  - `completion/asb.bash`

## Testing

- Run `tests/smoke.sh` after changes. It only uses throwaway sandboxes named `asbtest-*`.
- For anything it doesn't cover (agents, Chrome, GPU), test with throwaway sandboxes, and delete
  them afterwards (`asb rm NAME --purge --yes`). Don't touch the user's own sandboxes.
- Rebuild images with `podman build -t localhost/agent-sandbox:latest images/agent`.
  `asb build` also downloads every cached agent again, which takes a while.
