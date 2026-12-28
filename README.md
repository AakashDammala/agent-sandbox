# agent-sandbox (`asb`)

One rootless Podman sandbox per project for AI coding agents: Claude Code, Codex, Antigravity
CLI, Grok Build, or any other terminal agent. Each agent sees its project folder, a few
read-only folders you choose, and its own home, and nothing else on your computer. It has no
sudo and no root, and it can't change its own sandbox.

```console
$ asb new site --tools claude,codex      # ~/codes/site, with Claude Code and Codex installed
$ asb site                               # a terminal in the sandbox; run claude or codex there
$ asb site:review codex                  # a second terminal in the same sandbox, running codex
```

## What you get

- **A sandbox per project.** A Podman pod with no root daemon. The agent runs as an ordinary user
  with your uid, so files it writes stay yours. It has no capabilities and can't gain new
  privileges, and it has memory and process limits.
- **Any agent.** `asb NAME` opens a terminal (tmux) in the sandbox and you start whichever
  agent you like. The agents `asb` can install for you are listed in [`tools.json`](tools.json);
  you add others with a few lines. Each is downloaded once, and then a new sandbox takes
  seconds.
- **Several terminals per sandbox.** `asb NAME:TAG` opens another one, e.g. one per agent or one
  per terminal pane. They keep running when you detach.
- **Folders.** One or more project folders, read-write at `/workspace`. Read-only folders at
  `~/readonly`, with `~/agent-shared` as the default for every sandbox.
- **Ports.** Web apps in a sandbox open in your browser at `http://127.0.0.1:PORT`, and only on
  your machine.
- **A browser (optional).** Google Chrome in the sandbox's pod. The agents drive it through the
  Playwright MCP server, and you watch it, click and type in it, and log in to sites through
  noVNC in a normal browser tab.
- **GPU (optional).** Either the NVIDIA GPU always on in the sandbox, or GPU leases: with a lease
  service on the host, agents turn the GPU on for a job and let it turn off afterwards, and
  can't touch anything else. See [GPU](#gpu-optional).
- **Settings in one JSON file per sandbox.** You can edit it freely; `asb ls` shows which
  sandboxes changed, and the next start applies the changes.

## Requirements

