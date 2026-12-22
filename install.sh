#!/usr/bin/env bash

set -euo pipefail

SSH_DIR="$HOME/.ssh"
KEY_PATH="$SSH_DIR/id_ed25519"

info() { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m!!\033[0m %s\n' "$*" >&2; }

ask() {
  local prompt="$1" reply
  read -r -p "$prompt" reply </dev/tty
  printf '%s' "$reply"
}

confirm() {
  local reply
  reply="$(ask "$1 [y/N] ")"
  [[ "$reply" =~ ^[Yy]$ ]]
}

wait_for_enter() {
  ask "$1" >/dev/null
}

setup_ssh() {
  info "Checking SSH setup"

  if [ -d "$SSH_DIR" ] && compgen -G "$SSH_DIR/id_*" >/dev/null &&
    [ -n "$(find "$SSH_DIR" -maxdepth 1 -name 'id_*' ! -name '*.pub' -print -quit)" ]; then
    info "Existing SSH key found in $SSH_DIR, skipping key creation"
    return
  fi

  warn "No SSH key found in $SSH_DIR"
  if ! confirm "Create a new ed25519 key?"; then
    info "Skipping key creation"
    return
  fi

  mkdir -p "$SSH_DIR"
  chmod 700 "$SSH_DIR"

  local default_comment comment
  default_comment="${USER:-$(id -un)}@${HOSTNAME:-$(cat /etc/hostname 2>/dev/null || uname -n)}"
  comment="$(ask "Key comment [$default_comment]: ")"
  comment="${comment:-$default_comment}"

  ssh-keygen -t ed25519 -C "$comment" -f "$KEY_PATH" </dev/tty

  echo
  info "Public key (add it to GitHub: https://github.com/settings/ssh/new):"
  echo
  cat "$KEY_PATH.pub"
  echo

  wait_for_enter "Press Enter once the key has been added to GitHub... "
  test_github
}

test_github() {
  info "Testing GitHub connection"
  # ssh -T exits with 1 on successful authentication, so don't rely on the exit code
  local out
  out="$(ssh -T -o StrictHostKeyChecking=accept-new git@github.com 2>&1 || true)"
  echo "$out"
  if grep -q "successfully authenticated" <<<"$out"; then
    info "GitHub authentication works"
  else
    warn "GitHub authentication failed"
    if confirm "Retry?"; then
      test_github
    fi
  fi
}

main() {
  setup_ssh

  echo
  wait_for_enter "SSH done. Press Enter to continue with the next steps... "
  # next tasks go here
}

main "$@"
