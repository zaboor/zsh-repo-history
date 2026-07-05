# Manual / agent review checklist

`tests/run.sh` covers everything that can be asserted deterministically with
bash + zsh + git. The items below can't be — each needs a real terminal, a
real dotfile manager, a fresh interactive session, or a human judgment call
about clarity. If you're an agent picking this up: actually perform the
setup and action for each item (spin up a terminal, install a tool, read
the output) rather than reasoning about the code in the abstract - that's
the point of these being separate from the automated suite.

For each item, report pass/fail and, on fail, what you saw instead of what
was expected.

---

## 1. Color is legible in a real terminal

**Why this can't be a script test:** `tests/run.sh` can only assert the
*absence* of ANSI codes in non-terminal output (see the `history.zsh:
macOS-only error has no raw escape codes` test) - it can't render color and
judge whether it's readable, and there's no portable way to allocate a real
pty from a plain bash/zsh/git test suite.

**Setup:** Open an actual interactive terminal window (e.g. Terminal.app or
iTerm2). Try at least one light-background profile and one dark-background
profile.

**Action:** Run `./install.sh` interactively in each profile and read the
output: the bold title, the dim `[default]` hints in each prompt, a red
`[error]` (trigger one by entering a relative path when asked for the
history directory), and the green `Done.` line at the end. Then open a new
shell and `cd` into a git repo: the `[zsh-repo-history] history for '...'
saved to: ...` banner and the `--- last N commands ---` block should render
dim as well.

**Expected:** All five are clearly legible against the background in both
profiles - none should be low-contrast or invisible.

---

## 2. Symlinked `~/.zshrc` survives a real dotfile manager, not just a synthetic symlink

**Why this can't be a script test:** `tests/run.sh` verifies the `cp`-not-`mv`
fix against a hand-crafted `ln -s`, which proves the mechanism works but not
that it matches how real tools lay out symlinks (chezmoi's target symlinks,
GNU Stow's tree-folding, yadm's alternate-file handling, etc.).

**Setup:** Set up a throwaway dotfiles repo with one of chezmoi, GNU Stow,
or yadm, managing a `.zshrc` file, so `~/.zshrc` ends up as a symlink created
by that tool (not `ln -s` run by hand).

**Action:** Run `./install.sh` twice against that `~/.zshrc`.

**Expected:** `~/.zshrc` is still the tool's symlink afterward (the tool's
own status/diff command - `chezmoi diff`, `stow -n`, `yadm status` - reports
no unexpected divergence), and the real file inside the dotfiles repo
contains exactly one copy of the `zsh-repo-history` block.

---

## 3. Fresh end-to-end install, as a first-time user would actually experience it

**Why this can't be a script test:** the automated tests source `history.zsh`
directly or run `install.sh` non-interactively with piped answers - they
never go through an actual new login/interactive shell the way a real user
would after installing.

**Setup:** A real macOS account (or a throwaway user) with a normal,
pre-existing `~/.zshrc` (some aliases, a prompt customization, etc. - not an
empty file).

**Action:** Clone the repo, run `./install.sh` accepting the defaults, then
open a *brand new* terminal window (not just `source ~/.zshrc` in the same
session). `cd` into a couple of different git repos and back out to a
non-repo directory.

**Expected:** The banner appears on each `cd` into a repo with the correct
repo name and path; `history` shows human-readable timestamps scoped to
that repo; leaving all repos returns to normal global history; everything
that was already in `~/.zshrc` (the pre-existing aliases/prompt) still
works unchanged.

---

## 4. Two real terminal tabs/panes sharing one repo's history

**Why this can't be a script test:** `tests/run.sh` simulates this with two
sequential `zsh -f -i <<EOF ... EOF` invocations, which proves the history
*file* is shared but not real concurrent terminal behavior (prompt redraws,
job control, actual simultaneous writes).

**Setup:** Two real terminal tabs, or two iTerm2 split panes, or two tmux
panes - not simulated shells.

**Action:** `cd` both into the same git repo. Run different commands in
each, switching focus back and forth a few times.

**Expected:** Running `history` in either pane eventually shows commands
run in both, matching what the README's "two tabs" scenario promises.

---

## 5. Someone unfamiliar with the project can understand the prompts and errors without reading the README first

**Why this can't be a script test:** this is a judgment call about clarity
of wording, which has no pass/fail condition a script can check.

**Setup:** Show the raw output of `install.sh`'s prompts (`History files
directory`, `Recent commands to show on cd`) and its validation errors
(relative path, quote in path, non-numeric answer), plus `history.zsh`'s
non-macOS error, to someone who has not read this project's README.

**Action:** Ask them to explain, in their own words, what each prompt is
asking for and what each error is telling them to do differently.

**Expected:** They can correctly explain all of them unaided. Any prompt or
error they can't explain, or explain incorrectly, is a wording problem to
fix.

---

## 6. The hook survives a deferred-loading plugin manager

**Why this can't be a script test:** this depends on the internals of
third-party plugin managers (zinit's turbo/wait mode, zsh-defer, and
similar), which load some plugins *after* the rest of `.zshrc` has already
run - for speed. `install.sh` always appends its block at the end of
`.zshrc`, so it's usually the last thing to load, but a plugin deferred past
even that point could still reset `HISTSIZE`/`SAVEHIST`, redefine the
`history` alias, or - worse - replace `chpwd` as a plain function instead of
registering through `add-zsh-hook`, silently breaking this tool's hook with
no error at all. None of that can be faked convincingly without the actual
third-party tool.

**Setup:** A real zsh config using zinit in turbo/wait mode (or zsh-defer,
or another deferred-loading plugin manager), with at least one plugin
deferred to load after `zsh-repo-history`'s block.

**Action:** Open a new shell, `cd` into a couple of git repos, run `history`
in each.

**Expected:** The banner still appears on each `cd`, and `history` is still
scoped per-repo - i.e. nothing loaded later silently undid the hook. If it
did, note which plugin/setting was responsible.
