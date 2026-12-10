# aid — AI docker

Run an AI coding agent (default: Claude Code) inside an Arch Linux container as your
own user, with only the files it needs mounted from the host. The container is the
sandbox, so the agent can run with `--dangerously-skip-permissions` (`aid -y`) without
being able to touch the rest of `$HOME`.

## Contents

| File | Purpose |
|------|---------|
| `Dockerfile` | Image based on `archlinux:latest` with Claude Code, the dev toolset from `features/aid/packages.txt` and the Playwright MCP server with Chromium |
| `entrypoint.sh` | Creates the host user (name, uid, gid, home, shell), makes `$HOME` writable, drops root via `setpriv` |
| `bin/aid` | The launcher (bash) |
| `aid.sh` | Source from `.bashrc` / `.zshrc`; defines `aid` and `aid-devcontainer` |
| `build.sh` | Builds the image |
| `lib/common.sh` | Mount list, env passthrough and config-file parser shared by both launchers |
| `features/aid/` | Dev Container Feature (`install.sh`, `packages.txt`); the Dockerfile uses the same script |
| `bin/aid-devcontainer` | Generates a per-user `.devcontainer/` for a project |

## Build

```sh
./build.sh
```

Environment variables for the build:

- `NPM_REGISTRY` (or first argument): npm registry URL (default `https://registry.npmjs.org/`)
- `CLAUDE_VERSION`: npm version/tag of `@anthropic-ai/claude-code` (default `latest`)
- `PLAYWRIGHT=false`: skip the Playwright MCP server and Chromium
- `REFLECTOR=false`: keep the default mirrorlist instead of running `reflector`
- `CA_DIR`: directory with `*.crt` corporate CAs; copied into the image (default: none)
- `BUILD_NETWORK`: passed to `docker build --network`
- `AID_IMAGE`: image tag (default `aid:latest`)

To add packages, edit `features/aid/packages.txt` and rebuild.

## Install

```sh
echo 'source /path/to/archlinux-ai-image/aid.sh' >> ~/.zshrc
```

## Usage

```
aid [options] [-- agent args...]
  -w, --workdir DIR   working dir, mounted rw (default: current dir)
  -r, --ro PATH       additional read-only mount (repeatable)
  -m, --rw PATH       additional read-write mount (repeatable)
  -e, --env NAME      forward host variable NAME if set (repeatable)
  -s, --shell         start a shell instead of the agent
  -y, --yolo          claude --dangerously-skip-permissions
  -n, --no-project    ignore the project config (.aid/config), mount only DIR
  -i, --image IMG     image (default: $AID_IMAGE or aid:latest)
      --trust-list    show approved project configs and whether they changed
      --untrust [P]   remove the approval of a project config (default: current dir)
  -h, --help
```

Examples:

```sh
aid                              # claude in the current dir
aid -y                           # claude without permission prompts (sandboxed)
aid -w ~/src/project -r ~/src/lib
aid -s                           # shell in the container
aid -- --resume                  # arguments after -- go to claude (or the shell with -s)
aid -r ~                         # whole home read-only; rw mounts below still apply
```

## What is mounted

Same path inside as on the host. Entries that don't exist on the host are skipped.

- **Read-only:** `~/.bashrc`, `.bash_profile`, `.bash_aliases`, `.profile`, `.zshrc`, `.zshenv`,
  `.zprofile`, `.zlogin`, `.p10k.zsh`, `.gitconfig`, `.inputrc`, `.oh-my-zsh`, `.oh-my-bash`,
  `.vimrc`, `.vim`, `.tmux.conf`, `.config/tmux`, `.config/zsh`, `.config/gh`, `.config/git`
- **Read-write (created if missing):** `~/.claude`, `~/.claude.json` (created as `{}`),
  `~/.cache/claude-cli-nodejs`, `~/.npm`
- **Read-write:** the working directory, or the whole project when an approved
  project config is found (the agent still starts in the working directory)
- Extra mounts from `-r`, `-m` and the config files

The rest of `$HOME` is not visible. `~/.ssh` is deliberately not mounted; add
`ro ~/.ssh` to the config if the agent needs to push. Login and settings are shared
with Claude Code on the host through `~/.claude` and `~/.claude.json`.

## Config file (optional)

`~/.config/aid/config` (override with `AID_CONFIG`):

```
# comment
ro ~/bin                 # trailing comment
rw ~/projects/shared
env OPENAI_API_KEY       # forward this host variable when set
image aid:latest
cmd claude --model opus  # default command (split on whitespace)
```

