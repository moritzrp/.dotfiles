#!/usr/bin/env bash

set -euo pipefail

SSH_DIR="$HOME/.ssh"
KEY_PATH="$SSH_DIR/id_ed25519"
DOTFILES_DIR="$HOME/.dotfiles"
DOTFILES_REPO="git@github.com:moritzrp/.dotfiles.git"
PKG_MANAGER=""
APT_UPDATED=0

info() { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m!!\033[0m %s\n' "$*" >&2; }
die() {
  printf '\033[1;31mxx\033[0m %s\n' "$*" >&2
  exit 1
}

as_root() {
  if [ "$(id -u)" -eq 0 ]; then
    "$@"
  elif command -v sudo >/dev/null; then
    sudo "$@"
  else
    die "Root privileges required for: $* (sudo not found)"
  fi
}

detect_package_manager() {
  if command -v dnf >/dev/null; then
    PKG_MANAGER="dnf"
  elif command -v apt-get >/dev/null; then
    PKG_MANAGER="apt"
  else
    die "Unsupported system: neither dnf nor apt found"
  fi
  info "Using package manager: $PKG_MANAGER"
}

install_packages() {
  case "$PKG_MANAGER" in
  dnf)
    as_root dnf install -y "$@"
    ;;
  apt)
    if [ "$APT_UPDATED" -eq 0 ]; then
      as_root apt-get update
      APT_UPDATED=1
    fi
    as_root apt-get install -y "$@"
    ;;
  esac
}

ensure_git() {
  command -v git >/dev/null && return
  info "git not found, installing it"
  install_packages git
  command -v git >/dev/null || die "git installation failed"
}

ensure_ssh() {
  command -v ssh >/dev/null && command -v ssh-keygen >/dev/null && return
  info "SSH client not found, installing it"
  case "$PKG_MANAGER" in
  dnf) install_packages openssh-clients ;;
  apt) install_packages openssh-client ;;
  esac
  command -v ssh-keygen >/dev/null || die "SSH client installation failed"
}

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
  ensure_ssh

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

clone_dotfiles() {
  info "Setting up $DOTFILES_DIR"
  ensure_git

  export GIT_SSH_COMMAND="ssh -o StrictHostKeyChecking=accept-new"

  if [ -e "$DOTFILES_DIR" ]; then
    local origin=""
    [ -d "$DOTFILES_DIR/.git" ] && origin="$(git -C "$DOTFILES_DIR" remote get-url origin 2>/dev/null || true)"
    if [[ "$origin" == *moritzrp/.dotfiles* ]]; then
      info "Already cloned, pulling latest changes"
      git -C "$DOTFILES_DIR" pull --ff-only ||
        warn "Could not update $DOTFILES_DIR, continuing with the existing checkout"
    else
      warn "$DOTFILES_DIR exists but isn't a clone of $DOTFILES_REPO, skipping"
    fi
    return
  fi

  git clone "$DOTFILES_REPO" "$DOTFILES_DIR" ||
    die "Clone failed. Check that your SSH key is added to GitHub."
}

main() {
  detect_package_manager
  setup_ssh
  clone_dotfiles
}

main "$@"
