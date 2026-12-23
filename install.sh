#!/usr/bin/env bash

set -euo pipefail

SSH_DIR="$HOME/.ssh"
KEY_PATH="$SSH_DIR/id_ed25519"
DOTFILES_DIR="$HOME/.dotfiles"
DOTFILES_REPO="git@github.com:moritzrp/.dotfiles.git"
NVIM_URL="https://github.com/neovim/neovim"
DIRECTORIES=(
  "$HOME/projects/github"
  "$HOME/projects/omterra"
)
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
  *)
    die "install_packages called before detect_package_manager"
    ;;
  esac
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

install_nvim() {
  info "Checking Neovim"

  local arch
  case "$(uname -m)" in
  x86_64) arch="x86_64" ;;
  aarch64 | arm64) arch="arm64" ;;
  *) die "Unsupported architecture for Neovim: $(uname -m)" ;;
  esac

  local latest installed=""
  latest="$(curl -fsSLI -o /dev/null -w '%{url_effective}' "$NVIM_URL/releases/latest")"
  latest="${latest##*/}"
  [[ "$latest" == v* ]] || die "Could not determine the latest Neovim version"

  if command -v nvim >/dev/null; then
    installed="$(nvim --version 2>/dev/null | awk 'NR == 1 { print $2 }')"
  fi

  if [ "$installed" = "$latest" ]; then
    info "Neovim $installed is up to date"
    return
  fi

  info "Installing Neovim $latest${installed:+ (currently $installed)}"

  local name="nvim-linux-$arch" tmp
  tmp="$(mktemp -d)"
  curl -fL --progress-bar -o "$tmp/$name.tar.gz" "$NVIM_URL/releases/download/$latest/$name.tar.gz"
  as_root rm -rf "/opt/$name"
  as_root tar -C /opt -xzf "$tmp/$name.tar.gz"
  as_root ln -sf "/opt/$name/bin/nvim" /usr/local/bin/nvim
  rm -rf "$tmp"
}

link_file() {
  local src="$1" dest="$2"

  if [ -L "$dest" ] && [ "$(readlink -f "$dest")" = "$(readlink -f "$src")" ]; then
    info "$dest already links to $src"
    return
  fi

  mkdir -p "$(dirname "$dest")"
  if [ -e "$dest" ] || [ -L "$dest" ]; then
    local backup="$dest.bak-$(date +%Y%m%d%H%M%S)"
    warn "$dest exists, backing it up to $backup"
    mv "$dest" "$backup"
  fi

  ln -s "$src" "$dest"
  info "Linked $dest -> $src"
}

link_config() {
  local name
  for name in "$@"; do
    link_file "$DOTFILES_DIR/config/$name" "$HOME/.config/$name"
  done
}

link_dotfiles() {
  info "Linking dotfiles"
  link_file "$DOTFILES_DIR/.bashrc" "$HOME/.bashrc"
  link_config tmux
}

install_atuin() {
  if ! confirm "Run atuin setup?"; then
    info "Skipping atuin setup"
    return
  fi
  curl --proto '=https' --tlsv1.2 -LsSf https://setup.atuin.sh | sh
}

install_lazygit() {
  if ! confirm "Run lazygit setup?"; then
    info "Skipping lazygit setup"
    return
  fi
  curl -fsSL https://raw.githubusercontent.com/jesseduffield/lazygit/HEAD/install.sh | sh
}

install_nix() {
  if ! confirm "Run nix setup?"; then
    info "Skipping nix setup"
    return
  fi
  curl --proto '=https' --tlsv1.2 -L https://nixos.org/nix/install | sh -s -- --daemon
}

setup_git_identity() {
  info "Checking git identity"

  local name email
  name="$(git config --global --get user.name || true)"
  email="$(git config --global --get user.email || true)"

  if [ -z "$name" ]; then
    while [ -z "$name" ]; do
      name="$(ask "Git user name: ")"
    done
    git config --global user.name "$name"
  fi

  if [ -z "$email" ]; then
    info "Your GitHub email (or noreply address) is listed at https://github.com/settings/emails"
    while [ -z "$email" ]; do
      email="$(ask "Git email: ")"
    done
    git config --global user.email "$email"
  fi

  info "Git identity: $name <$email>"
}

create_directories() {
  info "Creating directories"
  local dir
  for dir in "${DIRECTORIES[@]}"; do
    mkdir -p "$dir"
  done
}

main() {
  info "Installing base requirements"
  detect_package_manager
  create_directories
  install_packages gawk tar gzip git fd-find direnv tmux
  setup_git_identity
  setup_ssh
  clone_dotfiles
  link_dotfiles
  install_nvim
  install_atuin
  install_lazygit
  install_nix
}

main "$@"
