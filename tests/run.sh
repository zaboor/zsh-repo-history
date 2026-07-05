#!/usr/bin/env bash
# Test suite for zsh-repo-history. No test framework, no dependencies beyond
# bash + zsh + git, which this project already requires to be used at all.
# Run with: bash tests/run.sh
set -uo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PASS=0
FAIL=0
ESC=$'\033'

pass() { PASS=$((PASS + 1)); echo "  ok   - $1"; }
fail() { FAIL=$((FAIL + 1)); echo "  FAIL - $1"; }

assert_contains() {
  local haystack="$1" needle="$2" desc="$3"
  if [[ "$haystack" == *"$needle"* ]]; then pass "$desc"; else fail "$desc (expected to contain: $needle)"; fi
}
assert_not_contains() {
  local haystack="$1" needle="$2" desc="$3"
  if [[ "$haystack" != *"$needle"* ]]; then pass "$desc"; else fail "$desc (expected NOT to contain: $needle)"; fi
}
assert_file_exists() {
  local file="$1" desc="$2"
  if [[ -f "$file" ]]; then pass "$desc"; else fail "$desc (file missing: $file)"; fi
}
assert_equals() {
  local actual="$1" expected="$2" desc="$3"
  if [[ "$actual" == "$expected" ]]; then pass "$desc"; else fail "$desc (expected [$expected], got [$actual])"; fi
}

new_fake_home() {
  mktemp -d "${TMPDIR:-/tmp}/zsh-repo-history-test.XXXXXX"
}

# A directory containing a fake `uname` that reports Linux, for exercising
# the macOS-only guard without actually needing a Linux box. Prepend it to
# PATH so it shadows the real `uname`.
fake_linux_uname_bin() {
  local bin_dir
  bin_dir="$(mktemp -d "${TMPDIR:-/tmp}/zsh-repo-history-test.XXXXXX")"
  cat > "$bin_dir/uname" <<'EOF'
#!/bin/sh
echo "Linux"
EOF
  chmod +x "$bin_dir/uname"
  echo "$bin_dir"
}

echo "== install.sh: fresh install with defaults =="
FAKE_HOME="$(new_fake_home)"
HOME="$FAKE_HOME" bash "$REPO_DIR/install.sh" <<< "$(printf '\n\n')" >/dev/null 2>&1
assert_file_exists "$FAKE_HOME/.zsh-repo-history/history.zsh" "installs history.zsh"
assert_file_exists "$FAKE_HOME/.zsh-repo-history/config.zsh" "installs config.zsh"
zshrc="$(cat "$FAKE_HOME/.zshrc" 2>/dev/null || true)"
assert_contains "$zshrc" "# >>> zsh-repo-history: auto-managed, do not edit >>>" "adds start marker to .zshrc"
assert_contains "$zshrc" "source \"$FAKE_HOME/.zsh-repo-history/history.zsh\"" ".zshrc sources the installed copy"
# 0700, not umask-default 755: the history filenames leak repo names, so
# other local users must not be able to list the directory.
perms="$(stat -f '%Lp' "$FAKE_HOME/.zsh_history_repos" 2>/dev/null || true)"
assert_equals "$perms" "700" "history directory is created with mode 0700"
rm -rf "$FAKE_HOME"

echo "== install.sh: re-running does not duplicate the block =="
FAKE_HOME="$(new_fake_home)"
HOME="$FAKE_HOME" bash "$REPO_DIR/install.sh" <<< "$(printf '\n\n')" >/dev/null 2>&1
HOME="$FAKE_HOME" bash "$REPO_DIR/install.sh" <<< "$(printf '\n\n')" >/dev/null 2>&1
count="$(grep -c '# >>> zsh-repo-history' "$FAKE_HOME/.zshrc")"
assert_equals "$count" "1" "exactly one start marker after two installs"
rm -rf "$FAKE_HOME"

