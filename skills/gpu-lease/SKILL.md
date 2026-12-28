---
name: gpu-lease
description: Use before running anything on the NVIDIA GPU (CUDA, PyTorch/TensorFlow/JAX on cuda, nvidia-smi, nvcc-built programs, ollama on GPU, GPU benchmarks). The GPU is usually powered off; a GPU lease turns it on for the job and lets it turn off again afterwards. Also use when a CUDA program reports no GPU / "CUDA not available".
---

# GPU leases (in an agent sandbox)

The user's computer normally runs with the NVIDIA GPU **off**. A service on the host turns it
on for compute when someone holds a **lease**, and off again a few minutes after the last lease
ends. Several agents (in this sandbox, in others, or the user) can hold leases at once; the GPU
stays on until the last one is gone. This sandbox reaches the service through a socket of its
own that takes GPU leases and nothing else: you control only whether you need the GPU, never
its power settings.

## Rules

- Get the GPU **only** through `gpu-lease`. Don't look for other ways to reach or tune it.
- Use a **unique key** per job, e.g. `<agent>-<short-task>-<random>`
  (`claude-train-resnet-$RANDOM`). Reusing someone else's key is refused.
- Always give a short `--reason`; the user sees it, so they know what keeps the GPU on.
- Hold the lease only while the GPU work runs. Release it when done.

## Running a job (preferred)

`gpu-lease run` holds the lease exactly as long as the command runs, and releases it when the
command exits, fails or is killed:

```bash
gpu-lease run --key claude-train-$RANDOM --reason "fine-tune model X" -- python train.py --epochs 3
```

- Exit code is the command's own. `2` = the service isn't reachable, `3` = lease refused
  (reason on stderr), both before your command started.
- Inside, `$GPU_LEASE_KEY` holds the key.
- For a long job in the background, wrap the whole job, e.g.
  `nohup gpu-lease run --key K --reason R -- python train.py > train.log 2>&1 &`
- Wrap a whole script rather than each step, so the GPU isn't switched on and off between
  steps.

## Holding it across several commands

When you need the GPU across separate commands (interactive debugging, several short runs),
take a time-limited lease, renew it if work takes longer, and release it:

```bash
gpu-lease acquire --key claude-debug-4711 --ttl 1800 --reason "debugging CUDA kernel"
# ... GPU commands ...
gpu-lease renew   --key claude-debug-4711 --ttl 1800     # before it runs out
gpu-lease release --key claude-debug-4711                # always, when done
```

It expires on its own after the TTL (default 30 min) if you forget, but release it.

## Checking

- `gpu-lease status` lists this sandbox's leases, plus how many are held elsewhere, and says if
  the user's power settings cap the GPU (then tell the user; don't try to change them).
- After a lease is granted, check the GPU: `nvidia-smi -L` or
  `python -c "import torch; print(torch.cuda.is_available())"`.
- The GPU shows up at `/dev/nvidia*` while it's on and goes away when it turns off (CUDA then
  reports no device). Someone else's lease may keep it on for a while; take your own anyway, so
  it stays on for as long as your job runs.

## When it fails

- "this sandbox has no GPU access": tell the user; they can turn it on from the host
  (`"gpu": true` in the sandbox's config.json, then `asb rebuild NAME`).
- Exit code 2: the service on the host isn't running. Tell the user.
- "waiting for a reboot" or "disabled on battery": the user's settings; tell them.
- "loading nvidia failed": a driver problem; report it, with the message, to the user.
