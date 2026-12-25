# Zsh input-buffer assistant; loading this file starts no helper process.
# Usage: bind a key (default Alt-\) to refresh the current buffer with the helper command.

__zsh_llm_apply() {
  local current_buffer=$BUFFER
  [[ -n ${current_buffer//[[:space:]]/} ]] || return 0
  local cursor=$CURSOR
  echo
  local result
  if ! result=$(ZSH_LLM_SHELL_PATH=${commands[zsh]:-${SHELL:-zsh}} \
    ZSH_LLM_SHELL_VERSION=$ZSH_VERSION \
    ZSH_LLM_SHELL_OPTIONS="nomatch=${options[nomatch]},glob=${options[glob]},nullglob=${options[nullglob]},extendedglob=${options[extendedglob]},interactivecomments=${options[interactivecomments]},banghist=${options[banghist]},nounset=${options[nounset]},pipefail=${options[pipefail]}" \
    zsh-llm --stdin <<< "$current_buffer"); then
    BUFFER=$current_buffer
    CURSOR=$cursor
    zle reset-prompt
    return 1
  fi
  if [[ -n $result ]]; then
    BUFFER=$result
    CURSOR=${#result}
  else
    BUFFER=$current_buffer
    CURSOR=$cursor
  fi
  zle reset-prompt
}

zle -N __zsh_llm_apply

# $'...' is not expanded inside double quotes, so resolve the default unquoted.
() {
  local key=${ZSH_LLM_BINDKEY:-$'\e\\'}
  bindkey -M emacs "$key" __zsh_llm_apply
  bindkey -M viins "$key" __zsh_llm_apply
}
