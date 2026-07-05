# history.zsh
#
# Why: by default zsh keeps one global history file, so `history` inside a
# project is polluted with commands from every other repo you've worked in.
# This hook gives each git repo its own history file, switched automatically
# on `cd`, so `history` only ever shows commands run inside that repo.

# This relies on BSD md5 (line below "repo_hash=...") and BSD `date -r <epoch>`
# (in the preview loop) - GNU/Linux has neither in the same form: `md5sum`
# writes a different output format, and GNU `date -r` means "show a file's
# mtime", not "interpret this argument as epoch seconds". Bail out before any
# of that runs so a non-macOS shell is left with normal, working zsh history
# instead of a half-configured one or silently wrong timestamps.
if [[ "$(uname -s)" != "Darwin" ]]; then
  _zrh_msg="[zsh-repo-history] macOS only (relies on BSD md5 and BSD \`date -r\`) - detected $(uname -s). Not enabling per-repo history."
  # Only color when it'll render as intended: this message goes to stderr,
  # so check -t 2 (not -t 1 - stderr can be redirected to a log while stdout
  # is a terminal, and vice versa) and respect NO_COLOR
  # (https://no-color.org) - same policy install.sh uses.
  if [[ -z "${NO_COLOR:-}" && -t 2 ]]; then
    echo "\033[31m${_zrh_msg}\033[0m" >&2
  else
    echo "$_zrh_msg" >&2
  fi
  unset _zrh_msg
  return 1 2>/dev/null || exit 1
fi

# Pick up any overrides install.sh wrote (history dir, etc.) so ~/.zshrc only
# needs to source this one file.
[[ -f "$HOME/.zsh-repo-history/config.zsh" ]] && source "$HOME/.zsh-repo-history/config.zsh"

# Overridable via ~/.zsh-repo-history/config.zsh (written by install.sh) or by
# setting these before sourcing this file directly:
#   ZSH_REPO_HISTORY_DIR=~/.my-history-dir
#   ZSH_REPO_HISTORY_HISTSIZE=20000
#   ZSH_REPO_HISTORY_SAVEHIST=20000
#   ZSH_REPO_HISTORY_LAST_COMMANDS=10
: "${ZSH_REPO_HISTORY_DIR:=$HOME/.zsh_history_repos}"
: "${ZSH_REPO_HISTORY_HISTSIZE:=10000}"
: "${ZSH_REPO_HISTORY_SAVEHIST:=10000}"
: "${ZSH_REPO_HISTORY_LAST_COMMANDS:=5}"

# Defaults used while outside any git repo (or before the first cd).
HISTSIZE=$ZSH_REPO_HISTORY_HISTSIZE
SAVEHIST=$ZSH_REPO_HISTORY_SAVEHIST
setopt EXTENDED_HISTORY
# Append each command's timestamp to the history file as soon as it runs,
# rather than only on shell exit. Without this, two shells switched into
# the same repo's history file would clobber each other's history on exit.
setopt INC_APPEND_HISTORY_TIME

# `history` normally prints raw entries; this shows human-readable timestamps.
# -n suppresses fc's event number: it's a per-shell counter (how many entries
# *this* shell has loaded/run), not a stable id, so two shells sharing this
# repo's history file will assign different numbers to the same commands.
alias history='fc -l -n -t "%Y-%m-%d %H:%M:%S"'

_ZSH_REPO_HISTORY_TAG="[zsh-repo-history]"
_ZSH_GIT_HISTORY_ROOT=""
# Resolved once, not per-cd: if $HOME itself is a git repo (dotfiles tracked
# directly rather than via --git-dir/--work-tree), `--show-toplevel` would
# resolve to $HOME for every directory that isn't inside a deeper repo,
# lumping unrelated commands (Desktop, Documents, $HOME itself) into one
# shared history file instead of falling back to global history the way a
# non-repo directory should.
_ZSH_REPO_HISTORY_HOME_RESOLVED="$(cd "$HOME" 2>/dev/null && pwd -P)"