- Linux with rootless Podman 3.4 or newer; Podman 5 is recommended, and needed for the
  always-on GPU mode. `sudo apt install podman` gives 3.4 on Ubuntu 22.04 and 4.9 on 24.04;
  [docs/notes.md](docs/notes.md#podman-5-on-ubuntu-2204) shows how Podman 5 was installed on
  22.04. Your user needs subordinate uids in `/etc/subuid` and `/etc/subgid`, which is the
  default for users made by `adduser`.
- For the always-on GPU mode: the NVIDIA driver and the
  [NVIDIA Container Toolkit](https://docs.nvidia.com/datacenter/cloud-native/container-toolkit/latest/install-guide.html)
  (`nvidia-ctk`).
- `/usr/bin/python3` 3.8 or newer (only the standard library).
- bash-completion, for Tab completion (optional).

Tested on Ubuntu 22.04 with Podman 3.4.4 and 5.8.11, kernel 6.8.

## Install

```bash
git clone https://github.com/<you>/agent-sandbox ~/codes/agent-sandbox
~/codes/agent-sandbox/install.sh      # links ~/.local/bin/asb and its Tab completion; no sudo
loginctl enable-linger                 # optional: sandboxes keep running after you log out
```

The images (`localhost/agent-sandbox`, `localhost/agent-chrome`) are built the first time you
need them, or now with `asb build`.

## Use

| Command | What it does |
|---|---|
| `asb new NAME [options]` | Make a sandbox for `~/codes/NAME` (made if missing). Options: `--path DIR` (again for more folders), `--readonly DIR` (again for more; `none`), `--tools claude,codex` or `all`, `--chrome`, `--gpu [lease\|always]`, `--port 3000` or `--port 8080:3000`, `--memory 12g` |
| `asb NAME[:TAG] [COMMAND]` | A terminal in it (tmux; Ctrl+B D detaches). `:TAG` opens another one; `COMMAND` runs first, e.g. `asb site claude` |
| `asb shell NAME [COMMAND]` | A plain shell without tmux, or one command |
| `asb chrome NAME` | Open the sandbox's Chrome in your browser |
| `asb ls` | List sandboxes (state, terminals, browser, ports, folders) |
| `asb start` / `asb stop NAME…` or `--all` | Start or stop sandboxes |
| `asb rebuild NAME…` or `--all` | Make the containers again (new image, changed settings); keeps the home, logins and Chrome profile. Flags edit the settings: `--chrome/--no-chrome`, `--gpu [MODE]/--no-gpu`, `--tools`, `--memory`, `--add-folder/--remove-folder`, `--add-readonly/--remove-readonly`, `--add-port/--remove-port` |
| `asb rm NAME [--purge]` | Remove the containers; `--purge` also deletes the home, logins and Chrome profile. Your folders are never deleted |
| `asb build [--pull]` | Build the images and download the cached agents again |

Inside a terminal: Ctrl+B C opens a new window, N and P switch between windows, S switches
between terminals, `"` and `%` split the screen, and D detaches.

### Settings

Each sandbox keeps its settings in `~/.local/share/agent-sandbox/NAME/config.json`:

```json
{
  "name": "site",
  "folders": ["/home/you/codes/site"],
  "readonly": ["/home/you/agent-shared"],
  "tools": {"claude": true, "codex": true, "antigravity": false, "grok": false},
  "chrome": false,
  "gpu": false,
  "ports": [3000, "8080:5173"],
  "memory": "8g",
  "chrome_port": null,
  "created": "2026-12-28 13:26"
}
```

| Key | Meaning |
|---|---|
| `folders` | Project folders, read-write. One folder is `/workspace`; several are `/workspace/NAME` each |
| `readonly` | Folders the agents can only read. One folder is `~/readonly`; several are `~/readonly/NAME` |
| `tools` | Every agent in `tools.json`, set to `true` to install it. None is installed by default |
| `chrome` | The browser: `true` or `false` |
| `gpu` | `false`, `"lease"` or `"always"` (see [GPU](#gpu-optional)) |
| `ports` | `3000` (laptop 3000 → sandbox 3000) or `"8080:3000"` (laptop:sandbox) |
| `memory` | The memory limit of the work container |

### Agents

`asb` can install these, each from its official installer:

| `tools` key | Agent | Command | First login inside the sandbox |
|---|---|---|---|
| `claude` | Claude Code | `claude` | `/login`, open the link it shows, paste the code back |
| `codex` | OpenAI Codex | `codex` | `codex login --device-auth` |
| `antigravity` | Google Antigravity CLI | `agy` | `agy login --no-browser` |
| `grok` | xAI Grok Build | `grok` | `grok login --device-auth` |

Browser logins that call back to `localhost` can't reach the sandbox, so use these device-code
logins. Each sandbox keeps its own logins.

To add another agent, give it an entry in [`tools.json`](tools.json). An install command and a
command name are enough; the other fields let `asb` copy it from a cache and set up its
instructions file, skills folder and browser connection. Or install an agent by hand inside a
sandbox (`npm install -g ...`, `uv tool install ...`, `curl ... | bash`); the sandbox's home
keeps it.

For every agent it installs, `asb` sets up:
- **Notes** in the agent's instructions file (e.g. `~/.claude/CLAUDE.md`, `~/.codex/AGENTS.md`).
  They say where the agent is, what it can reach, and how ports and the GPU work.
- **Browser connection:** the Chrome MCP server, in Chrome sandboxes.
- **GPU skill:** the `gpu-lease` skill, in sandboxes with GPU leases.

Your own edits to the notes are kept.

### Folders

- **Project folders** are your real folders, so edit them on the host as usual; both sides see
  changes immediately.
- **Read-only folders** appear in the sandbox's home, at `~/readonly`. `~/agent-shared` is shared
  read-only with every sandbox by default, and no sandbox may ever have it writable.
- **Refused folders:** `asb` won't share these, read-write or read-only:
  - your home folder, or anything above it
  - credential and app-data folders (`~/.ssh`, `~/.config`, `~/.local`, ...)
  - this repository
  - any folder holding the real files of config linked into your home, e.g. a dotfiles
    repository that `~/.bashrc` links into. An agent that could change those would change what
    your shell runs.

### Ports

`--port 3000` publishes sandbox port 3000 at `http://127.0.0.1:3000` on your machine. Your
network can't reach it. The server inside must listen on `0.0.0.0`; one bound only to the
sandbox's own `127.0.0.1` can't be reached. A port already used by another sandbox or another
program is refused. Agents see the list in `$AGENT_PORTS`.

### Browser

`--chrome` adds a Chrome container to the pod.
- **The agents** use it through the `playwright` MCP server, which `asb` sets up for each agent.
- **You** use it in your own browser: `asb chrome NAME` opens it through noVNC at
  `http://127.0.0.1:PORT`. You can watch, click, type and log in to sites.
- **Logins:** anything logged in there is usable by the agents. The profile lives outside the
  agent's container.

### GPU (optional)

There are two modes: `--gpu always` or `--gpu lease` (`"gpu"` in config.json). `--gpu` alone
picks lease mode where a lease service is installed, and always-on mode otherwise.

- **Always on:** the NVIDIA GPU is passed in through CDI, so `nvidia-smi` and CUDA work in the
  sandbox while it runs. `asb` describes the GPU with `nvidia-ctk` into its own state folder,
  so no sudo is needed. Requirements:
  - Podman 5 or newer
  - the NVIDIA Container Toolkit
  - the driver loaded

  A driver update counts as a settings change, so the sandbox is made again at its next start.
- **Leases:** for machines where the GPU is normally off, such as laptops. Agents take **GPU
  leases**: the GPU turns on while someone holds a lease, and the sandbox sees `/dev/nvidia*`
  only while it's on.
  - **What it needs:** a lease service on the host that gives each sandbox a socket of its own,
    accepting leases and nothing else. The interface is described in
    [docs/design.md](docs/design.md#gpu-leases).
  - **Not included:** the service it was built against (a laptop power manager) isn't part of
    this repository. Without such a service, lease mode stops with an error and changes
    nothing.

## Security model

**What a sandbox protects:**
- **Files:** the rest of your files. Only the project folders, the read-only folders and the
  sandbox's own home are mounted.
- **No root:** there's no sudo, no capabilities, no new privileges, and the agent has your uid,
  not root.
- **Host services:** services listening on your machine's localhost can't be reached.
- **The sandbox itself:** its settings, the Chrome profile, this tool and your linked config
  are all out of the agent's reach.
- **Ports:** they are published only on `127.0.0.1`.
- **Writes from the host:** `asb` never writes into a sandbox's home or project from the host.
  Files are written from inside, so a link an agent plants can't redirect a write onto your
  files.

**What it doesn't protect:**
- **The internet is open.** An agent can send what it can read (the project, the read-only
  folders, its logins) anywhere. There is no allowlist yet.
- **Your local network is reachable** (printers, NAS, router).
- **Logins in the sandbox's Chrome** can be used by the agents.
- **Containers share your kernel.** A kernel or Podman escape bug would break out; this isn't a
  VM.
- **No CPU limit:** rootless Podman on most systems can only limit memory and processes.

## Why it's built this way

[docs/design-decisions.md](docs/design-decisions.md) tells how the design came about, explains
each decision and its cost, and compares `asb` with other agent sandboxes (Anthropic's
sandbox-runtime, Docker Sandboxes, OpenSandbox, NVIDIA OpenShell, and others). In short, `asb`
is for one person running interactive agents on a Linux workstation: no root daemon, one
command per project, a browser you share with the agent, and GPU leases.

## Development

- `tests/smoke.sh` makes throwaway sandboxes and checks isolation, folders, ports, refusals and
  config changes (about 30 s once the image exists). Your own sandboxes aren't touched.
- [docs/design.md](docs/design.md) explains how it works,
  [docs/design-decisions.md](docs/design-decisions.md) explains why, and
  [docs/notes.md](docs/notes.md) has test results and per-agent notes.
- [AGENTS.md](AGENTS.md) has the rules for coding agents working on this repository.

## License

[MIT](LICENSE)
