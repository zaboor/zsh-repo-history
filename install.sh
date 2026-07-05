#!/usr/bin/env bash
#
# Interactive installer for zsh-repo-history.
# Safe to re-run: it replaces its own block in ~/.zshrc instead of duplicating it.
set -euo pipefail

# This relies on BSD md5 and BSD `date -r <epoch>` (see lib/history.zsh),
# neither of which exists/behaves the same on Linux/GNU - fail loudly here
# rather than letting someone hit a cryptic error (or silently wrong
# timestamps) partway through using it.
if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "[error] zsh-repo-history only supports macOS (relies on BSD md5 and BSD \`date -r\`). Detected: $(uname -s)." >&2
  exit 1
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# Respect $ZDOTDIR (common with XDG-tidy dotfiles setups and Prezto's default
# install): if it's set, that's where zsh actually looks for .zshrc, not
# $HOME - writing into $HOME/.zshrc in that case would silently do nothing,
# since zsh never reads that file at startup.
ZSHRC="${ZDOTDIR:-$HOME}/.zshrc"

# Everything actually used at shell-startup time lives here, independent of
# where this repo was cloned - so the clone can be deleted after installing.
# Upgrading means running a newer version's install.sh, not `git pull`.
INSTALL_DIR="$HOME/.zsh-repo-history"
CONF_FILE="$INSTALL_DIR/config.zsh"
LIB_FILE="$INSTALL_DIR/history.zsh"
MARKER_START="# >>> zsh-repo-history: auto-managed, do not edit >>>"
MARKER_END="# <<< zsh-repo-history: auto-managed, do not edit <<<"
# Detection uses just the stable "# >>> zsh-repo-history" / "# <<< zsh-repo-history"
# prefixes rather than the full marker text above, so if the wording after the
# name ever changes in a future version, old blocks are still found and
# replaced instead of becoming an orphaned duplicate.
MARKER_PREFIX_START="# >>> zsh-repo-history"
MARKER_PREFIX_END="# <<< zsh-repo-history"

DEFAULT_HISTORY_DIR="$HOME/.zsh_history_repos"
DEFAULT_LAST_COMMANDS="5"

# Only color the output if stdout is a real terminal that supports it and
# NO_COLOR (https://no-color.org) isn't set - same policy history.zsh uses.
# Otherwise leave these empty so redirected/piped output stays plain text.
if [[ -z "${NO_COLOR:-}" && -t 1 ]] && command -v tput >/dev/null 2>&1 && [[ "$(tput colors 2>/dev/null || echo 0)" -ge 8 ]]; then
  BOLD="$(tput bold)"
  DIM="$(tput dim)"
  GREEN="$(tput setaf 2)"
  RED="$(tput setaf 1)"
  RESET="$(tput sgr0)"
else
  BOLD=""; DIM=""; GREEN=""; RED=""; RESET=""
fi

ask() {
  # ask <prompt> <default> -> prints the answer (default if empty input)
  local prompt="$1" default="$2" answer
  read -r -p "$prompt ${DIM}[$default]${RESET}: " answer
  echo "${answer:-$default}"
}

err() {
  echo "${RED}[error]${RESET} $1" >&2
}

echo "${BOLD}zsh-repo-history installer${RESET}"
echo "------------------------"

