# zsh-repo-history

[![Buy Me A Coffee](https://img.shields.io/badge/Buy%20Me%20A%20Coffee-support-ffdd00?logo=buy-me-a-coffee&logoColor=black)](https://buymeacoffee.com/grzesiekzas)

A zsh hook that gives every git repo its own command history. macOS + zsh only.

## Problem

By default zsh keeps one global history file, so running `history` inside `project-a` shows commands you ran in `project-b` last week. This hook switches your shell's history file automatically whenever you `cd`, based on which git repo you're in.

## Idea

```
$ cd ~/code/next-app
[zsh-repo-history] history for 'next-app' saved to: /Users/you/.zsh_history_repos/next-app_4f0eb0319619f1662c879f20d40c9787
--- last 5 commands ---
  2026-07-01 09:12:03  npx prisma migrate dev --name add_avatar_column
  2026-07-01 09:14:22  npx prisma studio
  2026-07-01 09:20:01  docker compose exec app sh
  2026-07-02 08:40:11  npx next build && npx next start
  2026-07-02 08:55:40  git rebase -i HEAD~5
```

`cd` into a different repo and `history` shows only that repo's commands. `cd` outside of any git repo and you're back to your normal global history.

## How to

### Install

```sh
git clone https://github.com/zaboor/zsh-repo-history.git
cd zsh-repo-history
./install.sh
```

The installer asks where to store history files (rejecting the answer on the spot if it's not an absolute path or isn't actually writable, rather than failing silently later on every `cd`), copies the actual script into `~/.zsh-repo-history/`, and adds a block like this to `${ZDOTDIR:-~}/.zshrc` (respecting `$ZDOTDIR` if you have it set, since that's where zsh actually looks):

```
# >>> zsh-repo-history: auto-managed, do not edit >>>
...
# <<< zsh-repo-history: auto-managed, do not edit <<<
```

The comment lines mark where that block starts and ends, so if you run `install.sh` again to change your answer, it finds and replaces that exact block instead of appending a second copy underneath it.

Everything your shell actually loads at startup lives in `~/.zsh-repo-history/`, not in the cloned repo — so once `install.sh` has run, you can delete the clone. To upgrade later, pull down a newer version of this repo and run its `install.sh` again; it overwrites `~/.zsh-repo-history/` with the new version. There's no `git pull`-to-upgrade path by design — installing a new version is a deliberate step, not something that happens silently underneath you.

### Manual install

If you'd rather not run a script, source the file directly from your `.zshrc` (this ties your shell to the location of this repo, unlike `install.sh`, which copies it elsewhere first):

```sh
source /path/to/zsh-repo-history/lib/history.zsh
```

Set any of the variables below *before* the `source` line to override their defaults.

### Configuration

| Variable | Default |
|---|---|
| `ZSH_REPO_HISTORY_DIR` | `~/.zsh_history_repos` |
| `ZSH_REPO_HISTORY_HISTSIZE` / `ZSH_REPO_HISTORY_SAVEHIST` | `10000` |
| `ZSH_REPO_HISTORY_LAST_COMMANDS` | `5` (0 disables the recent-commands preview) |

### Uninstall

Everything this tool touches lives in three places, so removing it is three steps:

1. Delete the marker-delimited block (shown above, from `# >>> zsh-repo-history` to `# <<< zsh-repo-history`) from `${ZDOTDIR:-~}/.zshrc`. If you installed manually, remove your `source .../lib/history.zsh` line instead.
2. Optionally delete the per-repo histories themselves: `rm -rf ~/.zsh_history_repos`. If you picked a custom directory during install, its path is recorded in `~/.zsh-repo-history/config.zsh` as `ZSH_REPO_HISTORY_DIR` (no such line there means you're on the default) — which is why this step comes before deleting that directory in step 3. Leave the histories in place if you might reinstall later and want them back.
3. `rm -rf ~/.zsh-repo-history` — the installed script and config. Skip this if you installed manually; there's nothing there.

New shells are back on normal global zsh history after step 1 alone; steps 2 and 3 just clean up files nothing references anymore.

### Run the tests

```sh
bash tests/run.sh
```

No test framework or dependencies beyond bash/zsh/git, which you need to use this project anyway. Each test spins up an isolated fake `$HOME` (via `mktemp`), runs `install.sh` or sources `lib/history.zsh` against it, and cleans up after itself — nothing touches your real `~/.zshrc`. Runs automatically on every push/PR via GitHub Actions (macOS runner, since this project is macOS-only).

A handful of things (color legibility in a real terminal, symlink handling under a real dotfile manager, prompt/error wording clarity) can't be asserted by a script — see [`tests/manual-review.md`](tests/manual-review.md) for those, written so a human or an AI agent can actually carry out the check.

## Requirements / caveats

macOS + zsh only, tied to two pieces of BSD userland:

- `md5` to hash the repo path. The GNU/Linux equivalent, `md5sum`, exists but writes a different output format.
- `date -r <epoch>` to format timestamps. On GNU `date`, `-r` means something different entirely (show a file's mtime, not interpret the argument as epoch seconds) — so this wouldn't error on Linux, it would silently print wrong timestamps.

Because of that second one, both `install.sh` and `lib/history.zsh` check `uname -s` up front and refuse to run with a clear error on anything other than Darwin, instead of failing partway through or producing subtly wrong output. No cross-platform support is planned right now — PRs welcome if you want to add it.

If `$HOME` itself is a git repo (dotfiles tracked directly rather than via a bare repo's `--git-dir`/`--work-tree`), this hook treats it as if you weren't in a repo at all — otherwise every directory under `$HOME` that isn't inside its own deeper repo (Desktop, Documents, `$HOME` itself) would get lumped into one shared history file instead of using your normal global history. Real repos nested inside are unaffected and still get scoped normally.

## License

MIT — see [LICENSE](LICENSE).
