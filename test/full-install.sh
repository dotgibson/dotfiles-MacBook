#!/usr/bin/env bash
# test/full-install.sh — install everything on a throwaway Mac and check it.
# Run by .github/workflows/full-install.yml. It REMOVES Homebrew first, so that the run starts
# where a new Mac does. Never run it on a Mac you keep; it refuses unless CI says it is one.
set -uo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." || exit 1
[[ "$(uname -s)" == Darwin ]] || {
  echo "macOS only" >&2
  exit 1
}
[[ "${GITHUB_ACTIONS:-}" == true ]] || {
  echo "throwaway machines only (not a GitHub runner)" >&2
  exit 1
}

rc=0
ok() { printf '  ok   %s\n' "$*"; }
bad() {
  printf '  FAIL %s\n' "$*" >&2
  rc=1
}
check() { # check <what> <command...>
  local what="$1" out
  shift
  if out="$("$@" 2>&1)"; then ok "$what"; else bad "$what: $(tail -n 15 <<<"$out")"; fi
}
section() { printf '\n== %s\n' "$*"; }
export DOTFILES_NO_AUTOTMUX=1 TERM=xterm-256color
log="$(mktemp -d)"

section "start without Homebrew, as a new Mac does"
if curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/uninstall.sh -o "$log/uninstall.sh" &&
  NONINTERACTIVE=1 /bin/bash "$log/uninstall.sh" --force >"$log/uninstall.log" 2>&1; then
  ok "Homebrew removed"
else
  # The uninstaller exits non-zero when files it does not own are left behind.
  tail -n 5 "$log/uninstall.log"
fi
# What the uninstaller leaves behind (dangling completion links, mostly) a new Mac does not have.
sudo rm -rf /opt/homebrew
hash -r
if command -v brew >/dev/null; then
  echo "Homebrew is still here, so this would not test its installation" >&2
  exit 1
fi

section "bootstrap"
# No terminal: a question or a password prompt has to fail here instead of waiting.
./bootstrap.sh </dev/null 2>&1 | tee "$log/first.log"
status="${PIPESTATUS[0]}"
if ((status == 0)); then ok "bootstrap"; else bad "bootstrap exited $status"; fi
eval "$(/opt/homebrew/bin/brew shellenv)"

section "bootstrap again changes nothing"
if ./bootstrap.sh </dev/null >"$log/second.log" 2>&1; then ok "second run"; else bad "second run: $(tail -n 30 "$log/second.log")"; fi
if grep -q 'brew bundle already satisfied' "$log/second.log"; then ok "no package was missing"; else bad "the second run installed packages again"; fi
check "make brew-check" make brew-check

section "the shell"
/bin/zsh -lic core-doctor </dev/null 2>&1 | tee "$log/doctor.log"
status="${PIPESTATUS[0]}"
if ((status != 0)); then
  bad "core-doctor exited $status"
elif grep -v '✗ expected but missing' "$log/doctor.log" | grep -q '✗'; then
  bad "core-doctor reports something missing"
else
  ok "core-doctor misses nothing"
fi
complaint="$(/bin/zsh -lic true </dev/null 2>&1 >/dev/null)"
if [[ -z "$complaint" ]]; then ok "zsh starts without a complaint"; else bad "zsh says: $complaint"; fi
check "up -n" /bin/zsh -lic 'up -n'

section "tmux"
check "tmux starts with the configuration" tmux new-session -d -s t
tmux kill-server

section "Neovim"
# Lazy notes a plugin that failed and still quits with 0, so ask it, and for the reason.
# Its "docs" step does not count: it fails on a plugin whose doc folder has no help file.
failed='lua for _, p in ipairs(require("lazy").plugins()) do for _, t in ipairs(p._.tasks or {}) do if t.name ~= "docs" and t:has_errors() then print("\nfailed: " .. p.name .. ", " .. t.name .. ": " .. t:output()) vim.g.failed = 1 end end end if vim.g.failed then vim.cmd("cquit") end'
nvim --headless '+Lazy! restore' "+$failed" +qa >"$log/nvim.log" 2>&1 || bad "plugin install: $(tail -n 20 "$log/nvim.log")"
if nvim --headless README.md +qa >"$log/nvim2.log" 2>&1 && ! grep -qE 'E[0-9]+:|Error' "$log/nvim2.log"; then
  ok "Neovim starts"
else
  bad "Neovim does not start cleanly: $(cat "$log/nvim2.log")"
fi

section "desktop"
for app in AeroSpace Ghostty Karabiner-Elements Raycast 1Password; do
  if [[ -d "/Applications/$app.app" ]]; then ok "$app"; else bad "$app is not in /Applications"; fi
done
brew services list

exit "$rc"
