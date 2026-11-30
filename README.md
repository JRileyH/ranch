# ranch

One command to list, launch, alias and stop local llama.cpp models, for any
agent harness. It is a thin wrapper over `llama-server`'s native router mode.
One always-on router (a launchd user agent) listens on `127.0.0.1:41100`, and
each model loads on its first request. Clients ask for a **role** such as
`coder`, not a model file, so swapping the model behind a role never touches
the harness config.

## Quick start

```sh
./install.sh            # links `ranch` and ~/.config/llama/*, installs the launchd
                        # agent, updates opencode.json (shows each diff, asks first)
ranch doctor            # check everything is wired up
opencode                # just works: model "llama.cpp/coder" -> 127.0.0.1:41100
ranch ps                # what's running, on which port, using how much memory
ranch up                # optional: preload the default suite (or `ranch up coder`)
ranch down coder        # unload one role; `ranch down` stops the router entirely
ranch alias coder unsloth/Some-Other-GGUF:Q6_K   # new model behind the same role
ranch recommend         # which catalog model fits this Mac's GPU memory (--apply to use it)
ranch prune             # free disk: delete the GGUFs no role uses (`ranch ls` lists them)
ranch rm coder          # delete a role's model files; its next request downloads them again
ranch help              # everything else
```

## How it fits together

| What | Where |
|---|---|
| Per-role llama-server settings, in llama-server's own preset format | `config/models.ini` → `~/.config/llama/models.ini` |
| Per-machine settings, for a Mac that needs other models | `config/hosts/<name>/models.ini` → `~/.config/llama/models.ini` |
| Candidate models per role, best first, with their GPU memory needs | `config/catalog.conf` → `~/.config/llama/catalog.conf` |
| ranch-only settings (port, suites, router limits, harness wiring) | `config/ranch.conf` → `~/.config/llama/ranch.conf` |
| Router service | `~/Library/LaunchAgents/local.ranch.router.plist` runs `ranch serve` |
| Logs | `~/.local/state/llama/router.log` (child output is tagged with its port) |
| Models | Hugging Face cache, `~/.cache/huggingface/hub` (where `-hf` puts them) |

The config files are **symlinked** rather than copied, so edits (by hand or by
`ranch alias`) land in this repo under version control. `$XDG_CONFIG_HOME` and
`$XDG_STATE_HOME` are respected. Nothing lives under `~/.claude` or anywhere
else that belongs to one agent. `models.ini` works without ranch too:
`llama-server --models-preset ~/.config/llama/models.ini`.

### Machines with different hardware

`config/catalog.conf` lists candidate models for each role, best first, with
the GPU memory each needs at its context size. `ranch recommend` asks
llama.cpp how much GPU memory this Mac has (`llama-server --list-devices`),
subtracts `memory-margin`, and recommends the first candidate that fits.
`ranch install` offers the recommendation, and `ranch doctor` warns when a
role's model is too big for the machine.

Machines share `config/models.ini` until one needs something else. Then
`ranch recommend --apply` writes `config/hosts/<name>/models.ini` (`<name>` is
the Mac's LocalHostName; `RANCH_HOSTNAME` overrides it) and points
`~/.config/llama/models.ini` at it. It's version-controlled like the shared
copy, and `git pull` on another Mac never changes what that Mac runs.

### Ports

- `41100` is the router. `41101`–`41199` are reserved for anything that later
  needs its own server. `ranch ps` lists everything listening in that block.
- The router starts one child `llama-server` per loaded model, bound to
  `127.0.0.1` on an OS-assigned port. That port comes from the macOS ephemeral
  range (49152–65535), so it can't collide with dev ports. llama-server has no
  option to pin those ports into the block. `ranch ps` shows each child's port.

### Memory and idle unload

- On this machine `coder` uses about 30 GB of the 38 GB Metal budget.
- A model that sees no requests for 30 minutes goes to sleep and frees its
  memory (`sleep-idle-seconds` in `models.ini`). The next request reloads it.
- When a new model doesn't fit, the router unloads the least recently used idle
  model first (`memory-margin`, `models-max` in `ranch.conf`).
- `ranch down` stops everything.

### Adding a harness

Each harness is two small functions in `bin/ranch`:
`harness_<name>_path` and `harness_<name>_render`. The render function reads
the current config on stdin and prints the new one. Add `<name>` to
`harnesses` in `ranch.conf`. `ranch sync` shows the diff and backs up the
file before writing it.

## Development

`make lint` runs shellcheck. `make smoke` runs `ranch doctor` plus one real
request through the `coder` role. See `AGENTS.md`.