echo "== install.sh: re-installs do not accumulate blank lines in .zshrc =="
# Regression test: each install printf's one blank line ahead of its block,
# and the removal pass used to leave that blank behind - so .zshrc grew by
# one empty line per re-install, forever.
FAKE_HOME="$(new_fake_home)"
HOME="$FAKE_HOME" bash "$REPO_DIR/install.sh" <<< "$(printf '\n\n')" >/dev/null 2>&1
lines_after_first="$(wc -l < "$FAKE_HOME/.zshrc" | tr -d ' ')"
HOME="$FAKE_HOME" bash "$REPO_DIR/install.sh" <<< "$(printf '\n\n')" >/dev/null 2>&1
HOME="$FAKE_HOME" bash "$REPO_DIR/install.sh" <<< "$(printf '\n\n')" >/dev/null 2>&1
lines_after_third="$(wc -l < "$FAKE_HOME/.zshrc" | tr -d ' ')"
assert_equals "$lines_after_third" "$lines_after_first" ".zshrc line count is identical after the first and third install"
rm -rf "$FAKE_HOME"

echo "== install.sh: preserves a symlinked ~/.zshrc across re-install =="
FAKE_HOME="$(new_fake_home)"
real_zshrc="$FAKE_HOME/dotfiles-zshrc"
: > "$real_zshrc"
ln -s "$real_zshrc" "$FAKE_HOME/.zshrc"
HOME="$FAKE_HOME" bash "$REPO_DIR/install.sh" <<< "$(printf '\n\n')" >/dev/null 2>&1
HOME="$FAKE_HOME" bash "$REPO_DIR/install.sh" <<< "$(printf '\n\n')" >/dev/null 2>&1
if [[ -L "$FAKE_HOME/.zshrc" ]]; then pass "~/.zshrc is still a symlink after two installs"; else fail "~/.zshrc is still a symlink after two installs (got replaced with a regular file)"; fi
target="$(readlink "$FAKE_HOME/.zshrc" 2>/dev/null || true)"
assert_equals "$target" "$real_zshrc" "symlink still points at the original dotfiles file"
count="$(grep -c '# >>> zsh-repo-history' "$real_zshrc" 2>/dev/null || true)"
assert_equals "$count" "1" "exactly one start marker written into the real target file"
rm -rf "$FAKE_HOME"

echo "== install.sh: refuses to touch .zshrc with an unterminated marker block =="
FAKE_HOME="$(new_fake_home)"
mkdir -p "$FAKE_HOME"
cat > "$FAKE_HOME/.zshrc" <<'EOF'
# some existing content
# >>> zsh-repo-history: auto-managed, do not edit >>>
source "/somewhere/history.zsh"
# no matching end marker below - simulates a hand-edited/corrupted block
echo "this line must survive"
EOF
before="$(cat "$FAKE_HOME/.zshrc")"
out="$(HOME="$FAKE_HOME" bash "$REPO_DIR/install.sh" <<< "$(printf '\n\n')" 2>&1)"; status=$?
assert_contains "$out" "[error]" "prints an error instead of editing the file"
after="$(cat "$FAKE_HOME/.zshrc")"
assert_equals "$after" "$before" ".zshrc content is completely unchanged"
if [[ "$status" -ne 0 ]]; then pass "install.sh exits non-zero"; else fail "install.sh exits non-zero"; fi
rm -rf "$FAKE_HOME"

echo "== install.sh: rejects a relative history directory =="
FAKE_HOME="$(new_fake_home)"
out="$(HOME="$FAKE_HOME" bash "$REPO_DIR/install.sh" <<< "$(printf '%s\n%s\n\n' "abcd" "$FAKE_HOME/valid-hist")" 2>&1)"
assert_contains "$out" "[error]" "prints an error for a relative path"
conf="$(cat "$FAKE_HOME/.zsh-repo-history/config.zsh" 2>/dev/null || true)"
assert_contains "$conf" "ZSH_REPO_HISTORY_DIR=\"$FAKE_HOME/valid-hist\"" "eventually accepts the valid absolute path"
rm -rf "$FAKE_HOME"

