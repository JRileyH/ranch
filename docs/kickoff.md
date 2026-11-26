# Kickoff: corral, one-command local LLM serving for any agent harness

You're starting in an empty directory, `~/code/corral`. This file is the whole brief from an earlier session that surveyed the machine. Read all of it, run the **Check first** items against the installed build, then build. Ask the user before anything listed under **Ask first**.

## What the user wants (condensed)
- Simple commands for listing, launching, aliasing and stopping local llama.cpp models. It should feel like `docker ps` / `docker stop`, with no pile of flags or ports to memorize.
- "Run my coder agent" or "run my suite" should be one short command. After that, opencode (and later other harnesses) should just work, because it finds its model where it already expects it.
- Stay off common dev ports (8080, 3000, 5000, 5173, 8000, 8888, …). Use one reserved block, and make it trivial to see what's running on which port.
- Config must be agent-neutral. It lives in `~/.config/llama/` (respect `$XDG_CONFIG_HOME`), never in `~/.claude` or anywhere Claude-specific, so any agent or plain shell can use it.

## Current machine state (checked 2026-11-26)
- Apple M4 Pro, 48 GB unified memory, macOS (Darwin 25.6), zsh.
- llama.cpp 1.0.0 from Homebrew (build 12359, commit b1b770d90). `/opt/homebrew/bin` has `llama-server`, `llama-cli`, and a `llama` umbrella CLI (`llama serve | cli | download | bench | fit-params | update …`). The umbrella CLI has **no** process management: no ps, stop, or ls.
- `llama-server` supports **router mode**: `--models-preset PATH` (an INI file of per-model presets), `--models-dir`, `--models-max N` (default 4), `--models-memory-margin MiB` (unloads least-recently-used models to keep memory free), `--models-autoload` (on by default), plus `--sleep-idle-seconds` and `--alias`. This is the foundation: one port, many named models, each loaded on demand by the request's `model` field.
- One model is downloaded. It sits in the Hugging Face cache, which is where `-hf` puts models on this build: `~/.cache/huggingface/hub/models--unsloth--Qwen3.8-27B-GGUF/`, containing `Qwen3.8-27B-UD-Q6_K_XL.gguf` (24 GB) and `mmproj-BF16.gguf` (897 MB).
- The last manual run, from shell history:
  ```
  llama-server -hf unsloth/Qwen3.8-27B-GGUF:UD-Q6_K_XL --alias qwen3.8 \
    --jinja -ngl 99 -c 131072 --cache-type-k q8_0 --cache-type-v q8_0 \
    --temp 1.0 --top-p 0.95 --top-k 20 --min-p 0.0 --host 127.0.0.1 --port 8080
  ```
- opencode is at `~/.opencode/bin/opencode`. `~/.config/opencode/opencode.json` currently contains:
  ```json
  { "$schema": "https://opencode.ai/config.json",
    "provider": { "llama.cpp": { "npm": "@ai-sdk/openai-compatible", "name": "llama-server (local)",
      "options": { "baseURL": "http://127.0.0.1:8080/v1" },
      "models": { "qwen3.8-27b": { "name": "Qwen3.8 27B (local)", "limit": { "context": 131072, "output": 32768 } } } } },
    "model": "llama.cpp/qwen3.8-27b", "small_model": "llama.cpp/qwen3.8-27b" }
  ```
  There is also a near-empty `~/.config/opencode/opencode.jsonc`. The opencode model id `qwen3.8-27b` doesn't match the server alias `qwen3.8`. A single-model server ignores the mismatch, but **router mode routes on the name, so the two must match**.
