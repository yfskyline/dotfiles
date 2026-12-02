# define color / log headers
RED="\033[31;1m"
GREEN="\033[32;1m"
YELLOW="\033[33;1m"
BLUE="\033[34;1m"
CYAN="\033[36;1m"
RESET="\033[0m"
SUCCESS="${GREEN}[SUCCESS]${RESET}"
FAILED="${RED}[FAILED ]${RESET}"
LOG="${CYAN}[LOG    ]${RESET}"

# set $OS
if [ "$(uname)" = 'Darwin' ]; then
	OS='Mac'
elif [ "$(uname -s | cut -c1-5)" = 'Linux' ]; then
	OS='Linux'
elif [ "$(uname -s | cut -c1-10)" = 'MINGW32_NT' ]; then
	OS='Cygwin'
else
	echo -e "${LOG}Your platform ($(uname -a)) is not supported."
	return
fi

# Load installed zplug plugins. Installation is handled by zsh/setup_zsh.zsh.
if [[ -r "$HOME/.zplug/init.zsh" ]]; then
	source "$HOME/.zplug/init.zsh"
	source "$HOME/dotfiles/zsh/plugins.zsh"
	zplug load
fi

# PATH
export PATH="$PATH:/usr/local/opt/libpcap/bin"
export PATH="$PATH:/usr/local/sbin"
export PATH="$PATH:/usr/local/opt/gnu-getopt/bin"

# pyenv (installed by python/setup_python.sh)
export PYENV_ROOT="${HOME}/.pyenv"
if [[ -d "${PYENV_ROOT}/bin" ]]; then
	export PATH="${PYENV_ROOT}/bin:$PATH"
fi
if (( $+commands[pyenv] )); then
	eval "$(pyenv init -)"
fi

# uv-managed executables and Python CLI tools
export PATH="$HOME/.local/bin:$PATH"

# Prefer uv-managed Python for uv commands.
export UV_PYTHON_PREFERENCE="only-managed"

# nvm
export NVM_DIR="$HOME/.nvm"

if [[ -s "$NVM_DIR/nvm.sh" ]]; then
    source "$NVM_DIR/nvm.sh"
elif [[ -s /opt/homebrew/opt/nvm/nvm.sh ]]; then
    source /opt/homebrew/opt/nvm/nvm.sh
elif [[ -s /usr/local/opt/nvm/nvm.sh ]]; then
    source /usr/local/opt/nvm/nvm.sh
fi

# for user scripts
export PATH="$PATH:$HOME/bin"

autoload -Uz colors && colors     # Use colors

# zplug normally initializes completion; only initialize it if still needed.
if (( ! ${+_comps} )); then
	autoload -Uz compinit
	compinit
fi

# Environmental Variable
export LANG=en_US.UTF-8
export LC_ALL=$LANG
export EDITOR=vim
export PYTHONIOENCODING=utf-8
export LS_COLORS='di=34:ln=35:so=32:pi=33:ex=31:bd=46;34:cd=43;34:su=41;30:sg=46;30:tw=42;30:ow=43;30'
zstyle ':completion:*' list-colors ${(s.:.)LS_COLORS} # use LS_COLORS in completion menu
export RIPGREP_CONFIG_PATH="$HOME/dotfiles/ripgrep/ripgreprc"

# history file
HISTFILE=$HOME/.zsh_history
HISTSIZE=1000000
SAVEHIST=1000000

autoload -Uz select-word-style && select-word-style default # select word's delimiter
zstyle ':zle:*' word-chars " /=;@:{},|"
zstyle ':zle:*' word-style unspecified



# PROMPT
if [[ -n "$SSH_CONNECTION" ]]; then
	ISSSH="%F{cyan}[SSH]%f"
fi

autoload -Uz vcs_info

zstyle ':vcs_info:*' formats '%F{green}(%s)-[%b]%f'
zstyle ':vcs_info:*' actionformats '%F{red}(%s)-[%b|%a]%f'


