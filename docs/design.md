# How agent-sandbox works

`asb` is one Python file (standard library only) that drives rootless Podman. It runs as you,
never as root. This page explains what it creates; [design-decisions.md](design-decisions.md)
explains why.

## Layout

| Path | What |
|---|---|
| `asb` | The command |
| `tools.json` | The agents `asb` can install (see its `_about`) |
| `images/agent/` | The work container image, `localhost/agent-sandbox` |
| `images/chrome/` | The browser image, `localhost/agent-chrome` |
| `skills/gpu-lease/SKILL.md` | The skill given to agents in GPU sandboxes |
| `completion/asb.bash` | Tab completion |
| `install.sh` | Links `~/.local/bin/asb` and the completion |
| `tests/smoke.sh` | End-to-end checks with throwaway sandboxes |

## A sandbox

`asb new NAME` creates a pod, `agent-NAME`, with:

- **`agent-NAME-sandbox`**, the work container. Its image is Node 22 on Debian 12, with tmux,
  ripgrep, fd, jq, uv, python3-venv, the Playwright MCP server and tini, and no sudo. User
  `agent` is uid 1000, which `--userns=keep-id` maps to your uid. It runs `sleep infinity`;
  terminals are `podman exec ... tmux new-session -A -s SESSION`, so they survive detaching.
- **`agent-NAME-chrome`** (optional): Google Chrome on Xvfb with openbox, x11vnc on the pod's
  loopback, and noVNC (websockify) on port 6080, published at `127.0.0.1:PORT` (from 6080 up).
  Chrome listens for CDP on `127.0.0.1:9222` inside the pod. The agents reach it through
  `playwright-mcp --cdp-endpoint http://127.0.0.1:9222`. Chrome runs with
  `--no-sandbox --test-type`: its own sandbox needs user namespaces, which the container
  doesn't allow, and the container is the sandbox.

**Container flags:** both containers run with `--cap-drop all`,
`--security-opt no-new-privileges`, `--pids-limit 4096`, a memory limit (8 GB for the work
container by default, 4 GB for Chrome), your timezone, and a label `agent-sandbox=NAME`.

**Network:** the rootless default: slirp4netns on Podman 3.4, pasta on Podman 5.
- **Internet:** works.
- **The host's own services:** those bound only to the host's `127.0.0.1` aren't reachable.
  Those listening on all of its addresses are, as for any program on the network:
  - on 3.4, through its LAN address
  - on 5, through `host.containers.internal` or another host address

