---
name: modal-project
description: Shell helpers and debugging patterns for querying live Modal state from Claude Code. Use when debugging a failed Modal run, inspecting running containers, checking volume outputs, or diagnosing deployment issues. Triggers when live Modal state becomes contextually relevant — not as a starting point for every Modal task.
---

# Modal Workspace

Shell helpers for querying live Modal state, and patterns for agentic debugging.

## Activation

Source the helpers when this skill triggers:

```bash
source <skill-dir>/assets/helpers.sh
```

Where `<skill-dir>` is the directory containing this SKILL.md. After sourcing, all `m*` functions are available in the current shell session.

If the project doesn't use `uv`, redefine `_m()` after sourcing: `_m() { modal "$@"; }`

## When to use

Most Modal work is pre-deployment: reading source code, writing functions, configuring images. These helpers are for **querying live state when it becomes contextually relevant** — a run failed, a container is misbehaving, you need to check what landed on a volume.

**Read the project's Modal source code first.** It tells you app names (`modal.App("...")`), volume names and mount paths, secrets, GPU configs, image definitions, and entrypoints. All entity names are passed as explicit arguments to these helpers — the source code is the single source of truth.

## Helpers

| Function | Purpose |
|----------|---------|
| `menv` | Active environment name |
| `ma PATTERN` | List apps matching pattern |
| `ma-recent [PATTERN]` | Apps from last 24h only |
| `ma-running` | Currently running apps |
| `ma-logs APP` | Stream app logs (timestamps) |
| `ma-tail APP [N]` | Last N lines of app logs (default 100) |
| `ma-history APP` | Deploy version history |
| `ma-stop APP` | Stop an app |
| `mc [PATTERN]` | List running containers |
| `mc-id [PATTERN]` | Container IDs only (for piping) |
| `mc-logs ID` | Stream container logs |
| `mc-exec ID CMD` | Exec into running container (use `--` before flags, e.g. `mc-exec ID -- ps -eLf`) |
| `mc-stop ID` | Stop container |
| `mvol-dir VOLUME [PATH]` | List volume contents at path |
| `mvol-tree VOLUME [PATH]` | Recursive volume listing |
| `mvol-get VOLUME REMOTE [LOCAL]` | Download from volume |
| `mstatus [PATTERN]` | Recent apps + running containers |
| `mrun-tail FILE ARGS` | Spawn detached run, extract app ID, tail logs |

## Spawn and detach

Entrypoints that use `.spawn()` require `modal run -d` (detached mode) — without it, the local entrypoint exits and tears down the spawned function. `mrun-tail` handles this: it runs detached, extracts the app ID from spawn output (`ap-...`), and immediately streams `modal app logs APP_ID`.

**Important:** `ma-tail` works for deployed apps but not for `modal run` apps. For `modal run` apps, use the app ID with `modal app logs` (which is what `mrun-tail` does automatically).

## Debugging patterns

**Ephemeral container** (default) — use when the image provides sufficient context:

```bash
uv run modal shell file.py::function -c 'CMD'
```

**Live container attach** — use when runtime state is expensive to reproduce (loaded weights, warmed server, mid-training):

```bash
mc-id myapp                              # find the container
uv run modal shell CONTAINER_ID -c CMD   # attach
```

Rule of thumb: if reproducing the debuggable state takes >30s of setup, attach to a live container.

**Diagnosis sequence** (when a run failed or something looks wrong):

1. `ma-tail myapp 200` — check the end of logs first
2. `mc-id myapp` — is a container still alive?
3. `mc-exec ID CMD` — inspect live state if so
4. `mvol-dir myvolume /outputs` — check volume outputs