_set_git_history() {
  local git_root
  git_root=$(git rev-parse --show-toplevel 2>/dev/null)
  [[ "$git_root" == "$_ZSH_REPO_HISTORY_HOME_RESOLVED" ]] && git_root=""

  if [[ -n "$git_root" ]]; then
    # Already scoped to this repo - nothing to do.
    [[ "$git_root" == "$_ZSH_GIT_HISTORY_ROOT" ]] && return

    # Leaving a previous repo's history scope: `fc -P` pops the current
    # history context so the next `fc -p` below starts clean instead of
    # merging the old repo's history into the new one.
    [[ -n "$_ZSH_GIT_HISTORY_ROOT" ]] && fc -P

    _ZSH_GIT_HISTORY_ROOT="$git_root"
    local repo_hash repo_name hist_file
    # Hash the absolute repo path (not just the basename) so two different
    # repos that happen to share a directory name still get distinct,
    # stable history files.
    repo_hash=$(printf '%s' "$git_root" | md5)
    repo_name=$(basename "$git_root")
    hist_file="$ZSH_REPO_HISTORY_DIR/${repo_name}_${repo_hash}"
    # 0700: the history files themselves are 0600 (zsh's own default), but a
    # default-umask 755 directory would still let other local users list the
    # filenames, which leak your repo names. -m only takes effect when the
    # directory is first created; a pre-existing one keeps its mode.
    mkdir -p -m 700 "$ZSH_REPO_HISTORY_DIR"
    fc -p "$hist_file" $HISTSIZE $SAVEHIST
    # Everything below goes to stderr, never stdout: chpwd hooks also fire
    # inside $( ) subshells, so anything written to stdout here would be
    # prepended to the substitution's captured value - e.g.
    # `branch=$(cd ~/repo && git branch --show-current)` would silently pick
    # up the banner lines. stderr reaches the user's terminal in the
    # interactive case but stays out of captured output.
    #
    # Dim (SGR 2), not an explicit color like bright-black (90): dim shades
    # whatever foreground color is already active instead of hardcoding one,
    # so it can't land on a color a theme has redefined to blend into the
    # background. Gated on the same -t 2 / NO_COLOR check as the non-macOS
    # message above, so redirected/piped output stays plain text.
    local dim="" reset=""
    if [[ -z "${NO_COLOR:-}" && -t 2 ]]; then
      dim=$'\033[2m'
      reset=$'\033[0m'
    fi
    echo "${dim}$_ZSH_REPO_HISTORY_TAG history for '$repo_name' saved to: $hist_file${reset}" >&2
    if [[ -f "$hist_file" && "$ZSH_REPO_HISTORY_LAST_COMMANDS" -gt 0 ]]; then
      echo "${dim}--- last $ZSH_REPO_HISTORY_LAST_COMMANDS commands ---" >&2
      # Read straight from the history file rather than `fc -l`: right after
      # `fc -p`, on the very first cd of a shell (i.e. while ~/.zshrc is still
      # being sourced), zsh's history event counter isn't initialized yet and
      # `fc -l` fails with "no such event" - silently, since errors here are
      # discarded. Parsing the file ourselves works the same whether this
      # fires at shell startup or from a later interactive cd.
      tail -n "$ZSH_REPO_HISTORY_LAST_COMMANDS" "$hist_file" | while IFS= read -r line; do
        if [[ "$line" =~ ^:\ ([0-9]+):[0-9]+\;(.*)$ ]]; then
          printf '  %s  %s\n' "$(date -r "${match[1]}" '+%Y-%m-%d %H:%M:%S')" "${match[2]}" >&2
        fi
      done
      printf "%s" "$reset" >&2
    fi
  else
    # Left all git repos - pop back to the global history.
    if [[ -n "$_ZSH_GIT_HISTORY_ROOT" ]]; then
      fc -P
      _ZSH_GIT_HISTORY_ROOT=""
    fi
  fi
}

autoload -U add-zsh-hook
add-zsh-hook chpwd _set_git_history
_set_git_history