A network allowlist is [still open](design-decisions.md#still-open).

**Mounts in the work container:**

| Host | In the sandbox | |
|---|---|---|
| the project folder | `/workspace` | read-write |
| several project folders | `/workspace/NAME` each, inside the sandbox's own `workspace/` | read-write |
| read-only folders | `/home/agent/readonly` (several: `.../readonly/NAME`) | `:ro` |
| `~/.local/share/agent-sandbox/NAME/home` | `/home/agent` | read-write |
| GPU lease sandboxes only | see [GPU leases](#gpu-leases) | read-only |
| GPU always-on sandboxes only | the GPU's devices and driver files, through CDI (see [GPU always on](#gpu-always-on)) | as CDI gives them |

Nothing else from the host is mounted: no Podman socket, no `/run/user`, no X server, no
`/dev/dri`. Devices that desktop logins grant access to (`/dev/dri`, sound, video) are never
mounted.

## State

Everything about a sandbox lives in `~/.local/share/agent-sandbox/NAME/`. That folder is mode
0700, and the agent can't reach it except for `home/`:

- `config.json`: the settings, the source of truth. `asb` writes it in a fixed order and lists
  every agent in `tools.json` under `"tools"`, so new ones appear to tick. You can edit it by
  hand; every command checks it on load.
- `home/`: the sandbox's `/home/agent`, with the agents, their logins and settings, and tool
  installs.
- `workspace/`: `/workspace` itself, when several folders are shared.
- `chrome/`: the Chrome profile, mounted only into the Chrome container.

The agent cache is in `~/.local/share/agent-sandbox/.cache/TOOL/home`, which no sandbox mounts.

### Noticing changes

**Recording:** the work container carries a label, `agent-sandbox.spec`, holding what it was
made from. That covers memory, Chrome and its port, GPU, folders, ports and read-only folders,
and for GPU sandboxes the list of NVIDIA driver libraries, so a driver upgrade counts as a
change. Keys appear only when a feature is used.

**Applying:**
- **Stopped sandbox:** if the config changed, it is made again at its next start.
- **Running sandbox:** it keeps going, so its sessions don't end. `asb ls` marks it with `*`
  and `asb rebuild` applies the change.
- **Flags:** the flags of `new` and `rebuild` only edit `config.json`, and run the same checks
  as a hand-edited file.

## Installing agents

**Cache:** each agent in `tools.json` with a `keep` list is installed once, by its official
installer, in a throwaway container: the same image, keep-id, no capabilities. The result
goes into the cache. A new sandbox gets a real copy of the `keep` paths. Hard links would let
one sandbox change the program another runs. Nothing is ever copied from a sandbox back into
the cache.

**Settings and links:**
- **Per-install IDs:** settings files are copied without the keys listed in `settings.drop`,
  e.g. Claude Code's `machineID` and `userID`, so each sandbox makes its own.
- **`bin`:** when an agent's program isn't at `~/.local/bin/COMMAND` (Grok's installer uses
  `~/.grok/bin`), `bin` makes a link there.
- **Other installer changes:** only the `keep` paths are copied, so an installer's edits to
  `.bashrc` don't come along.

**Fallbacks:**
- **No `keep`:** the agent is installed in each sandbox by its install command.
- **Cache can't be filled:** e.g. offline; the install command then runs in the sandbox.
- **Updates:** each copy updates itself, and `asb build` refreshes the cache.

**Setup after each (re)build:** `setup_home` runs, from the host but acting inside the
sandbox:
1. Copy the cached agents (`seed_tools`).
2. Run `init-home.sh`, which writes `.bashrc` and `.tmux.conf`, and copies the sandbox notes
   (`images/agent/sandbox-AGENTS.md`) into each agent's instructions file if it's missing.
3. Check each agent with `COMMAND --version`; if one is missing, run its install command.
4. Add or remove the `playwright` MCP server for each agent, matching `"chrome"`.
5. Add or remove the `gpu-lease` skill in each agent's skills folder: only in lease mode.
6. With several folders, write `/workspace/AGENTS.md`, which lists them, and
   `/workspace/CLAUDE.md`, which imports it. The first line is a marker; delete it to keep
   your own text.

## Security decisions

- **Rootless with keep-id.** The agent is an ordinary user with your uid, so files it writes
  stay yours, and agents that refuse to run as root (Claude Code's skip-permissions mode) run.
- **The host never writes into a sandbox's home or workspace.** The agent controls those
  folders and can plant a link where `asb` would write. Files there are written by
  `podman exec` as the agent (`write_in_sandbox`), so a link only reaches what the agent could
  write anyway.
  - Before copying cached agents from the host, `asb` checks that no part of the target path is
    a link (`no_links`).
  - Mount points (`workspace/NAME`, `home/readonly...`) are prepared while nothing of the
    sandbox runs; links found there are removed first.
- **Refused folders**, read-write or read-only:
  - your home folder, `/`, and anything holding your home
  - credential and app-data folders (`SENSITIVE` in `asb`)
  - this repository: an agent that could edit `asb` would escape the next time you run it
  - the real place of any config linked into your home (dotfiles in `~`, everything in
    `~/.config` and `~/.local/bin`): an agent could change what your shell or programs run
  - paths with `:` (Podman can't mount them)
- **Read-only folders live in the home, not `/workspace`.** With one project folder,
  `/workspace` is your real project. A mount point there would appear on the host as an empty
  folder, and git in the sandbox would list the reference files as untracked, so an agent's
  `git add -A` could commit them.
  - A read-only folder can't overlap the same sandbox's writable folders; it could be written
    through them.
  - `~/agent-shared` can't be writable in any sandbox. Other read-only folders may be writable
    in another sandbox, e.g. to read another project's output.
- **Ports bind to `127.0.0.1` only.** Rootless port forwarding delivers to the pod's address, so
  servers must listen on `0.0.0.0` inside.
  - The laptop side must be 1024-65535.
  - It must not be used by another sandbox (stopped ones included) or by a program.

## GPU leases

GPU access is built for a host where the NVIDIA GPU is normally off and a root service turns it
on while someone holds a lease. The sandbox never gets more than leases.

The lease service must provide:

- **Control socket** `/run/laptop-power/socket`. `asb` sends one JSON line,
  `{"op": "sandbox_add", "name": NAME}` (or `sandbox_remove`), and expects `{"ok": true}` or
  `{"ok": false, "error": "..."}`.
- **Per-sandbox socket** `/run/laptop-power/sandbox/NAME/socket`, which takes lease requests
  (acquire, renew, release, status) for that sandbox only and refuses everything else. The
  service keeps it across its own restarts and reboots. The folder is mounted read-only at
  `/run/laptop-power` in the sandbox.
- **Device nodes** in `/dev/laptop-power-gpu`: copies of `nvidiactl`, `nvidia0`, `nvidia-uvm`
  and `nvidia-uvm-tools` while the driver is loaded, removed when it unloads. (Not under `/run`,
  which is mounted `nodev`.) Rootless containers have no device cgroup, so file permissions
  decide access (0666, like the host's nodes).
- **Client** in `/usr/local/lib/laptop-power/laptop_power.py`, which acts as `gpu-lease` when
  run under that name. It is mounted read-only at `/opt/laptop-power`; the image's
  `/usr/local/bin/gpu-lease` wrapper runs it.

**In the sandbox:** the host's NVIDIA driver libraries (`libcuda`, `libnvidia-ml`, ...) and
`nvidia-smi` are mounted read-only into `/usr/local/nvidia`. After each start, `asb` runs
`gpu-setup.sh` as the container's root. Root needs no capabilities for this, since it owns
`/dev` and `/etc` in there. The script:
- links `/dev/nvidia*` into `/dev/laptop-power-gpu`
- runs `ldconfig`

**Result:** the GPU appears in a running sandbox when anyone's lease turns it on and disappears
when the driver unloads, with no restart. Like any process, a sandbox process holding the GPU
open delays the unload.

## GPU always on

With `"gpu": "always"`, `asb` passes the GPU in with CDI, the standard way to give containers
devices:
- **The spec:** before making the containers, `asb` runs `nvidia-ctk cdi generate` into
  `~/.local/share/agent-sandbox/.cdi/nvidia.yaml` and points Podman there with
  `--cdi-spec-dir`.
  - It writes to a temporary folder and moves the file in, since Podman reads every spec in
    that folder.
  - No sudo is needed, and the system's `/etc/cdi` is left alone.
- **The container:** the work container gets `--device nvidia.com/gpu=all`: the device nodes,
  the driver libraries, `nvidia-smi` and an ldconfig hook, all from the spec. The rest of the
  lockdown doesn't change (your uid, no capabilities, no new privileges).
- **Refusals:** `asb` refuses on Podman older than 5 (for `--cdi-spec-dir`), without
  `nvidia-ctk`, or while the driver isn't loaded. A stopped sandbox doesn't start while the
  driver is unloaded.
- **Warning:** on a host that also runs the lease service, `asb` warns that the service may
  turn the GPU off under a sandbox that holds no lease.

## Podman notes

### Podman 3.4 (Ubuntu 22.04)

- The default pod infra image (`k8s.gcr.io/pause`) is retired, so `asb` passes
  `registry.k8s.io/pause:3.9`.
- Unqualified image names don't resolve (no search registries), so every image name is fully
  qualified.
- There's no CDI, so the always-on GPU mode needs Podman 5. Lease mode mounts the device nodes
  and libraries itself and works on 3.4.
- Only the memory and pids cgroup controllers are delegated to users, so there's no CPU limit.

### Podman 5

Tested with the static build from [podman-static](https://github.com/mgoltzsche/podman-static)
on Ubuntu 22.04 (see [notes.md](notes.md#podman-5-on-ubuntu-2204)):
- **Code:** `asb` itself needs no changes between 3.4 and 5. Only the always-on GPU mode needs 5.
- **Networking:** rootless networking is pasta. The sandbox shares the host's addresses and
  gets IPv6. Published ports still need servers listening on 0.0.0.0.
