# Notes: tests and agents

Findings from building and testing agent-sandbox (December 2026, Ubuntu 22.04, Podman 3.4.4
and 5.8.11, kernel 6.8, Ryzen laptop with an RTX 4060).

## Tested

Run in throwaway sandboxes. `tests/smoke.sh` repeats the parts that don't need logins, Chrome
or a GPU.

**Isolation:**
- no sudo, `su` fails, CapEff 0, NoNewPrivs 1
- only the project, the home and the read-only folders are mounted
- only the sandbox's own processes are visible
- memory and pids limits are applied
- the internet works, but a service on the host's localhost (Ollama) can't be reached
- files written in the project land on the host owned by the user

**Read-only folders:**
- reading works and writing fails ("Read-only file system")
- no trace is left in the project folder
- a link planted at `~/readonly` while the sandbox was stopped is removed at the next start
- switching between one and several folders works, and empty leftover mount points are cleared

**Ports:**
- a server on `0.0.0.0` inside is reachable at the laptop's `127.0.0.1:PORT`
- a server bound to the sandbox's `127.0.0.1` isn't
- the machine's network address isn't reachable
- conflicts are refused: with another sandbox, with a program already listening, and laptop
  ports below 1024

**Browser:**
- Playwright over CDP opened a page, filled a form and clicked
- the user, through noVNC, typed and clicked in the same page
- stop and start keep the Chrome profile
- `rebuild` adds or removes the browser and the MCP entry

**Agents:**
- all four installed in one sandbox
- each got its notes, the Chrome MCP entry and the `gpu-lease` skill
- a minimal `tools.json` entry (install command and command name only) installed in the
  sandbox at setup

**GPU leases**, with the lease service installed:
- `gpu-lease run` loaded the driver, the device nodes appeared, and `nvidia-smi -L` and a CUDA
  driver-API program worked (context, 256 MiB allocation, managed/UVM allocation, memset)
- other requests were refused
- the sandbox couldn't release a lease it didn't own
- after the last lease ended, the driver unloaded and CUDA in the still-running sandbox
  reported no device
- `--no-gpu` removed the socket and the skill, and `rm` unregistered the sandbox

**A bug found and fixed:** the host used to copy the GPU skill into the sandbox's home with a
plain file copy. That follows links, so an agent could aim the next `rebuild --gpu` at any of
the user's files (shown with a scratch file). Since then, files in a sandbox are written from
inside it.

## Timings and sizes

| | |
|---|---|
| `asb new` without a cache (Claude Code download) | ~75 s |
| `asb new` with Claude Code and Codex cached | ~4.5 s |
| `asb new` with all four agents cached | ~7.5 s (1.3 GB home) |
| Cache sizes | Claude Code 312 MB, Codex 417 MB (npm cache removed), Antigravity CLI 361 MB, Grok Build 231 MB |
| `tests/smoke.sh` | ~25 s on Podman 3.4, ~11 s on Podman 5 |
| `asb new --gpu always` (no agents) | ~15 s |

## Agents

| | Claude Code | Codex | Antigravity CLI | Grok Build |
|---|---|---|---|---|
| Installer | `claude.ai/install.sh` | `npm install -g @openai/codex` | `antigravity.google/cli/install.sh` | `x.ai/cli/install.sh` |
| Program | `~/.local/share/claude` (+ link) | `~/.local/lib/node_modules/@openai/codex` | `~/.local/bin/agy` (single binary) | `~/.grok/bin` → `~/.grok/downloads` |
| Instructions | `~/.claude/CLAUDE.md` | `~/.codex/AGENTS.md` | `~/.gemini/AGENTS.md` | `~/.grok/AGENTS.md` (also reads `~/.claude/`) |
| Skills | `~/.claude/skills` | `~/.codex/skills` | `~/.gemini/config/skills` | `~/.grok/skills` |
| MCP | `claude mcp add --scope user` | `codex mcp add` | `agy mcp add` | `grok mcp add` |
| Login | `/login` (code) | `codex login --device-auth` | `agy login --no-browser` | `grok login --device-auth` |

- **Claude Code:** its settings file `.claude.json` is copied without `machineID`, `userID` and
  `firstStartTime`.
- **Codex:**
  - Its own sandbox works inside the container, both read-only and workspace-write.
  - Its normal login waits for a browser callback on `localhost:1455`, which can't reach the
    container, so use device auth. Publishing port 1455 would also work.
- **Antigravity CLI:**
  - It keeps credentials in the system keyring, which a container doesn't have, so its login is
    untested.
  - The fallback is a Gemini API key: set `"modelProvider": "gemini"` in
    `~/.gemini/antigravity-cli/settings.json` and export `GEMINI_API_KEY`.