- `~/.zshrc` has nothing llama-related (only opencode's PATH line). Ollama was fully uninstalled; don't bring it back.
- Ports already in use: 80; 5000 and 7000 (macOS Control Center / AirPlay); 5432 and 9000–9002 (OrbStack); random high ephemeral ports. Available tools: `jq` (`/usr/bin/jq`), `go`, `uv`, `node`.

## Decisions already made (don't revisit unless a check below breaks one)
1. **Own repo, not zshrc functions.** Reasons:
   - zsh functions only exist in interactive shells. opencode and other agents spawn non-interactive shells and can't call them, so this has to be an executable on `PATH`.
   - One source of truth has to be rendered into several harness configs (opencode now, others later). That is deploy scripting.
   - A launchd agent plist has to be installed.
   - Tuned per-model settings deserve version history and should carry over to a new machine.
2. **A thin wrapper over native router mode.** Don't reimplement model swapping or proxying. llama-swap was considered and rejected: router mode covers the same ground with no extra dependency.
3. **CLI name `corral`.** It's free on PATH and avoids clashing with the official `llama` binary and with an existing llama.cpp manager project called llamactl. The user can still rename it cheaply.
4. **Implementation: one bash script + jq.** `./install.sh` (or `make install`) symlinks it into `~/.local/bin`, or into `/opt/homebrew/bin` if `~/.local/bin` isn't on PATH. Move to Go only if bash gets truly painful, and say so before switching.
5. **Roles, not model names, are the public interface.** Preset sections are named by role (`coder`, `fast`, maybe later `embed` or `vision`), and each role points at a concrete model. Harnesses reference roles, so changing the model behind `coder` is a one-line edit in one file with no harness changes. Role `coder` is the Qwen3.8 27B Q6_K_XL above, with the sampling, context and KV-cache settings from the history command.
6. **Port block 41100–41199, bound to 127.0.0.1 only.** The router listens on **41100**. 41101–41199 are reserved for anything that later needs its own server. The block sits below the macOS ephemeral range (49152 and up) and away from common dev ports.
7. **An always-on router run by a launchd user agent** (`~/Library/LaunchAgents/<label>.plist` with RunAtLoad and KeepAlive; logs in `~/.local/state/llama/`). An idle router uses almost nothing. Models load on the first request and unload when idle or when memory runs short. The goal: **opencode works with zero commands after install.** `corral up` exists only to preload or warm models.

## Config layout (agent-neutral)
- `~/.config/llama/models.ini` is the llama-server `--models-preset` file, written in llama-server's **native** format. Anything can use it without corral (`llama serve --models-preset ~/.config/llama/models.ini`).
- `~/.config/llama/corral.conf` (or similar) holds the few corral-only settings: port, suites (named groups of roles to preload, e.g. `default = coder`), memory margin, log directory. Anything llama-server understands stays in `models.ini`.
- The repo holds the source-of-truth copies. Install symlinks them into `~/.config/llama/` so edits land in version control. Choose symlink or copy and give a one-line reason.

## Proposed CLI (keep it small; every command shows something useful with no flags)
- `corral ps` is the main reason this exists. It prints a table with:
  - router status, PID and port
  - every role: loaded or not, child PID and port, memory, uptime
  - **any other process listening in 41100–41199**

  It also takes `--json` so agents can parse the output.
- `corral ls`: each configured role, its model, and whether it's downloaded (with size). Also lists GGUFs in the HF cache that no role uses.
- `corral up [role|suite]`: start the router if needed, then preload the role or suite (the default suite if neither is given). Safe to run repeatedly.
- `corral down [role]`: unload one role. With no argument, stop the router (launchd bootout) and free all memory.
- `corral restart`, `corral logs [-f] [role]`.
- `corral pull <role>`: download the role's model (`llama download -hf …`) without loading it.
- `corral alias <role> <hf-repo:quant>`: point a role at a different model by editing `models.ini`.
- `corral open`: open the llama-server web UI on the router port.
- `corral install` / `corral uninstall`: config symlinks, the launchd plist, and harness configs.
- `corral sync` (can be part of install): render harness configs from `models.ini` (see below).
- `corral doctor`: check binaries, that the port is free, that the config is valid, and that harness configs point at the right port and role names.
- `corral help`: short and self-explanatory, so any agent can learn the tool from it.

## Harness integration
- **opencode:** merge into `~/.config/opencode/opencode.json` with jq instead of overwriting it.
  - Set `provider."llama.cpp".options.baseURL` to `http://127.0.0.1:41100/v1`.
  - Make the `models` keys the role names, with context and output limits taken from the presets.
  - Set `model` to `llama.cpp/coder`.
  - Leave every other key alone. Back up the file first and show the user the diff before writing.
- Structure the code so a new harness (Zed, Crush, Aider, Continue, …) is one small render function. Don't build those now.

## Check first, against the installed build
The docs are in the llama.cpp repo at `tools/server/README.md`. Match build 12359 / commit b1b770d90 if you can; this area changes quickly.
1. The exact `--models-preset` INI syntax: what section names mean, how keys map to CLI flags (`hf-repo`, `ctx-size`, `cache-type-k`, `jinja`, sampling settings), whether there's a global defaults section, and whether unknown keys are rejected.
2. The router HTTP endpoints for listing, loading and unloading models (e.g. `GET /models` and the load/unload routes), and the status fields they return. `corral ps` is built on these.
3. Which ports the router gives its child llama-server processes. If they could land on common dev ports, find a way to keep them in 41101–41199, or document the risk.
4. Whether idle models unload automatically: does `--sleep-idle-seconds` apply to each child in router mode? If not, decide how corral unloads idle models (e.g. a TTL) without losing the zero-commands goal.
5. Memory. On 48 GB, the 27B Q6_K_XL (24 GB) plus mmproj plus 131k context with q8_0 KV cache is tight next to anything else. Sanity-check with `llama fit-params`, and set `--models-memory-margin` and `--models-max` conservatively.
6. How long `coder` takes to load cold on the first request, and whether opencode waits that long without timing out.

## Ask first
- Before installing the launchd agent, and before writing `~/.config/opencode/opencode.json` (show the diff).
- Before any git commit or creating a remote.
- If a check shows router mode can't do something one of the decisions depends on.
- Whether to add a short `~/.claude/llama.claude.md` side file that points Claude at `corral help`, imported from `~/.claude/CLAUDE.md` per the user's side-file convention there. Default is no, since `corral help` should be enough for any agent.

## Repo hygiene
- `git init`.
- A README with a ten-line quick start.
- `AGENTS.md` (the cross-agent convention) for agents working on this repo, plus a `CLAUDE.md` that contains only `@AGENTS.md`.
- The script passes shellcheck. A small smoke test is enough (`corral doctor` plus one request to the router through the `coder` role); no test framework.
- Once work is underway, move this file to `docs/kickoff.md` or delete it.

## Done when
- After `corral install`, with nothing started by hand, `opencode` in a fresh terminal talks to `coder` through 127.0.0.1:41100.
- `corral ps` shows at a glance what's running on which port and what's loaded, and `corral down` frees the memory.
- Nothing listens on 8080 or any other common dev port.
- Changing the model behind `coder` takes one `corral alias` (or a one-line edit) and no opencode change.
