# Design decisions

How agent-sandbox came to be the way it is: what we wanted at each step, what we considered,
and why we chose what we did. It's a tool for one person running interactive coding agents on
a Linux workstation or laptop, so the choices favour safety by default, little setup and quick
daily use over features for teams or fleets. For how the pieces work, see
[design.md](design.md); for test results, [notes.md](notes.md).

## How we got here

**1. The starting point.** We wanted to let coding agents (Claude Code, at first) work on
several projects without trusting them with the whole computer:
- each agent sees only its project folder
- no sudo, but internet access
- one project also needs a real browser
- setting up a sandbox for a new project takes one short command

The first questions were Docker or something else, whether the browser needs its own container
and a GUI, and what Playwright brings.

**2. Rootless Podman, a pod per project.** Docker was the obvious choice, but on Linux its
`docker` group is equivalent to root, and we had just left it for that reason. Rootless Podman
gives the same images without a root daemon, and its pods give a project several containers
that share `localhost` and nothing else. So the browser became a second container in the pod:
Chrome on a virtual screen, driven by the agent over CDP through the Playwright MCP server. No
GUI is needed on the host.

**3. Sharing the browser with a human.** Watching wasn't enough. We wanted to fill in a form or
press a button in the agent's browser ourselves, e.g. to log in. noVNC in a normal browser tab
gives you the same Chrome the agent drives, published only on `127.0.0.1`.

**4. Logins per project.** Mounting our host credentials into every sandbox would hand them to
every agent, so each sandbox logs in on its own.

**5. The GPU, without handing it over.** Agents sometimes need the NVIDIA GPU, but on a laptop
it's kept off to save battery. The host already ran a power service that turns the GPU on while
someone holds a lease. Rather than passing the GPU into containers, we gave each GPU sandbox a
socket of its own that accepts leases and nothing else. While the driver is loaded, the device
nodes are mirrored into a folder the sandbox mounts, so the GPU appears and disappears in a
running sandbox without a restart. Like the browser, it's a capability turned on or off per
sandbox in its settings file.

**6. Making it fast.** The first version took about two minutes to create a sandbox, almost
all of it downloading Claude Code. Now each agent is downloaded once into a cache, and every new
sandbox gets its own copy in a few seconds. The copies aren't shared files, so one sandbox can't
change another's program.

**7. A security review.** Looking for ways out, we found one: `asb` copied a file into a
sandbox's home from the host, and a link planted by the agent could have aimed that write at any
of our files. That fix became a rule: the host never writes into folders an agent controls.