echo "== install.sh: rejects a double-quote in the path (injection guard) =="
FAKE_HOME="$(new_fake_home)"
marker="$FAKE_HOME/pwned-test-marker"
out="$(HOME="$FAKE_HOME" bash "$REPO_DIR/install.sh" <<< "$(printf '%s\n%s\n\n' "$FAKE_HOME/evil\"; touch $marker" "$FAKE_HOME/valid-hist")" 2>&1)"
assert_contains "$out" "[error]" "prints an error for a quote in the path"
assert_file_exists "$FAKE_HOME/.zsh-repo-history/config.zsh" "still completes install after re-prompting"
if [[ -f "$marker" ]]; then fail "quote-injection was NOT blocked"; else pass "no injected command executed"; fi
rm -rf "$FAKE_HOME"

echo "== install.sh: rejects \$, backtick and backslash in the path (expanded when config.zsh is sourced) =="
# Regression test for a real hole: only double quotes used to be rejected, but
# the path is written into config.zsh inside a double-quoted zsh string - so a
# \$(...) or backtick answer passed validation and then *executed* on every
# shell startup, and the dir the installer mkdir'd/write-checked (the literal
# string) was not the dir the hook resolved at runtime.
FAKE_HOME="$(new_fake_home)"
marker="$FAKE_HOME/pwned-test-marker"
out="$(HOME="$FAKE_HOME" bash "$REPO_DIR/install.sh" <<< "$(printf '%s\n%s\n%s\n%s\n\n' \
  "$FAKE_HOME/evil-\$(touch $marker)" \
  "$FAKE_HOME/evil-\`touch $marker\`" \
  "$FAKE_HOME/evil-\\backslash" \
  "$FAKE_HOME/valid-hist")" 2>&1)"
err_count="$(grep -c '\[error\]' <<< "$out")"
assert_equals "$err_count" "3" "each of \$, backtick and backslash is rejected with an error"
conf="$(cat "$FAKE_HOME/.zsh-repo-history/config.zsh" 2>/dev/null || true)"
assert_contains "$conf" "ZSH_REPO_HISTORY_DIR=\"$FAKE_HOME/valid-hist\"" "eventually accepts the clean path"
# Belt and braces: source the generated config the way history.zsh does and
# confirm nothing executes as a side effect.
HOME="$FAKE_HOME" zsh -c "source '$FAKE_HOME/.zsh-repo-history/config.zsh'" >/dev/null 2>&1
if [[ -f "$marker" ]]; then fail "expansion-injection was NOT blocked"; else pass "sourcing config.zsh executes no injected command"; fi
rm -rf "$FAKE_HOME"

echo "== install.sh: rejects a history directory it can't write to =="
FAKE_HOME="$(new_fake_home)"
mkdir -p "$FAKE_HOME/readonly-parent"
chmod 555 "$FAKE_HOME/readonly-parent"
out="$(HOME="$FAKE_HOME" bash "$REPO_DIR/install.sh" <<< "$(printf '%s\n%s\n\n' "$FAKE_HOME/readonly-parent/history" "$FAKE_HOME/valid-hist2")" 2>&1)"
assert_contains "$out" "[error]" "prints an error for an unwritable path"
conf="$(cat "$FAKE_HOME/.zsh-repo-history/config.zsh" 2>/dev/null || true)"
assert_contains "$conf" "ZSH_REPO_HISTORY_DIR=\"$FAKE_HOME/valid-hist2\"" "eventually accepts a writable path"
chmod 755 "$FAKE_HOME/readonly-parent"
rm -rf "$FAKE_HOME"

echo "== install.sh: expands a leading ~ to \$HOME =="
FAKE_HOME="$(new_fake_home)"
HOME="$FAKE_HOME" bash "$REPO_DIR/install.sh" <<< "$(printf '~/my-hist\n\n')" >/dev/null 2>&1
conf="$(cat "$FAKE_HOME/.zsh-repo-history/config.zsh")"
assert_contains "$conf" "ZSH_REPO_HISTORY_DIR=\"$FAKE_HOME/my-hist\"" "~ expands to the fake HOME"
rm -rf "$FAKE_HOME"

