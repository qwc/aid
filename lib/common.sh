# Shared by bin/aid and bin/aid-devcontainer. Source it, don't run it.

# Host files mounted read-only when present, relative to $HOME
AID_RC_FILES=(.bashrc .bash_profile .bash_aliases .profile .zshrc .zshenv .zprofile
  .zlogin .p10k.zsh .gitconfig .inputrc .oh-my-zsh .oh-my-bash
  .vimrc .vim .tmux.conf .config/tmux .config/zsh .config/gh .config/git)
# Dirs Claude Code writes to, relative to $HOME (created if missing)
AID_RW_DIRS=(.claude .cache/claude-cli-nodejs .npm)
# Files Claude Code writes to, relative to $HOME (created as "{}" if missing)
AID_RW_FILES=(.claude.json)
# Host environment passed through when set (add more with "env NAME" in the config)
AID_ENV_VARS=(ANTHROPIC_API_KEY ANTHROPIC_AUTH_TOKEN ANTHROPIC_BASE_URL ANTHROPIC_MODEL
  CLAUDE_CODE_OAUTH_TOKEN CLAUDE_CODE_USE_BEDROCK CLAUDE_CODE_USE_VERTEX
  GH_TOKEN GITHUB_TOKEN)
AID_PROXY_VARS=(HTTP_PROXY HTTPS_PROXY NO_PROXY ALL_PROXY)

