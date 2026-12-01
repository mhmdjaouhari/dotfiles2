# nvm, lazy-loaded (sourced from ~/.zshrc instead of nvm.sh).
# Sourcing nvm.sh resolves the default alias (lts/*) on every new shell, ~260 ms.
# Instead: put the newest installed Node's bin/ on PATH now, and load nvm itself
# the first time `nvm` is called (after that, `nvm use` etc. work as usual).

export NVM_DIR="$HOME/.config/nvm"

# Newest installed version (numeric sort on the version dir names).
() {
  local -a v=( $NVM_DIR/versions/node/v*(N/nOn) )
  (( $#v )) && path=( $v[1]/bin $path )
}

nvm() {
  unfunction nvm
  [ -s "$NVM_DIR/nvm.sh" ] && source "$NVM_DIR/nvm.sh"
  [ -s "$NVM_DIR/bash_completion" ] && source "$NVM_DIR/bash_completion"
  nvm "$@"
}