echo "== install.sh: writes into \$ZDOTDIR/.zshrc when ZDOTDIR is set =="
FAKE_HOME="$(new_fake_home)"
ZDOTDIR_DIR="$FAKE_HOME/zdotdir"
mkdir -p "$ZDOTDIR_DIR"
HOME="$FAKE_HOME" ZDOTDIR="$ZDOTDIR_DIR" bash "$REPO_DIR/install.sh" <<< "$(printf '\n\n')" >/dev/null 2>&1
assert_file_exists "$ZDOTDIR_DIR/.zshrc" "writes to \$ZDOTDIR/.zshrc, not \$HOME/.zshrc"
if [[ -f "$FAKE_HOME/.zshrc" ]]; then fail "should not also write to \$HOME/.zshrc when ZDOTDIR is set"; else pass "does not also write to \$HOME/.zshrc when ZDOTDIR is set"; fi
rm -rf "$FAKE_HOME"

echo "== install.sh: rejects a non-numeric 'last commands' answer =="
FAKE_HOME="$(new_fake_home)"
out="$(HOME="$FAKE_HOME" bash "$REPO_DIR/install.sh" <<< "$(printf '\nabc\n3\n')" 2>&1)"
assert_contains "$out" "[error]" "prints an error for a non-numeric value"
conf="$(cat "$FAKE_HOME/.zsh-repo-history/config.zsh")"
assert_contains "$conf" 'ZSH_REPO_HISTORY_LAST_COMMANDS="3"' "eventually accepts the numeric value"
rm -rf "$FAKE_HOME"

echo "== install.sh: refuses to run on non-macOS =="
FAKE_HOME="$(new_fake_home)"
FAKE_BIN="$(fake_linux_uname_bin)"
out="$(HOME="$FAKE_HOME" PATH="$FAKE_BIN:$PATH" bash "$REPO_DIR/install.sh" <<< "$(printf '\n\n')" 2>&1)"
assert_contains "$out" "macOS" "prints a macOS-only error"
if [[ -d "$FAKE_HOME/.zsh-repo-history" ]]; then fail "should not install anything on non-macOS"; else pass "no install directory created on non-macOS"; fi
rm -rf "$FAKE_HOME" "$FAKE_BIN"

echo "== history.zsh: refuses to run on non-macOS =="
FAKE_HOME="$(new_fake_home)"
FAKE_BIN="$(fake_linux_uname_bin)"
mkdir -p "$FAKE_HOME/repo" "$FAKE_HOME/histdir"
git -C "$FAKE_HOME/repo" init -q
out="$(cd "$FAKE_HOME/repo" && PATH="$FAKE_BIN:$PATH" ZSH_REPO_HISTORY_DIR="$FAKE_HOME/histdir" zsh -c "
  source '$REPO_DIR/lib/history.zsh'
  history
" 2>&1)"
assert_contains "$out" "macOS" "prints a macOS-only error"
assert_not_contains "$out" "saved to:" "does not attempt to scope history"
# Regression test for the color/TTY-gating fix: this error used to be
# unconditionally wrapped in a raw ANSI escape code. Command substitution
# output is never a real terminal, so with the -t 1 gate in place it must
# come through as plain text here.
assert_not_contains "$out" "$ESC" "macOS-only error has no raw escape codes (stdout isn't a real terminal here)"
rm -rf "$FAKE_HOME" "$FAKE_BIN"

