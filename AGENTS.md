# AGENTS.md

Notes for coding agents working on this repo. Users of the tool only need
`ranch help`.

## What this is
`bin/ranch` is a single bash script (plus `jq`, `curl`, `lsof`, `launchctl`)
that wraps llama.cpp's `llama-server` **router mode**. It adds no model
swapping or proxying of its own: the router already loads, unloads and routes
by the request's `model` field. ranch renders config, manages the launchd
agent, and reports status.

## Ground rules
- **macOS `/bin/bash` 3.2.** No associative arrays, `mapfile`, `${x,,}`,
  `|&` or negative array indices. bash collapses consecutive tabs in
  `IFS=$'\t' read`, so TSV fields must never be empty (use `-`).
- **`make lint` (shellcheck) must pass.** Add `# shellcheck disable=...` only
  with a reason next to it.
- **models.ini stays native llama-server format.** Unknown keys make the
  router refuse to start (`option 'x' not recognized in preset`). Anything
  ranch-specific goes in `ranch.conf`. `ranch doctor` checks keys against
  `llama-server --help`.
- **models.local.ini replaces models.ini, it doesn't overlay it.** llama-server
  reads one preset file, so a machine whose recommended models differ gets
  `models.local.ini` next to the real `models.ini` (gitignored in the repo), a
  full copy that ranch and the router read instead. `recommend --apply` always
  rebuilds it as the shared file plus that machine's recommended candidates,
  and deletes it when that equals the shared file; it exists only where it's
  needed. Candidates are identified by position in `catalog.conf` (two can
  share a model at different ctx-size).
- **Roles are the public interface.** `models.ini` sections are role names,
  and harnesses only ever see role names. Don't put model names into harness
  configs: `ranch alias` must keep working without a `ranch sync`.
- **Agent-neutral.** Config lives in `${XDG_CONFIG_HOME:-~/.config}/llama`,
  never under `~/.claude` or another agent's directory.
- **Ports.** The router uses 41100; 41101–41199 are reserved. Never default to
  a common dev port.
- **Ask before outward-facing changes.** `install` and `sync` show a diff and
  ask before writing harness configs or the launchd plist. Keep it that way.
  Back up files before overwriting them.
- **Deleting from the model cache.** `rm` and `prune` build a plan, show it and
  ask first (`--dry-run`, `--yes`, `--json`). The HF cache is shared with other
  tools, so they only touch GGUFs and llama.cpp's `.downloadInProgress`
  partials, and remove a repo folder only once nothing else is left in it.
  `ranch ls` lists as unused exactly what `prune` would delete.
- **Every command prints something useful with no flags.** Anything an agent
  might parse gets `--json`.
- **Animation only on a terminal.** Spinners and progress bars redraw one live
  line (`ui_begin` / `ui_spin` / `ui_end`, `spin_until`, `bar`) and only when
  stdout is a TTY (`ANIM=1`). Piped output stays plain: no `\r`, no escape
  codes, downloads print a line per 10%. `die`/`warn` clear the live line
  first. Don't print to stdout between `ui_begin` and `ui_end` except through
  `ui_spin`. Animation loops must not fork per frame (`bar` sets `$BAR`).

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
  from presets, which is why they live in ranch.conf.
- Children bind `127.0.0.1` on a port from `bind(0)`, i.e. the macOS ephemeral
  range 49152–65535.
- A download triggered by a first request shows as `loading`, not
  `downloading`: the child fetches the files. `memory.*.devices[]` entries
  with `kind: device` carry `total`, the Metal budget (`ranch ps` gauge).
- Downloads (`llama download` and the router alike) fetch all of a model's
  files concurrently, each into `<cache>/models--org--repo/blobs/<sha256>`
  `.downloadInProgress`, renamed to `blobs/<sha256>` when done. Interrupted
  partials resume. The sha256 is `lfs.oid` in the HF tree API, which is how
  `ranch` gets totals for its progress bar. Cache dir order: `LLAMA_CACHE`,
  `HF_HUB_CACHE`, `HUGGINGFACE_HUB_CACHE`, `HF_HOME/hub`,
  `XDG_CACHE_HOME/huggingface/hub` (`common/hf-cache.cpp`).
- Children inherit the router's binary path. After `brew upgrade llama.cpp`
  the old Cellar path disappears, so restart the router (`ranch doctor`
  detects this).
- Docs: `tools/server/README.md` in the llama.cpp repo ("Using multiple
  models"). Source: `tools/server/server-models.cpp`.

## Testing
- `make smoke`: `ranch doctor`, then one chat completion through the
  `coder` role. It loads a ~30 GB model, so expect a few seconds to a few
  minutes on first run.
- Try config edits against a scratch copy:
  `RANCH_CONFIG_DIR=/tmp/x bin/ranch ...` uses `/tmp/x/models.ini` and
  `/tmp/x/ranch.conf`.
- Pretend to be another machine: `RANCH_GPU_MIB=27648 bin/ranch recommend`.
  `--apply` writes `models.local.ini` next to the real models.ini, so with
  `RANCH_CONFIG_DIR=/tmp/x` and a plain `/tmp/x/models.ini` it stays in /tmp.

## Layout
```
bin/ranch           the CLI
config/models.ini   llama-server presets, one section per role (symlinked into ~/.config/llama)
config/ranch.conf   port, suites, router limits, harness wiring (symlinked too)
config/catalog.conf candidate models per role with GPU memory needs (symlinked too)
config/models.local.ini   this machine's models.ini, if it needs other models (gitignored)
install.sh          runs `ranch install`
test/smoke.sh       doctor + one request
docs/kickoff.md     original design brief and the decisions behind it
```