while true; do
  history_dir="$(ask "History files directory" "$DEFAULT_HISTORY_DIR")"

  # Expand a leading ~ ourselves - the value gets baked into config.zsh as a
  # quoted string, so zsh will never tilde-expand it at that point.
  case "$history_dir" in
    "~") history_dir="$HOME" ;;
    "~/"*) history_dir="$HOME/${history_dir#\~/}" ;;
  esac

  if [[ "$history_dir" != /* ]]; then
    err "Please enter an absolute path (starting with / or ~/) - a relative path would land in a different place every time depending on your cwd."
    continue
  fi
  # The value gets baked into config.zsh inside a double-quoted zsh string,
  # where `$` and backticks are *expanded* every time a shell starts -
  # running whatever they contain as a command - and `\` and `"` change how
  # the string parses. Any of them also means the literal path mkdir'd and
  # write-checked below would differ from the path the hook resolves at
  # runtime, so reject them all up front.
  if [[ "$history_dir" == *'"'* || "$history_dir" == *'$'* || \
        "$history_dir" == *'`'* || "$history_dir" == *'\'* ]]; then
    err "Path can't contain \" \$ \` or \\ characters - the value is written into a zsh config file, where they'd be expanded or even run as a command."
    continue
  fi
  # Create it now and confirm it's writable, rather than deferring to
  # history.zsh's own `mkdir -p` - that would fail silently (no test
  # framework, no error surfaced) on every single `cd` from then on instead
  # of once, here, where it's an obvious and fixable install-time error.
  # 0700 to match history.zsh: history filenames leak repo names, so other
  # local users shouldn't be able to list the directory.
  if ! mkdir -p -m 700 "$history_dir" 2>/dev/null || [[ ! -w "$history_dir" ]]; then
    err "Can't create or write to '$history_dir' - check the path and permissions, then try again."
    continue
  fi
  break
done

while true; do
  last_commands="$(ask "Recent commands to show on cd (0 to disable)" "$DEFAULT_LAST_COMMANDS")"
  [[ "$last_commands" =~ ^[0-9]+$ ]] && break
  err "Please enter a non-negative whole number."
done

mkdir -p "$INSTALL_DIR"

# Copy the library file into the stable install dir - the source of truth
# after this point is $INSTALL_DIR, not the clone this script runs from.
cp "$SCRIPT_DIR/lib/history.zsh" "$LIB_FILE"

# Write config file with only the overrides that differ from the default,
# so the file stays small and its contents are obviously meaningful. Each
# assignment is guarded with [[ -z ... ]] so a variable set before a manual
# `source lib/history.zsh` (the README's documented override mechanism)
# still wins over a leftover answer from an earlier install.sh run.
{
  echo "# Written by zsh-repo-history install.sh on $(date '+%Y-%m-%d %H:%M:%S')"
  echo "# Regenerated from your answers each time install.sh runs - hand edits here"
  echo "# will be lost the next time you (re)install."
  [[ "$history_dir" != "$DEFAULT_HISTORY_DIR" ]] && \
    echo "[[ -z \"\${ZSH_REPO_HISTORY_DIR:-}\" ]] && ZSH_REPO_HISTORY_DIR=\"$history_dir\""
  [[ "$last_commands" != "$DEFAULT_LAST_COMMANDS" ]] && \
    echo "[[ -z \"\${ZSH_REPO_HISTORY_LAST_COMMANDS:-}\" ]] && ZSH_REPO_HISTORY_LAST_COMMANDS=\"$last_commands\""
} > "$CONF_FILE"

# Build the marker-delimited block to insert into ~/.zshrc.
block="$MARKER_START"$'\n'
block+="source \"$LIB_FILE\""$'\n'
block+="$MARKER_END"

touch "$ZSHRC"
if grep -qF "$MARKER_PREFIX_START" "$ZSHRC"; then
  # Replace any existing block(s) in place (portable awk instead of sed -i,
  # whose in-place flag differs between BSD and GNU). Matches on the stable
  # prefix so it also cleans up blocks written by older versions of this
  # installer whose full marker text was worded differently.
  #
  # Back up first: a corrupted/hand-edited block (start marker with no
  # matching end marker) would otherwise make the awk pass below silently
  # drop everything after it, and the .bak gives an easy way back even if
  # something else about this rewrite goes wrong.
  cp "$ZSHRC" "$ZSHRC.bak"
  tmp="$(mktemp)"
  # Blank lines are held back one line and dropped if the start marker comes
  # right after: the blank line printf'd ahead of the block on every install
  # would otherwise survive each removal and pile up one-per-reinstall.
  if ! awk -v start="$MARKER_PREFIX_START" -v end="$MARKER_PREFIX_END" '
    index($0, start) == 1 { skipping=1; blank=0; next }
    index($0, end) == 1   { skipping=0; next }
    skipping { next }
    { if (blank) print ""; blank=0 }
    $0 == "" { blank=1; next }
    { print }
    END { if (skipping) exit 1; if (blank) print "" }
  ' "$ZSHRC" > "$tmp"; then
    rm -f "$tmp"
    err "Found a '$MARKER_PREFIX_START' line in $ZSHRC with no matching '$MARKER_PREFIX_END' after it - refusing to touch the file automatically, since that would silently delete everything below it. Please fix or remove that block by hand (a backup of the untouched file is at $ZSHRC.bak), then re-run this script."
    exit 1
  fi
  # cp (not mv) the rewritten content back over $ZSHRC: if $ZSHRC is a
  # symlink (common with dotfile managers like chezmoi/stow/yadm), cp writes
  # through it into the real target file, whereas mv would replace the
  # symlink itself with a plain file and silently detach it from wherever it
  # pointed.
  cp "$tmp" "$ZSHRC"
  rm -f "$tmp"
fi
printf '\n%s\n' "$block" >> "$ZSHRC"

echo
echo "${GREEN}Done.${RESET} Added to $ZSHRC:"
echo "${DIM}$block${RESET}"
echo
# Bold: this is the one action the user still has to take - without it the
# green "Done." above reads as "finished" and people close the terminal.
echo "${BOLD}Run 'source ~/.zshrc' or restart your shell to start using it.${RESET}"
echo
# Shown once, here, on purpose - not on every cd by the hook itself. Install
# time is the one moment the user is actually reading this tool's output.
# Dim, like the [default] hints: it's a footer aside, not an instruction.
echo "${DIM}Found a bug, have an idea, or want to say thanks with a star?${RESET}"
echo "${DIM}-> https://github.com/zaboor/zsh-repo-history${RESET}"