echo "== history.zsh: scopes a separate history file per git repo =="
# Check the "saved to:" path the hook reports for each repo, rather than
# checking for the physical file on disk - fc -p doesn't write the file
# until a real command actually runs, so no file exists yet at this point.
# histdir is deliberately NOT pre-created here, so this test also covers
# the hook creating it itself - with mode 0700, asserted below.
FAKE_HOME="$(new_fake_home)"
mkdir -p "$FAKE_HOME/repo-a" "$FAKE_HOME/repo-b"
git -C "$FAKE_HOME/repo-a" init -q
git -C "$FAKE_HOME/repo-b" init -q
out="$(cd "$FAKE_HOME/repo-a" && ZSH_REPO_HISTORY_DIR="$FAKE_HOME/histdir" zsh -c "
  source '$REPO_DIR/lib/history.zsh'
  cd '$FAKE_HOME/repo-b'
" 2>&1)"
saved_to_lines="$(grep -c 'saved to:' <<< "$out")"
assert_equals "$saved_to_lines" "2" "hook fires once per repo"
path_a="$(grep 'saved to:' <<< "$out" | head -1 | sed 's/.*saved to: //')"
path_b="$(grep 'saved to:' <<< "$out" | tail -1 | sed 's/.*saved to: //')"
if [[ "$path_a" != "$path_b" ]]; then pass "repo-a and repo-b get distinct history file paths"; else fail "repo-a and repo-b got distinct history file paths (both were $path_a)"; fi
perms="$(stat -f '%Lp' "$FAKE_HOME/histdir" 2>/dev/null || true)"
assert_equals "$perms" "700" "hook creates the history directory with mode 0700"
# Regression test: the banner is dim-colored (SGR 2) when stdout is a real
# terminal, gated the same way as the macOS-only error above. Command
# substitution is never a real terminal, so no escape codes should appear
# here even though the banner is colored in an interactive shell.
assert_not_contains "$out" "$ESC" "banner lines have no raw escape codes (stdout isn't a real terminal here)"
rm -rf "$FAKE_HOME"

echo "== history.zsh: banner goes to stderr, so command substitution stays clean =="
# Regression test for a real bug: the banner/preview used to be echoed to
# stdout, and chpwd hooks also fire inside \$( ) subshells - so e.g.
# \`branch=\$(cd ~/repo && git branch --show-current)\` captured the two
# banner lines prepended to the real output. Everything the hook prints
# must land on stderr, leaving stdout to the user's own commands.
FAKE_HOME="$(new_fake_home)"
mkdir -p "$FAKE_HOME/repo" "$FAKE_HOME/histdir"
git -C "$FAKE_HOME/repo" init -q
stdout_only="$(cd "$FAKE_HOME" && ZSH_REPO_HISTORY_DIR="$FAKE_HOME/histdir" zsh -c "
  source '$REPO_DIR/lib/history.zsh'
  captured=\$(cd '$FAKE_HOME/repo' && echo REAL-OUTPUT)
  printf '%s' \"\$captured\"
" 2>/dev/null)"
assert_equals "$stdout_only" "REAL-OUTPUT" "command substitution captures only the real command's output"
stderr_only="$(cd "$FAKE_HOME" && ZSH_REPO_HISTORY_DIR="$FAKE_HOME/histdir" zsh -c "
  source '$REPO_DIR/lib/history.zsh'
  cd '$FAKE_HOME/repo'
" 2>&1 1>/dev/null)"
assert_contains "$stderr_only" "saved to:" "banner still reaches the user via stderr"
rm -rf "$FAKE_HOME"

echo "== history.zsh: a git-tracked \$HOME is treated as 'not a repo', but real repos inside it still work =="
# Guards against a git-tracked $HOME (dotfiles tracked directly rather than
# via --git-dir/--work-tree) swallowing every directory under it - Desktop,
# Documents, $HOME itself - into one shared history file instead of falling
# back to global history like a non-repo directory should. A real repo
# nested inside must still get scoped normally.
FAKE_HOME="$(new_fake_home)"
mkdir -p "$FAKE_HOME/plain-dir" "$FAKE_HOME/real-repo" "$FAKE_HOME/histdir"
git -C "$FAKE_HOME" init -q
git -C "$FAKE_HOME/real-repo" init -q
out="$(HOME="$FAKE_HOME" ZSH_REPO_HISTORY_DIR="$FAKE_HOME/histdir" zsh -c "
  cd '$FAKE_HOME/plain-dir'
  source '$REPO_DIR/lib/history.zsh'
  cd '$FAKE_HOME/real-repo'
