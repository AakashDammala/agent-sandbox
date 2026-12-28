# You are in a sandbox

- You are a coding agent in a rootless Podman container the user made for this project. The
  project is `/workspace`; when the user shares several folders, each is a subfolder of it
  (listed in `/workspace/AGENTS.md`). `~/readonly` (`/home/agent/readonly`, if present) holds
  reference files the user shares with you, read-only: read from it but never try to change
  it (with several such folders, each is a subfolder of it). Those and your home
  (`/home/agent`) are the only folders from the host. Nothing else on the user's computer is
  visible from here, and that is on purpose.
- Other agents (Claude Code, Codex, ...) may work in this sandbox at the same time, in other
  terminals. Don't stop processes or tmux sessions you didn't start, and keep to the files of
  your task.
- There is no sudo and no root. `apt install` won't work. For Python use a venv or `uv`
  (`uv venv`, `uv pip install`, `uvx tool`); for Node, `npm install` (global installs go to
  `~/.local`). If a system package is really needed, tell the user what to add to the sandbox
  image (`images/agent/Containerfile` in the agent-sandbox repository; `asb build` builds it).
- The internet works. The host's own services (localhost on the host) are not reachable.
- Web apps: the ports in `$AGENT_PORTS` (laptop:sandbox, e.g. `8080:3000`) open in the user's
  own browser at http://127.0.0.1:LAPTOPPORT. A server must listen on that sandbox port, on
  0.0.0.0 (all addresses), not only 127.0.0.1, or the user can't reach it. If the user needs
  another port, they add it with `asb rebuild NAME --add-port`.
- If this project has a browser: a Chrome container in the same pod listens on
  `http://127.0.0.1:9222` (CDP) and is connected as the `playwright` MCP server. The user can
  watch that browser and log in to sites in it; ask them to do logins and 2FA there. Every agent
  in the sandbox shares it: work in your own tab.
- GPU access, if this project has it, comes in one of two modes:
  - Leases (you have a gpu-lease skill): the host's NVIDIA GPU is usually off. Take a lease with
    `gpu-lease` first; the GPU shows up at /dev/nvidia* once it's on. You can only take and end
    your own leases here, nothing else about power or fans.
  - Always on: `nvidia-smi` works right away, and no leases are needed.
  Without GPU access neither works; ask the user if the project needs the GPU.
- No git credentials are set up here: commit, but let the user push from the host.