**8. Comparing with existing tools.** Before going further we compared it with OpenSandbox,
Docker Sandboxes, NVIDIA OpenShell, Anthropic's sandbox-runtime and several community
projects ([below](#alternatives-we-looked-at)). None fit the combination we needed:
- no root daemon on an Ubuntu 22.04 machine with Podman 3.4
- one command per project
- a browser shared with the agent
- GPU leases

The comparison did show the one thing we lack: a network allowlist.

**9. More than one agent and more than one folder.** Real work needed two agents in the same
project at once (one writing, one reviewing), and projects that span several repositories. Each
terminal became a tmux session, and several folders became `/workspace/NAME`.

**10. Any agent, not just Claude Code.** At that point `asb` was a launcher for one agent. It
became a tool that just opens terminals, with the agents it can install described as data in
`tools.json`. Codex followed, then Antigravity CLI and Grok Build, without code changes beyond
generic hooks for notes, skills and the browser connection. We also decided that nothing is
installed unless a sandbox's settings ask for it.

**11. Dev servers.** Agents build web apps, so ports are published to `127.0.0.1` on request.
Testing showed that a server bound only to the sandbox's own `127.0.0.1` can't be reached, so
the notes given to agents tell them to listen on `0.0.0.0`.

**12. Reference files.** We wanted one folder of reference material every sandbox can read and
none can change:
- At first it was `/shared`, the same for all.
- Then it became a per-sandbox `readonly` list in the settings.
- Then it moved into the sandbox's home, after we noticed what mounting it inside the project
  would do (decision 10 below).

**13. Its own project.** The sandbox code grew up inside a personal dotfiles repository, which
it refused to share by name: an agent able to edit dotfiles escapes the next time you open a
terminal. Moving it into its own public repository turned that special case into a general rule:
never share a folder holding the real files of config that's linked into your home.

**14. Podman 5, and the GPU always on.** Machines without a lease service needed the GPU passed
in directly. CDI, the standard way, needs a newer Podman than Ubuntu 22.04 ships. So before
installing anything, we ran a static Podman 5 build next to the system's 3.4, with its own
storage, and tested `asb` on it. Two problems turned up:
- the two Podmans shared a lock file and deadlocked
- Podman 5 hung on the old system `conmon`

With those understood, `asb` ran unchanged on Podman 5. The always-on mode came on top of that:
`asb` describes the GPU with `nvidia-ctk` into its own folder, so it needs no sudo.

## The decisions

### 1. Rootless Podman, not Docker

**Decision:** Every sandbox is a rootless Podman pod, run by your own user.

**Why:**
- No root daemon is involved.
- On Linux, being in the `docker` group is equivalent to having root, which is what an agent
  sandbox should avoid.
- Podman pods let a browser container sit next to the work container with a shared
  `localhost`, and nothing else.

**Cost:**
- Older Podman releases (3.4 on Ubuntu 22.04) need workarounds:
  - an explicit pause image
  - fully qualified image names
  - no CDI for GPUs, so the always-on GPU mode needs Podman 5
- Podman 5 isn't packaged for Ubuntu 22.04; a static build works (see notes.md).
- Rootless cgroups on most systems delegate only memory and process limits, so there's no CPU
  limit.

### 2. A container per project, not a process sandbox or a VM

**Decision:** Each project gets its own pod with its own home folder that persists.

**Why:**
- Agents need somewhere to keep their logins, settings, caches and the tools they install,
  separate from yours.
- A container gives each project that home. A browser can run next to it, and the image is a
  normal Linux system where `npm`, `uv` and `git` just work.
- Process sandboxes such as bubblewrap or Anthropic's sandbox-runtime are lighter, but they
  run the agent against your real home and tools.
- VMs isolate more strongly, but they are heavier to run and to share folders with.

**Cost:** Containers share the host kernel, so a kernel or runtime escape bug would break out.
The README's security model says so.

### 3. The agent runs with your uid

**Decision:** The pod uses `--userns=keep-id`: the agent is uid 1000 inside, which maps to your
uid outside. It has no capabilities and can't gain new privileges.

**Why:**
- Files the agent writes in your project stay owned by you.
- Agents that refuse to run as root (for example Claude Code's skip-permissions mode) work.

**Cost:** If something escaped the container, it would land as your user, not as an unused
uid. That's still better than the root daemon Docker uses.

### 4. `asb` opens terminals; you start the agent

**Decision:** `asb NAME` opens a tmux terminal in the sandbox, and `asb NAME:TAG` opens more.
`asb` doesn't launch or wrap any particular agent.

**Why:**
- New coding agents appear all the time.
- Any terminal agent works the same way, and several can work in one sandbox at once, e.g.
  Claude Code writing code while Codex reviews it.
- tmux sessions keep running when you detach.

**Cost:** `asb` can't add agent-specific conveniences around a session; those live in each
agent's own settings.

### 5. Agents are declared in `tools.json`, and none is installed by default

**Decision:** `tools.json` describes each agent `asb` can install: its installer, what to copy,
where it reads instructions, its skills folder, how to add an MCP server, and how to log in. A
sandbox gets only the agents its `config.json` sets to `true`.

**Why:**
- Adding an agent means adding data, not code. An install command and a command name are
  enough to start with.
- Not installing anything you didn't ask for keeps sandboxes small and their contents
  intentional.

**Cost:** Agent-specific facts in `tools.json` can go stale when an agent changes its layout.

### 6. Each sandbox logs in on its own

**Decision:** Agents log in inside each sandbox, using device-code logins. Your host
credentials are never mounted.

**Why:**
- A compromised or confused agent can only use the logins of its own sandbox.
- You can use different accounts for different projects.

**Cost:** You log in once per sandbox and agent.

### 7. Download once, copy into each sandbox

**Decision:** Each agent is installed once, by its official installer, in a throwaway
container. New sandboxes get their own real copy, and each copy updates itself.

**Why:**
- Creating a sandbox went from about 75 seconds to a few.
- Copies aren't hard links or a shared folder, so one sandbox can't change the program
  another runs.
- Nothing is ever copied from a sandbox back into the cache, so a sandbox can't poison it.

**Cost:** Disk space: 230 to 420 MB per agent per sandbox.

### 8. The host never writes into folders an agent controls

**Decision:** Files in a sandbox's home or `/workspace` are written from inside the sandbox,
as the agent. Mount points are prepared only while nothing of the sandbox runs, and links found
there are removed first.

**Why:** An agent can plant a link where the host is about to write. An earlier version copied
a file into the sandbox's home from the host, and a planted link could have aimed that copy at
any of your files. Written from inside, a link reaches only what the agent could write anyway.

**Cost:** Setup goes through `podman exec`, which is slower and wordier than plain file
operations.

### 9. Some folders are never shared

**Decision:** `asb` refuses to share, read-write or read-only:
- your home folder and anything holding it
- credential and app-data folders
- its own repository
- any folder holding the real files of config that's linked into your home, such as a dotfiles
  repository that `~/.bashrc` points into

**Why:**
- An agent that can edit `asb` escapes the next time you run it.
- An agent that can edit what `~/.bashrc` points to escapes the next time you open a terminal.
- Detecting linked config covers dotfiles repositories without you listing them.

**Cost:** Occasionally a folder you meant to share is refused; the message says why.

### 10. Read-only folders appear in the sandbox's home

**Decision:** Read-only folders are mounted at `~/readonly` (several: `~/readonly/NAME`), not
under `/workspace`. `~/agent-shared` is shared read-only with every sandbox by default.

**Why:** With one project folder, `/workspace` is your real project. A mount point there would
leave an empty folder in your project, and git inside the sandbox would show the reference
files as untracked, so an agent running `git add -A` could commit them into your repository.
`~/agent-shared` may never be writable in any sandbox, so no agent can change what the others
read.

**Cost:** The read-only files are outside the project folder, so some agents may ask before
reading them, and the sandbox notes tell agents where they are.

### 11. Settings live outside the project, in one JSON file

**Decision:** Each sandbox's settings, home and browser profile live in
`~/.local/share/agent-sandbox/NAME/`. `config.json` there is the source of truth. You can edit
it, and the command-line flags only edit it.

**Why:**
- The agent can't change its own sandbox, because none of this is mounted except the home.
- One readable file per sandbox is easier to check than a set of flags.

**Change detection:** a label on the container records what it was made from:
- A stopped sandbox is made again with the new settings at its next start.
- A running one is only marked in `asb ls`, because applying a change ends the sessions in it.

**Cost:** Settings aren't versioned with the project.

### 12. Ports are published only on `127.0.0.1`

**Decision:** Each published port is reachable from your machine only. The laptop side must be
1024 or higher and not already in use.

**Why:** A dev server in a sandbox should open in your browser, not on your network.

**Cost:** Servers inside must listen on `0.0.0.0`. Rootless port forwarding delivers to the
pod's address, so a server bound to the sandbox's own `127.0.0.1` isn't reachable.

### 13. The browser is its own container, shared with you

**Decision:** Chrome runs in a second container in the pod. Agents drive it over the Chrome
DevTools Protocol, through the Playwright MCP server, and you use the same browser through noVNC
in a normal browser tab.

**Why:**
- You can watch what the agent does, log in to sites for it, and take over when it gets stuck.
- The Chrome profile lives outside the work container.

**Cost:**
- Anything logged in there is usable by the agents.
- Chrome runs without its own sandbox, because that needs user namespaces the container
  doesn't allow; the container is the sandbox.

### 14. GPU access: leases where the GPU sleeps, passthrough elsewhere

**Decision:** There are two modes. `--gpu` alone picks lease mode where a lease service is
installed.
- **Lease** (`"gpu": "lease"`): agents can take **leases** from a service on the host, through
  a socket of the sandbox's own that accepts nothing else. While the driver is loaded, the
  NVIDIA device nodes are mirrored into a folder the sandbox mounts, so the GPU appears and
  disappears in running sandboxes.
- **Always on** (`"gpu": "always"`): the GPU is passed in through CDI. `nvidia-ctk` describes
  it into `asb`'s own state folder.

**Why:**
- **Laptops:** the discrete GPU is best kept off. A lease turns it on for a job and lets it
  turn off afterwards. The agent gets exactly that power and nothing else: it can't change power
  settings, can't end other leases, and doesn't need a restart.
- **Desktops and servers:** the GPU is on anyway, and CDI is the standard, maintained way to
  pass it in. A spec per user avoids sudo and leaves `/etc/cdi` alone.

**Cost:**
- Lease mode needs a lease service on the host, which isn't part of this repository.
- Always-on mode needs Podman 5 and the NVIDIA Container Toolkit.
- On a machine with a lease service, the GPU can be turned off under an always-on sandbox,
  so `asb` warns there.

### 15. The internet stays open, for now

**Decision:** Sandboxes can reach the internet freely, and your local network too.

**Why:** Agents need package registries, documentation, APIs and their own services. An
allowlist that is too tight makes them useless, and a good one needs a filtering proxy.

**Cost:** An agent can send whatever it can read anywhere. That's the biggest gap compared with
some alternatives. A per-sandbox allowlist through a proxy in the pod is the planned fix.

### 16. One Python file, standard library only

**Decision:** `asb` is a single Python 3 file with no dependencies, driving the `podman`
command.

**Why:**
- A security tool should be easy to read and audit.
- Installing is just a symlink, and it runs with the system Python.

**Cost:** One file of about 1,200 lines; adding features means keeping it tidy.

## Alternatives we looked at

As of December 2026; check their docs for current details.

| Tool | What it is | Why we didn't use it |
|---|---|---|
| [Anthropic sandbox-runtime](https://github.com/anthropic-experimental/sandbox-runtime) and [Claude Code's sandboxing](https://code.claude.com/docs/en/sandboxing) | Process-level sandbox (bubblewrap on Linux) with a network allowlist | Lighter and with better network control, but the agent runs against your real home and tools; no persistent per-project environment, shared browser or GPU leases |
| [Docker Sandboxes](https://docs.docker.com/ai/sandboxes/) | Docker's sandboxes for coding agents, with network policies | Needs Docker; on Linux that means a root daemon and a root-equivalent group |
| [OpenSandbox](https://github.com/opensandbox-group/OpenSandbox) | A platform and SDK for running many sandboxes from programs, with egress controls and gVisor or Kata options | Built for running agents in bulk on Docker or Kubernetes, not for one person opening a project; needs Docker |
| [NVIDIA OpenShell](https://github.com/ai-openshell/openshell) | Policy-driven agent sandboxes | Its requirements didn't match an Ubuntu 22.04 workstation; no on-demand GPU that stays off |
| Community Claude Code sandboxes ([claude-sandbox](https://github.com/textcortex/claude-code-sandbox), [agentbox](https://github.com/tsilva/agentbox), ...) | Docker wrappers for one agent | Mostly Docker-based and tied to one agent |
| Dev containers | Editor-centred development environments | Not designed to keep the agent away from the host |

What we took from them: network allowlists matter (see below), and stronger runtimes (gVisor,
microVMs) are worth offering for untrusted code.

## Still open

- **Network allowlist per sandbox:** a filtering proxy in the pod, with allowed sites listed in
  `config.json`. Paused: real enforcement needs the work container cut off from the network
  except through the proxy, which pods (one shared network per pod) make awkward. Pasta in
  Podman 5 doesn't help by itself: turning off its route to the host still left the host
  reachable through its other addresses.
- **Stronger isolation:** gVisor or a microVM runtime, for untrusted code. Set aside for now:
  it needs root-installed runtimes and may not work with the browser or the GPU.