" 2>&1)"
saved_to_count="$(grep -c 'saved to:' <<< "$out")"
assert_equals "$saved_to_count" "1" "history is scoped exactly once (only for the nested real repo, not \$HOME)"
assert_contains "$out" "history for 'real-repo' saved to:" "the one scoping event is for the real nested repo"
rm -rf "$FAKE_HOME"

echo "== history.zsh: 'last N commands' preview reads from the file, not live fc -l =="
# Regression test for a real bug: the preview used to call \`fc -l\` right after
# \`fc -p\`, which silently fails (output discarded) the first time this hook
# fires - i.e. exactly the case simulated here: source, with no interactive
# commands run first, and a history file that already has content.
FAKE_HOME="$(new_fake_home)"
mkdir -p "$FAKE_HOME/repo" "$FAKE_HOME/histdir"
git -C "$FAKE_HOME/repo" init -q
# Hash the *resolved* path (pwd -P), matching what `git rev-parse --show-toplevel`
# returns inside history.zsh - on macOS $TMPDIR lives under /var/folders, which
# is itself a symlink to /private/var/folders, so the raw path would hash
# differently than the one the script actually computes.
repo_real_path="$(cd "$FAKE_HOME/repo" && pwd -P)"
repo_hash="$(printf '%s' "$repo_real_path" | md5)"
hist_file="$FAKE_HOME/histdir/repo_${repo_hash}"
cat > "$hist_file" << EOF
: 1783260222:0;echo one
: 1783260222:0;echo two
: 1783260222:0;echo three
EOF
out="$(cd "$FAKE_HOME/repo" && ZSH_REPO_HISTORY_DIR="$FAKE_HOME/histdir" zsh -c "
  source '$REPO_DIR/lib/history.zsh'
" 2>&1)"
assert_contains "$out" "echo one" "preview shows a pre-existing history entry (1)"
assert_contains "$out" "echo two" "preview shows a pre-existing history entry (2)"
assert_contains "$out" "echo three" "preview shows a pre-existing history entry (3)"
rm -rf "$FAKE_HOME"

echo "== history.zsh: ZSH_REPO_HISTORY_LAST_COMMANDS=0 disables the preview =="
FAKE_HOME="$(new_fake_home)"
mkdir -p "$FAKE_HOME/repo" "$FAKE_HOME/histdir"
git -C "$FAKE_HOME/repo" init -q
out="$(cd "$FAKE_HOME/repo" && ZSH_REPO_HISTORY_DIR="$FAKE_HOME/histdir" ZSH_REPO_HISTORY_LAST_COMMANDS=0 zsh -c "
  source '$REPO_DIR/lib/history.zsh'
" 2>&1)"
assert_not_contains "$out" "last 0 commands" "no preview header when disabled"
rm -rf "$FAKE_HOME"

echo "== history.zsh: a variable set before sourcing wins over an installed config.zsh =="
# The README's manual-install instructions say to set ZSH_REPO_HISTORY_* before
# the `source` line. config.zsh (sourced by history.zsh when present) used to
# plain-assign its values, silently overriding those - its assignments are
# guarded with [[ -z ... ]] so the pre-set value must win, while the config
# value must still apply when nothing is pre-set.
FAKE_HOME="$(new_fake_home)"
HOME="$FAKE_HOME" bash "$REPO_DIR/install.sh" <<< "$(printf '%s\n\n' "$FAKE_HOME/installer-hist")" >/dev/null 2>&1
mkdir -p "$FAKE_HOME/repo"
git -C "$FAKE_HOME/repo" init -q
preset_out="$(cd "$FAKE_HOME/repo" && HOME="$FAKE_HOME" ZSH_REPO_HISTORY_DIR="$FAKE_HOME/manual-hist" zsh -c "
  source '$REPO_DIR/lib/history.zsh'