# aid_load_config [FILE [BASEDIR]]: fills ro=() rw=() envs=(), image and cmd=() from a
# config file (default: the global one). Relative ro/rw paths are resolved against
# BASEDIR when given (project configs), else against the current dir.
aid_load_config() {
  local conf=${1:-${AID_CONFIG:-$HOME/.config/aid/config}} base=$2 key val
  [ -r "$conf" ] || return 0
  while read -r key val; do
    case $key in ''|\#*) continue;; esac
    val=${val%%[[:space:]]#*}; val=${val%"${val##*[![:space:]]}"}
    case $val in "~") val=$HOME;; "~/"*) val=$HOME/${val#"~/"};; esac
    case $key:$val in ro:/*|rw:/*) ;; ro:*|rw:*) [ -n "$base" ] && val=$base/$val;; esac
    case $key in
      ro|rw) if [ -e "$val" ]; then [ "$key" = ro ] && ro+=("$val") || rw+=("$val")
             else echo "aid: $conf: skipping missing path '$val'" >&2; fi;;
      env) envs+=("$val");;
      image) image=$val;;
      cmd) read -ra cmd <<<"$val";;
      *) echo "aid: $conf: unknown key '$key'" >&2;;
    esac
  done < "$conf"
}

# aid_find_project_config DIR: prints the first .aid/config found in DIR or its parents
aid_find_project_config() {
  local d=$1
  while :; do
    [ -f "$d/.aid/config" ] && { printf '%s\n' "$d/.aid/config"; return 0; }
    [ "$d" = / ] && return 1
    d=$(dirname "$d")
  done
}

# aid_project_trusted FILE: a project config can widen the sandbox (mount ~/.ssh,
# forward tokens), so it is used only after the user approved this exact content.
# Approvals ("sha256 path" lines) live in ${AID_TRUST_DB:-~/.config/aid/trusted}.
aid_project_trusted() {
  local f=$1 db=${AID_TRUST_DB:-$HOME/.config/aid/trusted} sum ans
  sum=$(sha256sum < "$f") && sum=${sum%% *} || return 1
  grep -qxF "$sum $f" "$db" 2>/dev/null && return 0
  if [ -t 0 ] && [ -t 2 ]; then
    { echo "aid: project config $f is new or changed:"; sed 's/^/    /' "$f"
      printf 'aid: trust and use it? [y/N] '; } >&2
    read -r ans
    case $ans in
      y|Y|yes)
        mkdir -p "$(dirname "$db")" && touch "$db" || return 1
        awk -v f="$f" 'substr($0, 66) != f' "$db" > "$db.tmp" && mv "$db.tmp" "$db"
        printf '%s %s\n' "$sum" "$f" >> "$db"
        return 0;;
    esac
  fi
  echo "aid: ignoring untrusted project config $f (approve it by running aid interactively)" >&2
  return 1
}

# aid_trust_list: prints each approved project config with its current state:
# approved (content unchanged), changed (asked again on next use), missing
aid_trust_list() {
  local db=${AID_TRUST_DB:-$HOME/.config/aid/trusted} sum f cur state
  if [ ! -s "$db" ]; then echo "no approved project configs ($db)"; return 0; fi
  while IFS= read -r line; do
    sum=${line%% *}; f=${line#* }
    if [ ! -f "$f" ]; then state=missing
    else cur=$(sha256sum < "$f"); [ "${cur%% *}" = "$sum" ] && state=approved || state=changed; fi
    printf '%-9s %s  %s\n' "$state" "${sum:0:12}" "$f"
  done < "$db"
}

# aid_untrust [PATH]: removes the approval of a project config. PATH may be a project
# dir (resolved like aid does, also from a subdir), the config file itself, or a path
# that no longer exists (to clean up "missing" entries); default: the current dir.
aid_untrust() {
  local db=${AID_TRUST_DB:-$HOME/.config/aid/trusted} p=${1:-.}
  local -a cands
  if [ -d "$p" ]; then
    p=$(aid_find_project_config "$(cd "$p" && pwd -P)") \
      || { echo "aid: no .aid/config in '${1:-.}' or its parents" >&2; return 1; }
    cands=("$p")
  else
    [ -e "$p" ] && p=$(aid_abs "$p")
    case $p in /*) ;; *) p=$PWD/$p;; esac
    p=${p%/}; cands=("$p" "$p/.aid/config")
  fi
  local match='substr($0, 66) == a || (b != "" && substr($0, 66) == b)' removed
  [ -f "$db" ] && removed=$(awk -v a="${cands[0]}" -v b="${cands[1]}" "$match { print substr(\$0, 66) }" "$db")
  if [ -z "$removed" ]; then echo "aid: not approved: ${cands[0]}" >&2; return 1; fi
  awk -v a="${cands[0]}" -v b="${cands[1]}" "!($match)" "$db" > "$db.tmp" && mv "$db.tmp" "$db" || return 1
  while IFS= read -r p; do echo "aid: removed approval: $p"; done <<<"$removed"
}

# aid_load_project_config DIR: loads DIR's (or a parent's) .aid/config if trusted and
# sets project_root to the dir containing .aid/ (the whole project gets mounted)
aid_load_project_config() {
  local f
  project_root=
  f=$(aid_find_project_config "$1") || return 0
  aid_project_trusted "$f" || return 0
  project_root=$(dirname "$(dirname "$f")")
  aid_load_config "$f" "$project_root"
}

# aid_abs PATH: absolute physical path of an existing file or directory
aid_abs() {
  if [ -d "$1" ]; then (cd "$1" && pwd -P)
  else printf '%s/%s\n' "$(cd "$(dirname "$1")" && pwd -P)" "$(basename "$1")"; fi
}

# aid_mount_list WORKDIR: prints "mode<TAB>path" lines in mount order
# (uses the ro/rw arrays of the caller)
aid_mount_list() {
  local f d
  for f in "${AID_RC_FILES[@]}"; do [ -e "$HOME/$f" ] && printf 'ro\t%s\n' "$HOME/$f"; done
  for d in "${AID_RW_DIRS[@]}"; do mkdir -p "$HOME/$d" && printf 'rw\t%s\n' "$HOME/$d"; done
  for f in "${AID_RW_FILES[@]}"; do
    [ -e "$HOME/$f" ] || { mkdir -p "$(dirname "$HOME/$f")" && printf '{}\n' > "$HOME/$f"; }
    printf 'rw\t%s\n' "$HOME/$f"
  done
  for d in "${ro[@]}"; do d=$(aid_abs "$d") && printf 'ro\t%s\n' "$d"; done
  for d in "${rw[@]}"; do d=$(aid_abs "$d") && printf 'rw\t%s\n' "$d"; done
  printf 'rw\t%s\n' "$1"
}

# aid_env_list: names of set variables to forward (tokens, config extras, proxies)
aid_env_list() {
  local v l
  for v in "${AID_ENV_VARS[@]}" "${envs[@]}"; do [ -n "${!v}" ] && echo "$v"; done
  for v in "${AID_PROXY_VARS[@]}"; do
    l=${v,,}
    [ -n "${!v}" ] && echo "$v"
    [ -n "${!l}" ] && echo "$l"
  done
  return 0
}