set_prompt() {
	local color="green"
	(( $1 != 0 )) && color="red"

	# Left prompt
	local left="${ISSSH}%F{${color}}[%n@%m]%f %~"
	local plain="${SSH_CONNECTION:+[SSH]}[${(%):-%n@%m}] ${(%):-%~}"

	# Python virtual environment
	if [[ -n "$VIRTUAL_ENV" ]]; then
		left="(%F{cyan}${VIRTUAL_ENV:t}%f)${left}"
		plain="(${VIRTUAL_ENV:t})${plain}"
	fi

	# Right-align Git information on the first line
	local git="${vcs_info_msg_0_}"
	if [[ -n "$git" ]]; then
		local git_plain="${git#*\}}"	# Remove leading %F{color}
		git_plain="${git_plain%\%f}"	# Remove trailing %f

		local padding=$(( COLUMNS - ${#plain} - ${#git_plain} - 1 ))
		(( padding > 0 )) && left+="${(l:$padding:)}${git}"
	fi

	PROMPT="${left}"$'\n'"%(!.#.$) "
}


precmd() {
	local exit_status=$?
	LANG=en_US.UTF-8 vcs_info
	set_prompt "$exit_status"
}

RPROMPT=""

PROMPT2="%{$fg[green]%}%_> %{$reset_color%}"
SPROMPT="%{$fg[red]%}correct: %R -> %r [nyae]? %{$reset_color%}"


# key-bind
# enable emacs key-bind
bindkey -e
bindkey '^R' history-incremental-pattern-search-backward
# display option menu before completion
bindkey "^I" menu-complete
# CTRL+-> for move right word
bindkey '^[[1;5C' forward-word
# CTRL+<- for move left word
bindkey '^[[1;5D' backward-word

# Aliases
[ -f ~/dotfiles/.aliases.sh ] && source ~/dotfiles/.aliases.sh

# Completion
# display completion menu when there are two or more candidates
zstyle ':completion:*:default' menu select=2
# case insensitive
zstyle ':completion:*' matcher-list 'm:{a-z}={A-Z}'
# complete command name after 'sudo'
zstyle ':completion:*:sudo:*' command-path /usr/local/sbin /usr/local/bin /usr/sbin /usr/bin /sbin /bin /usr/X11R6/bin
zstyle ':completion:*:processes' command 'ps x -o pid,s,args'            # ps コマンドのプロセス名補完
zstyle ':completion:*' verbose yes
zstyle ':completion:*' completer _expand _complete _match _prefix _approximate _list _history
zstyle ':completion:*:messages' format '%F{YELLOW}%d'$DEFAULT
zstyle ':completion:*:warnings' format '%F{RED}No matches for:''%F{YELLOW} %d'$DEFAULT
zstyle ':completion:*:options' description 'yes'
zstyle ':completion:*:descriptions' format '%F{yellow}Completing %B%d%b%f'$DEFAULT
zstyle ':completion:*' group-name ''                                     # マッチ種別を別々に表示
zstyle ':completion:*' list-separator '-->'                              # セパレータを設定する
zstyle ':completion:*:manuals' separate-sections true                    # manの補完をセクション番号別に表示させる
zstyle ':completion:*:*:-subscript-:*' tag-order indexes parameters      # 変数の添字を補完する
zstyle ':completion:*' use-cache true                                    # apt-getとかdpkgコマンドをキャッシュを使って速くする
cdpath=(~ ~/dotfiles/ ~/dev/)                                            # 'cd' search path
zstyle ':completion:*:cd:*' tag-order local-directories path-directories # if there is no candidate in the current directory, complete from 'cdpath'
zstyle ':completion:*:cd:*' ignore-parents parent pwd                    # avoid referencing current directory
zstyle ':completion:*' ignore-parents parent pwd ..


# zsh options
setopt no_beep               # disable beep sound
setopt auto_cd               # change directory only with directory name
setopt auto_pushd            # automatically 'pushd' when use 'cd'
setopt pushd_ignore_dups     # don't push duplicated directory history to the directory stack
setopt interactive_comments  # treat '#' and after as comments on the CLI as well
setopt print_eight_bit       # enable display of Japanese file names
setopt no_flow_control       # disable flow-control with CTRL+S / CTRL+Q
if [[ -t 0 ]]; then
    stty stop undef              # fwd-i-searchが使えるようにsttyのCTRL+Sを無効化
fi
setopt ignore_eof            # disable exit zsh with CTRL+D
setopt share_history         # share zsh history files between concurrently opened zsh sessions
setopt hist_ignore_all_dups  # don't save duplicate commands in the history
setopt hist_ignore_space     # don't save command lines starting with a space in the history
setopt hist_reduce_blanks    # reduce consecutive spaces on the command line to a single space when saving to the history
setopt hist_no_store         # don't save 'history' command to the history file
setopt brace_ccl             # enable character class expression in brace expansion
setopt auto_param_slash      # automatically appends / to directory name for the next completion
setopt mark_dirs             # if filename expansion matches a directory, append '/' to the end
setopt list_types            # ls command always with -F option
setopt auto_menu             # display completion options as a menu when use TAB key
setopt magic_equal_subst     # enable globbing after '='
setopt complete_in_word      # enable completion in a word
setopt always_last_prompt    # insert void line for big output
setopt glob_dots             # display files start from '.' when globbing
setopt extended_glob         # completion with extended glob (e.g. ~, ^)


# COLOR definitions
local DEFAULT=$'%{^[[m%}'$
local RED=$'%{^[[1;31m%}'$
local GREEN=$'%{^[[1;32m%}'$
local YELLOW=$'%{^[[1;33m%}'$
local BLUE=$'%{^[[1;34m%}'$
local PURPLE=$'%{^[[1;35m%}'$
local LIGHT_BLUE=$'%{^[[1;36m%}'$
local WHITE=$'%{^[[1;37m%}'$

function gcc2(){
	FILENAME=$(basename $1);
	CFILE=$(basename $1 .c);
	#gcc -o $CFILE.out -lm -ansi -pedantic -Wall $FILENAME;
	gcc -o $CFILE -lm -Wall $FILENAME;
}

if [ "$OS" = 'Mac' ]; then
	# Use 1Password ssh-agent
	export SSH_AUTH_SOCK=~/Library/Group\ Containers/2BUA8C4S2C.com.1password/t/agent.sock
	test -e "$HOME/.iterm2_shell_integration.zsh" && source "$HOME/.iterm2_shell_integration.zsh"
	#eval "$(gh completion -s zsh)"
	# Skip casks with built-in automatic updates.
	export HOMEBREW_NO_UPGRADE_AUTO_UPDATES_CASKS=1
fi

if [ "$OS" = 'Mac' ]; then
	clipfile() {
		local dir file

		if ! command -v clippy >/dev/null 2>&1; then
			echo "ERROR: clippy is not installed (brew install clippy)" >&2
			return 1
		fi

		if [[ "${1:-}" == "--session" ]]; then
			dir="$(mktemp -d "${TMPDIR:-/tmp/}clipfile.XXXXXXXX")" || return 1
			file="$dir/session.txt"
			echo "Recording terminal session. Type exit to finish." >&2
			script -q "$file" || printf 'WARNING: script exited with status %d; copying captured log anyway\n' "$?" >&2
		elif (( $# == 1 )); then
			file="${1:A}"
		elif [[ -t 0 ]]; then
			dir="$(mktemp -d "${TMPDIR:-/tmp/}clipfile.XXXXXXXX")" || return 1
			file="$dir/output.txt"
			pbpaste -Prefer txt > "$file" || return 1
		else
			dir="$(mktemp -d "${TMPDIR:-/tmp/}clipfile.XXXXXXXX")" || return 1
			file="$dir/output.txt"
			tee "$file" || return 1
		fi

		if [[ ! -s "$file" ]]; then
			echo "ERROR: No text or file to copy" >&2
			return 1
		fi

		clippy "$file" || return 1

		echo "Copied file: $file" >&2
	}
	lmrun() {
	op run --env-file="$HOME/private-dotfiles/mac/lmstudio/secrets.env" -- "$@"
}
fi


[ -f ~/.zshrc.local ] && source ~/.zshrc.local

cat "$HOME"/dotfiles/asciiart_skyline.txt
