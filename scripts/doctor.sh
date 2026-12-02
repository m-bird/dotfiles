#!/usr/bin/env sh
set -eu

REPO_DIR=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
STATUS=0

. "$REPO_DIR/scripts/lib.sh"

ok() {
  printf '[doctor] OK    %s\n' "$*"
}

warn() {
  printf '[doctor] WARN  %s\n' "$*" >&2
  STATUS=1
}

info() {
  printf '[doctor] INFO  %s\n' "$*"
}

check_symlink() {
  file=$1

  if [ -L "$file" ] && [ ! -e "$file" ]; then
    warn "broken symlink: $file -> $(readlink "$file")"
  elif [ -L "$file" ]; then
    ok "symlink: $file -> $(readlink "$file")"
  elif [ -e "$file" ]; then
    warn "regular file: $file"
  else
    warn "missing: $file"
  fi
}

check_stow() {
  if ! command -v stow >/dev/null 2>&1; then
    warn "stow not found"
    return
  fi

  if stow_version_ok; then
    ok "stow version: $(stow --version 2>&1 | head -n 1)"
  else
    warn "stow version too old: $(stow --version 2>&1 | head -n 1)"
  fi
}

check_broken_links() {
  for dir in \
    "$HOME/.config/zsh" \
    "$HOME/.config/git" \
    "$HOME/.config/tmux" \
    "$HOME/.config/nvim" \
    "$HOME/.config/herdr"
  do
    [ -d "$dir" ] || continue

    # パイプの右側はサブシェルになり warn の STATUS=1 が親に伝わらないので、
    # 結果を変数に受けてからリダイレクトで回す（POSIX sh ではこれが現在のシェルで実行される）
    broken=$(find "$dir" -maxdepth 5 -type l ! -exec test -e {} \; -print)
    while IFS= read -r link; do
      if [ -n "$link" ]; then warn "broken symlink: $link"; fi
    done <<EOF
$broken
EOF
  done
}

check_zsh() {
  if ! command -v zsh >/dev/null 2>&1; then
    warn "zsh not found"
    return
  fi

  if zsh -lic 'echo zsh-ok' 2>/dev/null | grep -q '^zsh-ok$'; then
    ok "zsh startup"
  else
    warn "zsh startup failed"
  fi
}

check_git() {
  if ! command -v git >/dev/null 2>&1; then
    warn "git not found"
    return
  fi

  if git config --global --includes --list --show-origin >/dev/null 2>&1 \
    && git config --includes --get user.name >/dev/null 2>&1; then
    ok "git global config"
  else
    warn "git global config failed"
  fi
}

check_tmux() {
  if ! command -v tmux >/dev/null 2>&1; then
    warn "tmux not found"
    return
  fi

  if tmux -L dotfiles-doctor -f "$HOME/.config/tmux/tmux.conf" start-server >/dev/null 2>&1; then
    tmux -L dotfiles-doctor kill-server >/dev/null 2>&1 || true
    ok "tmux config"
  else
    warn "tmux config failed"
  fi
}

check_nvim() {
  if ! command -v nvim >/dev/null 2>&1; then
    warn "nvim not found"
    return
  fi

  if nvim --headless +qa >/dev/null 2>&1; then
    ok "nvim config"
  else
    warn "nvim config failed"
  fi
}

check_secret_scan() {
  # `ghp[_]` is written as a character class so this file does not match its own
  # pattern (and the push guard's secret scan); the regex meaning is unchanged.
  pattern='ghp[_]|password[[:space:]]*=|api[_-]?key[[:space:]]*=|access[-_.]?token|secret[[:space:]]*='

  set -- "$REPO_DIR/home" "$REPO_DIR/docs" "$REPO_DIR/packages" \
    "$REPO_DIR/scripts" "$REPO_DIR/install.sh" "$REPO_DIR/README.md"

  for target in "$@"; do
    if [ ! -e "$target" ]; then
      warn "secret scan target missing: $target"
      return
    fi
  done

  # The scan itself must not abort the script under `set -e`: a "no match"
  # result is exit status 1, which is a normal outcome here.
  # doctor.sh is excluded: its own pattern definition would always self-match.
  set +e
  if command -v rg >/dev/null 2>&1; then
    hits=$(rg -l -i --glob '!doctor.sh' "$pattern" "$@" 2>/dev/null)
  else
    hits=$(grep -RIlE --exclude=doctor.sh "$pattern" "$@" 2>/dev/null)
  fi
  rc=$?
  set -e

  case "$rc" in
    0) warn "possible secret pattern found in public files: $(printf '%s' "$hits" | tr '\n' ' ')" ;;
    1) ok "secret scan" ;;
    *) warn "secret scan failed (exit $rc)" ;;
  esac
}

main() {
  info "OS: $(uname -s) $(uname -m)"
  info "HOME: $HOME"

  check_stow

  for file in \
    "$HOME/.zshenv" \
    "$HOME/.gitconfig" \
    "$HOME/.config/zsh/.zshenv" \
    "$HOME/.config/zsh/.zprofile" \
    "$HOME/.config/zsh/.zshrc" \
    "$HOME/.config/zsh/lib/brew.zsh" \
    "$HOME/.config/zsh/functions.d/git_repository.zsh" \
    "$HOME/.config/git/ignore" \
    "$HOME/.config/git/ghq.config" \
    "$HOME/.config/tmux/tmux.conf" \
    "$HOME/.config/nvim/init.vim" \
    "$HOME/.config/herdr/config.toml"
  do
    check_symlink "$file"
  done

  if [ -f "$HOME/.config/git/config.local" ]; then
    ok "local git config present"
  else
    warn "missing local git config: $HOME/.config/git/config.local"
  fi

  check_broken_links
  check_zsh
  check_git
  check_tmux
  check_nvim
  check_secret_scan

  exit "$STATUS"
}

main "$@"
