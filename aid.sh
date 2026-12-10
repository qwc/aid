# Source from ~/.bashrc or ~/.zshrc (POSIX/bash/zsh)
if [ -n "${BASH_VERSION:-}" ]; then _aid_src=${BASH_SOURCE[0]}
elif [ -n "${ZSH_VERSION:-}" ]; then _aid_src=${(%):-%x}
else _aid_src=$0; fi
AID_DIR="$(cd "$(dirname "$_aid_src")" && pwd)"
unset _aid_src
aid() { "$AID_DIR/bin/aid" "$@"; }
aid-devcontainer() { "$AID_DIR/bin/aid-devcontainer" "$@"; }
