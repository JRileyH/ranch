# AGENTS.md

Notes for coding agents working on this repo. Users of the tool only need
`corral help`.

## What this is
`bin/corral` is a single bash script (plus `jq`, `curl`, `lsof`, `launchctl`)
that wraps llama.cpp's `llama-server` **router mode**. It adds no model
swapping or proxying of its own: the router already loads, unloads and routes
by the request's `model` field. corral renders config, manages the launchd
agent, and reports status.

## Ground rules
- **macOS `/bin/bash` 3.2.** No associative arrays, `mapfile`, `${x,,}`,
  `|&` or negative array indices. bash collapses consecutive tabs in
  `IFS=$'\t' read`, so TSV fields must never be empty (use `-`).
- **`make lint` (shellcheck) must pass.** Add `# shellcheck disable=...` only
  with a reason next to it.
- **models.ini stays native llama-server format.** Unknown keys make the
  router refuse to start (`option 'x' not recognized in preset`). Anything
  corral-specific goes in `corral.conf`. `corral doctor` checks keys against
  `llama-server --help`.
- **Roles are the public interface.** `models.ini` sections are role names,
  and harnesses only ever see role names. Don't put model names into harness
  configs: `corral alias` must keep working without a `corral sync`.
- **Agent-neutral.** Config lives in `${XDG_CONFIG_HOME:-~/.config}/llama`,
  never under `~/.claude` or another agent's directory.
- **Ports.** The router uses 41100; 41101–41199 are reserved. Never default to
  a common dev port.
- **Ask before outward-facing changes.** `install` and `sync` show a diff and
  ask before writing harness configs or the launchd plist. Keep it that way.
  Back up files before overwriting them.
- **Every command prints something useful with no flags.** Anything an agent
  might parse gets `--json`.

## Router facts (llama.cpp build 12359 / b1b770d90; re-check after upgrades)
- Endpoints: `GET /models` (per model: `status.value` is
  unloaded|loading|loaded|sleeping|downloading|incomplete, `status.failed`,
  `status.args` contains `--port N` of the child, and `memory.effective` when
  `--models-memory-margin` is set), `POST /models/load` and
  `POST /models/unload` with `{"model": NAME}`, `GET /models?reload=1` to
  re-read the preset file.
- `[*]` in models.ini is the global section. `sleep-idle-seconds` set there
  reaches every child.
- The router CLI flags `--models-max` and `--models-memory-margin` are removed
  from presets, which is why they live in corral.conf.
- Children bind `127.0.0.1` on a port from `bind(0)`, i.e. the macOS ephemeral
  range 49152–65535.
- Children inherit the router's binary path. After `brew upgrade llama.cpp`
  the old Cellar path disappears, so restart the router (`corral doctor`
  detects this).
- Docs: `tools/server/README.md` in the llama.cpp repo ("Using multiple
  models"). Source: `tools/server/server-models.cpp`.

## Testing
- `make smoke`: `corral doctor`, then one chat completion through the
  `coder` role. It loads a ~30 GB model, so expect a few seconds to a few
  minutes on first run.
- Try config edits against a scratch copy:
  `CORRAL_CONFIG_DIR=/tmp/x bin/corral ...` uses `/tmp/x/models.ini` and
  `/tmp/x/corral.conf`.

## Layout
```
bin/corral          the CLI
config/models.ini   llama-server presets, one section per role (symlinked into ~/.config/llama)
config/corral.conf  port, suites, router limits, harness wiring (symlinked too)
install.sh          runs `corral install`
test/smoke.sh       doctor + one request
docs/kickoff.md     original design brief and the decisions behind it
```