- **Grok Build:**
  - Its installer edits `.bashrc` and also installs the commands `agent` and `gork` in
    `~/.grok/bin`.
  - Only the program folders are copied, so `.bashrc` stays clean, and `bin` links
    `~/.local/bin/grok`.

## Podman 5 on Ubuntu 22.04

Ubuntu 22.04 packages only Podman 3.4 (the Kubic repository is gone; 24.04 has 4.9, 26.04 has
5.7). The static build from [podman-static](https://github.com/mgoltzsche/podman-static) (5.8.11,
GPG-signed) works.

**Testing first:** it was run straight from the unpacked archive, before installing. A wrapper
gave it its own `CONTAINERS_CONF`, `CONTAINERS_STORAGE_CONF`, `--root`, `--runroot`, `--tmpdir`
and `--network-config-dir`. Lessons from that:
- **Two Podmans, one lock file:** both versions use the same shared-memory lock file for a user
  (`/dev/shm/libpod_rootless_lock_UID`).
  - Side by side, `podman exec` and container cleanup hung forever on a lock, shown by a Go
    stack dump.
  - With the test copy on file locks (`lock_type = "file"`), `exec` returned in 0.25 s.
  - After replacing 3.4, remove that file, or reboot, so Podman 5 starts with a fresh one.
- **The old `conmon`:** Podman 5 picked up 3.4's `/usr/bin/conmon` (2.0.25) before its own, so
  set `conmon_path` to the bundled one.
- **Runtime and cgroups:** the bundled `crun` has no systemd support, so with systemd's cgroup
  manager it fails. Use the bundled `runc` with `cgroup_manager = "systemd"`:
  - containers get their own systemd scope, as on 3.4
  - memory and pids limits apply
- **What not to install:** skip the bundled `runc` in `/usr/local/bin`, which would shadow
  Docker's (put it in `/usr/local/lib/podman` instead). Skip its `fusermount3`, which isn't
  setuid and would shadow the system one.

**The install:**
1. Remove the old Podman's data first: `podman system reset -f`.
2. Remove the old Podman itself: `sudo apt-mark manual uidmap` (rootless Podman needs it),
   then `sudo apt purge --auto-remove podman`.
3. Install from the verified archive:
   - into `/usr/local/bin`: `podman`, `crun`, `pasta`, `pasta.avx2`
   - into `/usr/local/lib/podman`: the helpers, plus the bundled `runc`
   - into `/usr/local/libexec/podman`: `quadlet`
   - into `/etc/containers`: `policy.json`, `registries.conf` and `seccomp.json`
4. Write this `/etc/containers/containers.conf`:

   ```toml
   [containers]
   seccomp_profile = "/etc/containers/seccomp.json"

   [engine]
   cgroup_manager = "systemd"
   events_logger = "file"
   runtime = "runc"
   conmon_path = ["/usr/local/lib/podman/conmon"]
   helper_binaries_dir = ["/usr/local/lib/podman", "/usr/local/libexec/podman", "/usr/local/bin"]

   [engine.runtimes]
   runc = ["/usr/local/lib/podman/runc"]
   crun = ["/usr/local/bin/crun"]
   ```

5. Delete `/dev/shm/libpod_rootless_lock_$(id -u)`.

The images the test copy had built moved over with `podman save -m ... | podman load`, so
nothing had to be built again. On the installed Podman, the smoke test and both GPU modes gave
the same results as below.

**Results on Podman 5.8.11** (unchanged `asb`):
- `tests/smoke.sh`: all 22 checks
- **Browser:** noVNC from the host, and CDP from the agent (opened a page, read its title)
- **GPU, lease mode:** a lease from inside loaded the driver; `nvidia-smi` worked
- **GPU, always on:** `nvidia-smi` and the CUDA driver API (`cuInit`, 1 device) worked, with
  the usual uid, no capabilities and no new privileges
- **Network (pasta):**
  - the host's 127.0.0.1-only services: not reachable
  - services on all of its addresses: reachable through `host.containers.internal`.
    `--map-guest-addr none` didn't stop that; they stayed reachable through the Docker bridge
    address. 3.4 had the same exposure through the LAN address.
  - internet: works, over IPv4 and IPv6
  - published ports: still need servers on 0.0.0.0

**Also found:** login shells reset PATH from `/etc/profile`, and asb's tmux terminals are login
shells, so lease mode's `/usr/local/nvidia/bin` (and `nvidia-smi`) was missing there. Fixed with
a `profile.d` script in the image.

The decisions behind the design, the alternatives we compared and the open ideas are in
[design-decisions.md](design-decisions.md).