Keys: `ro`, `rw`, `env`, `image`, `cmd`. `~` is expanded. Missing paths and unknown keys
produce a warning. The file is parsed, never sourced.

### Project config

`.aid/config` in the work dir or the nearest parent that has one, same format. Relative
`ro`/`rw` paths are resolved against the project dir (the one containing `.aid/`), so
it can be committed with the project:

```
# ~/src/project/.aid/config
ro ../shared-lib
env PROJECT_API_TOKEN
image aid-project:latest
cmd claude --model sonnet
```

A project config can widen the sandbox (e.g. `rw ~/.ssh`), and the agent can edit it
because it lies inside the rw work dir. So it is only used once you've approved its
exact content: on first use, and after every change, `aid` shows the file and asks. The
approval (sha256 + path) is stored in `~/.config/aid/trusted` (`AID_TRUST_DB`). Without a
terminal, an unapproved project config is skipped with a warning. `-n`/`--no-project`
ignores it for one run.

`aid --trust-list` shows every approval with its current state: `approved` (unchanged),
`changed` (you'll be asked again on next use) or `missing` (file gone). To withdraw an
approval, run `aid --untrust` in the project (or a subdir), or `aid --untrust PATH`
with the project dir or config file; a path that no longer exists works too, to clean
up `missing` entries.

When an approved project config is in use, the **whole project** (the dir containing
`.aid/`) is mounted rw, and the agent starts in the dir you ran `aid` in. With `-n`
only the current dir is mounted. `aid-devcontainer` uses the project root as the
workspace and writes `.devcontainer/` there.

### Precedence

Global config, then project config, then command line. `ro`/`rw`/`env` entries
accumulate; `image` and `cmd` are overridden by later sources (`-i` sets the image,
`-s` replaces `cmd` with your shell).

## Container user and environment

- The entrypoint creates a user with your name, uid, gid, home and login shell and
  runs the command as that user. The user has passwordless `sudo` inside the container.
- `$HOME` and the parent dirs Docker creates for nested mounts (e.g. `~/.cache`) are
  owned by that user, so tools can write there (lost on exit). Host mounts are never chowned.
- Passed through when set: `TERM`, `COLORTERM`, `ANTHROPIC_API_KEY`, `ANTHROPIC_AUTH_TOKEN`,
  `ANTHROPIC_BASE_URL`, `ANTHROPIC_MODEL`, `CLAUDE_CODE_OAUTH_TOKEN`, `CLAUDE_CODE_USE_BEDROCK`,
  `CLAUDE_CODE_USE_VERTEX`, `GH_TOKEN`, `GITHUB_TOKEN`, proxy variables
  (`HTTP_PROXY`, `HTTPS_PROXY`, `NO_PROXY`, `ALL_PROXY`, upper and lower case) and `env` extras.
- The Claude Code auto-updater is disabled (`DISABLE_AUTOUPDATER=1`); update by rebuilding.
- Playwright browsers live in `/opt/ms-playwright` (`PLAYWRIGHT_BROWSERS_PATH`), so the
  Playwright MCP server works for the runtime-created user.
- A TTY is requested only if stdin and stdout are terminals.
- The container is removed on exit (`--rm`); anything outside the mounts is lost.

## Dev Container (VS Code and `devcontainer` CLI)

Same environment as `aid`, as a dev container:

```sh
cd ~/src/project
aid-devcontainer                          # same -w/-r/-m/-e/-n options and config files
devcontainer up --workspace-folder .      # or: VS Code -> "Reopen in Container"
devcontainer exec --workspace-folder . claude
```

The generator writes `.devcontainer/devcontainer.json`, a copy of the feature (with your
corporate CAs from `CA_DIR`) and a `.gitignore` that ignores the whole folder, because the
file contains host-specific paths and uid. The container is built from the plain base image
(`-b`/`AID_BASE`, default `archlinux:latest`) plus the `aid` feature, which installs the same
packages and Claude Code and creates a user matching yours (same name/uid/gid/home/shell).

Differences from `aid`: the dev container user has **no sudo**, and the container is
long-lived (`devcontainer up` once, then exec/attach) instead of `--rm` per run.

## Known limitations

- `~/.claude.json` is a single-file bind mount. If the agent replaces it by rename
  instead of writing in place, the change fails inside the container ("resource busy").
- Docker is the only supported runtime (not tested with podman).
- Playwright doesn't officially support Arch; it falls back to its Ubuntu Chromium build.