" 2>&1)"
assert_contains "$preset_out" "saved to: $FAKE_HOME/manual-hist/" "pre-set ZSH_REPO_HISTORY_DIR wins over config.zsh"
config_out="$(cd "$FAKE_HOME/repo" && HOME="$FAKE_HOME" zsh -c "
  source '$REPO_DIR/lib/history.zsh'
" 2>&1)"
assert_contains "$config_out" "saved to: $FAKE_HOME/installer-hist/" "config.zsh value still applies when nothing is pre-set"
rm -rf "$FAKE_HOME"

echo "== history.zsh: 'history' alias omits fc's event number =="
# Regression test: fc's leading number is a per-shell counter, not a stable
# id, so two shells sharing a repo's history file (two tabs, see below) would
# show the *same* command under two *different* numbers. The alias should not
# print that number at all.
FAKE_HOME="$(new_fake_home)"
mkdir -p "$FAKE_HOME/repo" "$FAKE_HOME/histdir"
git -C "$FAKE_HOME/repo" init -q
out="$(cd "$FAKE_HOME/repo" && ZSH_REPO_HISTORY_DIR="$FAKE_HOME/histdir" ZSH_REPO_HISTORY_LAST_COMMANDS=0 zsh -f -i <<EOF 2>&1
source '$REPO_DIR/lib/history.zsh'
echo hello
history
exit
EOF
)"
# Match a number immediately followed by a timestamp then the command - the
# fc -l default format ("    1  2026-...  echo hello") - without anchoring to
# line start, since the captured tty output has prompt text/escape codes
# ahead of it.
event_number_pattern='[0-9]+[[:space:]]+[0-9]{4}-[0-9]{2}-[0-9]{2}[[:space:]][0-9]{2}:[0-9]{2}:[0-9]{2}[[:space:]]+echo hello'
if [[ "$out" =~ $event_number_pattern ]]; then
  fail "history output should not have a leading event-number column before the timestamp"
else
  pass "history line has no leading event-number column"
fi
assert_contains "$out" "echo hello" "history line still shows the command"
rm -rf "$FAKE_HOME"

echo "== history.zsh: two shells open in the same repo (two tabs) share history content =="
# This is the scenario from the two-tabs bug report: two shells both cd into
# the same repo and thus share one history file. The first tab's commands
# should show up in the second tab's \`history\` output. (Their fc event
# numbers won't match between tabs - that's expected, see the test above -
# but the actual command content must.)
FAKE_HOME="$(new_fake_home)"
mkdir -p "$FAKE_HOME/repo" "$FAKE_HOME/histdir"
git -C "$FAKE_HOME/repo" init -q
# Tab 1 runs and exits first, flushing its history to the shared file.
(cd "$FAKE_HOME/repo" && ZSH_REPO_HISTORY_DIR="$FAKE_HOME/histdir" ZSH_REPO_HISTORY_LAST_COMMANDS=0 zsh -f -i > /dev/null 2>&1 <<EOF
source '$REPO_DIR/lib/history.zsh'
echo cmdA1
echo cmdA2
exit
EOF
)
tab2_out="$(cd "$FAKE_HOME/repo" && ZSH_REPO_HISTORY_DIR="$FAKE_HOME/histdir" ZSH_REPO_HISTORY_LAST_COMMANDS=0 zsh -f -i <<EOF 2>&1
source '$REPO_DIR/lib/history.zsh'
echo cmdB1
history
exit
EOF
)"
assert_contains "$tab2_out" "cmdA1" "tab 2's history includes tab 1's command (1)"
assert_contains "$tab2_out" "cmdA2" "tab 2's history includes tab 1's command (2)"
assert_contains "$tab2_out" "cmdB1" "tab 2's history includes its own command"
rm -rf "$FAKE_HOME"

echo
echo "== Results: $PASS passed, $FAIL failed =="
[[ "$FAIL" -eq 0 ]]
