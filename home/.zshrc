# Enable Powerlevel10k instant prompt. Should stay close to the top of ~/.zshrc.
# Initialization code that may require console input (password prompts, [y/n]
# confirmations, etc.) must go above this block; everything else may go below.
if [[ -r "${XDG_CACHE_HOME:-$HOME/.cache}/p10k-instant-prompt-${(%):-%n}.zsh" ]]; then
  source "${XDG_CACHE_HOME:-$HOME/.cache}/p10k-instant-prompt-${(%):-%n}.zsh"
fi

source /usr/share/cachyos-zsh-config/cachyos-config.zsh

# To customize prompt, run `p10k configure` or edit ~/.p10k.zsh.
[[ ! -f ~/.p10k.zsh ]] || source ~/.p10k.zsh

source ~/.config/zsh/nvm-lazy.zsh


[ -f "$HOME/.local/bin/env" ] && . "$HOME/.local/bin/env"  # uv installer env (absent if uv came from pacman)

# Skip zsh spelling correction for aws (its profile names trigger false positives).
alias aws='nocorrect aws'

export EDITOR=nvim

# Use lf to switch directories and bind it to ctrl-o
lfcd () {
    tmp="$(mktemp -uq)"
    trap 'rm -f $tmp >/dev/null 2>&1 && trap - HUP INT QUIT TERM PWR EXIT' HUP INT QUIT TERM PWR EXIT
    lf -last-dir-path="$tmp" "$@"
    if [ -f "$tmp" ]; then
        dir="$(cat "$tmp")"
        [ -d "$dir" ] && [ "$dir" != "$(pwd)" ] && cd "$dir"
    fi
}
bindkey -s '^o' '^ulfcd\n'

# Directory bookmarks from ~/.config/shell/bm-dirs ("key path" per line, # comments).
# `cf` cds there and lists it; `~cf` is a zsh named dir (cp x ~cf/, cd ~cf/hypr).
# lf reads the same file for its fzf jump (J).
bmdirs="${XDG_CONFIG_HOME:-$HOME/.config}/shell/bm-dirs"
if [[ -r $bmdirs ]]; then
    while read -r bmkey bmdir _; do
        [[ -z $bmkey || $bmkey == \#* ]] && continue
        bmdir=${(e)bmdir}  # expand $HOME and ${XDG_*:-...}
        alias $bmkey="cd ${(q)bmdir} && ls -A"
        hash -d $bmkey=$bmdir
    done < $bmdirs
fi
unset bmdirs bmkey bmdir

# Personal scripts
export PATH="$HOME/.local/bin:$PATH"
source ~/.config/zsh/notify-on-finish.zsh

export ANDROID_HOME="$HOME/Android/Sdk"
# export JAVA_HOME="/opt/android-studio/jbr"
export JAVA_HOME="/usr/bin/java"
export PATH="$PATH:$ANDROID_HOME/platform-tools:$ANDROID_HOME/emulator:$ANDROID_HOME/cmdline-tools/latest/bin"
