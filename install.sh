#!/usr/bin/env bash
# =============================================================================
# dotfiles – Install Script
# =============================================================================
# Installs the packages for this distro and links the configs into $HOME
# with GNU Stow. Each top-level folder below is a Stow package that mirrors
# $HOME (common/.config/nvim -> ~/.config/nvim):
#
#   common/     always linked (nvim, kitty, starship, bash, rofi, wallpapers)
#   xfce/       XFCE (the fallback X11 session)
#   hyprland/   Hyprland + Quickshell (skipped while it has no configs)
#
# system/ holds files that go outside $HOME (copied with sudo, not linked).
#
# Package lists: packages/<distro>.txt (arch, fedora, ubuntu), picked from
# /etc/os-release.
#
# Usage:
#   chmod +x install.sh
#   ./install.sh [-y|--yes] [command] [environment...]
#
# Options:
#   -y, --yes  Answer every question with its default, without prompting
#              (environments: xfce, SSH server: no, optional deps: skip)
#
# Commands:
#   install   Install packages and link configs (default)
#   link      Only link configs with stow (no packages, no services)
#   unlink    Remove the links made by stow
#   backup    Backup current ~/.config to archive
#   restore   Restore from a backup archive
#   list      List available backups
#
# Environments (install / link): xfce hyprland. "common" is always included.
# Without environment arguments the script asks which ones to enable.
# =============================================================================

set -euo pipefail

# ── Colors ───────────────────────────────────────────────────────────────────
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[0;33m'
CYAN='\033[0;36m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Only the colors are escapes; the message is printed as is (a unit name
# such as app-nm\x2dapplet@autostart.service keeps its backslash)
log()  { printf '%b[✓]%b %s\n' "$GREEN" "$NC" "$*"; }
warn() { printf '%b[!]%b %s\n' "$YELLOW" "$NC" "$*"; }
err()  { printf '%b[✗]%b %s\n' "$RED" "$NC" "$*"; }
info() { printf '%b[i]%b %s\n' "$CYAN" "$NC" "$*"; }
step() { printf '%b[→]%b %s\n' "$BLUE" "$NC" "$*"; }

# Asks a question and prints the answer; an empty answer gives the default.
# With --yes (or no input, e.g. < /dev/null) the default is used without
# waiting. The question goes to stderr, so it shows inside $(...).
ask() {
  local question="$1" default="$2" answer=""
  if [[ -n "${ASSUME_YES}" ]]; then
    echo "${question}${default} (--yes)" >&2
  else
    read -r -p "$question" answer || answer=""
  fi
  echo "${answer:-$default}"
}

# ── Directories ──────────────────────────────────────────────────────────────
DOTFILES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
CONFIG_DST="${HOME}/.config"
BACKUPS_DIR="${DOTFILES_DIR}/.backups"
PACKAGES_DIR="${DOTFILES_DIR}/packages"
DM_UNIT_LINK="/etc/systemd/system/display-manager.service"
GREETD_DIR="/etc/greetd"
PAM_DIR="/etc/pam.d"
SYSUSERS_DIR="/etc/sysusers.d"
UDEV_RULES_DIR="/etc/udev/rules.d"
# Printing and removable drives (Configurações → Dispositivos)
AVAHI_CONF="/etc/avahi/avahi-daemon.conf"
NSSWITCH_CONF="/etc/nsswitch.conf"
UDISKS_DIR="/etc/udisks2"
# A DNS name checked before and after nsswitch.conf changes (offline: only localhost)
NSS_CHECK_NAME="archlinux.org"

# System language and keyboard: the console, X11/Wayland (XFCE, cage and the
# login screen read it from localectl) and Hyprland (hypr/modules/input.lua)
SYSTEM_LOCALE="pt_BR.UTF-8"
CONSOLE_KEYMAP="br-abnt2"
XKB_LAYOUT="br"
XKB_MODEL="abnt2"
LOCALE_GEN="/etc/locale.gen"
# Login screen (Quickshell in cage): its files under /etc/greetd, root's,
# copied by this explicit list (repo path → path inside
# ${GREETD_DIR}/quickshell); its state (last user and session) in the
# greeter's own cache folder
GREETER_CACHE="/var/cache/qs-greeter"
GREETER_FILES=(
  "system/greetd/quickshell/shell.qml:shell.qml"
  "system/greetd/quickshell/Greeter.qml:Greeter.qml"
  "system/greetd/quickshell/greeter/GreeterState.qml:greeter/GreeterState.qml"
  "system/greetd/quickshell/greeter/sessions.js:greeter/sessions.js"
  "hyprland/.config/quickshell/theme/Theme.qml:theme/Theme.qml"
  "hyprland/.config/quickshell/lock/LockBackground.qml:lock/LockBackground.qml"
  "hyprland/.config/quickshell/lock/BigClock.qml:lock/BigClock.qml"
  "hyprland/.config/quickshell/lock/UserCard.qml:lock/UserCard.qml"
  "hyprland/.config/quickshell/lock/PasswordField.qml:lock/PasswordField.qml"
  "hyprland/.config/quickshell/lock/StatusIcons.qml:lock/StatusIcons.qml"
  "hyprland/.config/quickshell/lock/text.js:lock/text.js"
  "hyprland/.config/quickshell/lock/HaloText.qml:lock/HaloText.qml"
  "hyprland/.config/quickshell/lock/Backdrop.qml:lock/Backdrop.qml"
  "hyprland/.config/quickshell/lock/backdrop.js:lock/backdrop.js"
)

# Wallpaper in common/.config/wallpapers (also the default of xfce-wallpaper)
WALLPAPER_FILE="wallpaper-padrao.png"

# Background shared by the lock and login screens; the default picture until
# one is chosen (lock/BackgroundPicker)
SHARED_LOGIN_DIR="/usr/local/share/dotfiles/login"
LOGIN_DEFAULT_FILE="fundo-login-padrao.png"

# Optional environments (Stow packages next to common/), in menu order
ENVS_AVAILABLE=(xfce hyprland)
SELECTED_ENVS=()

# Set by -y / --yes: every question takes its default
ASSUME_YES=""

# Configs this repo no longer has: their ~/.config/<name> links (stow's or
# the old install.sh's) now point at nothing (remove_dropped_links)
DROPPED_CONFIGS=(alacritty i3)

# Folders shared by several packages. Stow must link what is inside them,
# never the folder itself: a linked ~/.config would put every app's config
# inside the repo. ~/.config/systemd/user holds only drop-ins from the repo,
# but "systemctl --user enable" writes its links there too. systemd ignores a
# drop-in folder that is a link, so the folder is real and only the .conf
# inside is linked (another service's drop-in needs its own entry).
SHARED_DIRS=(.config .config/autostart .config/systemd .config/systemd/user .config/systemd/user/hypridle.service.d .local .local/bin .local/share .local/share/icons .local/share/applications)

# ── Distro ───────────────────────────────────────────────────────────────────
# Maps /etc/os-release to a package list: arch, fedora, ubuntu (or unknown)
detect_distro() {
  local ids=""
  if [[ -r /etc/os-release ]]; then
    ids="$(. /etc/os-release && echo "${ID:-} ${ID_LIKE:-}")"
  fi
  case " ${ids} " in
    *" arch "*)                echo arch ;;
    *" fedora "*)              echo fedora ;;
    *" ubuntu "*|*" debian "*) echo ubuntu ;;
    *)                         echo unknown ;;
  esac
}

# ── Backup helpers ────────────────────────────────────────────────────────────
backup_config() {
  local timestamp backup_file
  timestamp=$(date +%Y%m%d_%H%M%S)
  backup_file="${BACKUPS_DIR}/config_${timestamp}.tar.gz"

  mkdir -p "${BACKUPS_DIR}"

  if [[ -d "${CONFIG_DST}" ]]; then
    step "Creating backup: ${backup_file}"
    tar -czf "${backup_file}" -C "$(dirname "${CONFIG_DST}")" "$(basename "${CONFIG_DST}")" 2>/dev/null || true
    log "Backup created: ${backup_file}"
    return 0
  else
    warn "No ~/.config directory found to backup"
    return 1
  fi
}

restore_config() {
  local backup_file="$1"

  if [[ ! -f "${backup_file}" ]]; then
    err "Backup file not found: ${backup_file}"
    return 1
  fi

  step "Restoring from: ${backup_file}"
  tar -xzf "${backup_file}" -C "${HOME}" || {
    err "Failed to restore backup"
    return 1
  }
  log "Configuration restored successfully"
}

list_backups() {
  if [[ -d "${BACKUPS_DIR}" ]]; then
    echo ""
    info "Available backups:"
    ls -lh "${BACKUPS_DIR}"/config_*.tar.gz 2>/dev/null | awk '{print "  " $9 " (" $5 ")"}'
    echo ""
  else
    warn "No backups found"
  fi
}

usage() {
  echo "Usage: $0 [-y|--yes] [command] [environment...]"
  echo ""
  echo "Options:"
  echo "  -y, --yes Answer every question with its default (no prompts)"
  echo ""
  echo "Commands:"
  echo "  install   Install packages and link configs (default)"
  echo "  link      Only link configs with stow (no packages, no services)"
  echo "            and, for hyprland, compile the glass material's shader"
  echo "  unlink    Remove the links made by stow"
  echo "  backup    Backup current ~/.config to archive"
  echo "  restore   Restore from a backup archive"
  echo "  list      List available backups"
  echo ""
  echo "Environments: ${ENVS_AVAILABLE[*]} (common is always included)."
  echo "Without environments, install and link ask which ones to enable."
}

# ── Environments ─────────────────────────────────────────────────────────────
env_label() {
  case "$1" in
    xfce)     echo "XFCE" ;;
    hyprland) echo "Hyprland + Quickshell" ;;
    *)        echo "$1" ;;
  esac
}

# Menu default (and what --yes installs): every environment
env_default() {
  case "$1" in
    xfce|hyprland) echo y ;;
    *)             echo n ;;
  esac
}

is_known_env() {
  local env
  for env in "${ENVS_AVAILABLE[@]}"; do
    if [[ "$env" == "$1" ]]; then return 0; fi
  done
  return 1
}

has_env() {
  local env
  for env in "${SELECTED_ENVS[@]}"; do
    if [[ "$env" == "$1" ]]; then return 0; fi
  done
  return 1
}

# Fills SELECTED_ENVS from the arguments, or asks when there are none
choose_envs() {
  local env answer default
  SELECTED_ENVS=()

  if (( $# )); then
    for env in "$@"; do
      if [[ "$env" == "common" ]]; then continue; fi
      if ! is_known_env "$env"; then
        err "Unknown environment: ${env} (available: ${ENVS_AVAILABLE[*]})"
        exit 1
      fi
      if ! has_env "$env"; then SELECTED_ENVS+=("$env"); fi
    done
    return 0
  fi

  echo ""
  info "Which environments should be enabled? (common is always on)"
  for env in "${ENVS_AVAILABLE[@]}"; do
    default="$(env_default "$env")"
    if [[ "$default" == "y" ]]; then
      answer="$(ask "  ${env} ($(env_label "$env"))? [Y/n]: " y)"
    else
      answer="$(ask "  ${env} ($(env_label "$env"))? [y/N]: " n)"
    fi
    if [[ "${answer,,}" == y* ]]; then SELECTED_ENVS+=("$env"); fi
  done
}

# True when a package has nothing to link yet (only .gitkeep / README)
is_empty_package() {
  local found
  found="$(cd "${DOTFILES_DIR}/$1" && find . -type f ! -name .gitkeep ! -path './README*' -print -quit)"
  [[ -z "$found" ]]
}

# ── Packages ─────────────────────────────────────────────────────────────────
# Prints the packages of the given sections of a list, one per line.
# Format: see packages/arch.txt ([section] headers, '#' comments, "aur:" prefix).
read_packages() {
  local file="$1"
  shift
  awk -v want=" $* " '
    BEGIN { section = "common" }
    { sub(/#.*/, ""); gsub(/^[ \t\r]+|[ \t\r]+$/, "") }
    $0 == "" { next }
    /^\[.+\]$/ { section = substr($0, 2, length($0) - 2); next }
    index(want, " " section " ") && !seen[$0]++ { print }
  ' "$file"
}

pkg_install() {
  if (( $# == 0 )); then return 0; fi
  case "${DISTRO}" in
    arch)
      # The first call of the run also upgrades the system: installing from a
      # stale package database gives 404s on the mirrors or a partial upgrade
      if [[ -z "${PACMAN_SYNCED:-}" ]]; then
        sudo pacman -Syu --needed --noconfirm "$@"
        PACMAN_SYNCED=1
      else
        sudo pacman -S --needed --noconfirm "$@"
      fi
      ;;
    fedora)
      sudo dnf install -y "$@"
      ;;
    ubuntu)
      if [[ -z "${APT_UPDATED:-}" ]]; then
        sudo apt-get update
        APT_UPDATED=1
      fi
      sudo apt-get install -y "$@"
      ;;
    *)
      err "Unknown distro, cannot install: $*"
      return 1
      ;;
  esac
}

# paru from the AUR. makepkg also builds paru-debug (debug symbols, on by
# default in Arch's makepkg.conf): only paru itself is installed
bootstrap_paru() {
  local tmp
  pkg_install base-devel git
  tmp="$(mktemp -d)"
  git clone https://aur.archlinux.org/paru.git "$tmp/paru"
  (
    cd "$tmp/paru" || exit 1
    # -r: rust (build-only dependency) doesn't stay installed
    makepkg -sr --noconfirm || exit 1
    mapfile -t pkgs < <(makepkg --packagelist | grep -v -- '-debug-')
    sudo pacman -U --noconfirm "${pkgs[@]}"
  )
  rm -rf "$tmp"
}

install_aur() {
  local aur_helper="" helper

  for helper in paru yay; do
    if command -v "$helper" &>/dev/null; then
      aur_helper="$helper"
      break
    fi
  done

  if [[ -z "$aur_helper" ]]; then
    warn "No AUR helper (paru/yay) found. Installing paru..."
    bootstrap_paru
    aur_helper="paru"
    log "paru installed."
  fi

  info "Installing AUR packages with ${aur_helper}..."
  # --removemake: build-only dependencies (go, pnpm...) don't stay installed
  "$aur_helper" -S --needed --noconfirm --removemake "$@"
  log "AUR packages installed."
}

install_packages() {
  local list="${PACKAGES_DIR}/${DISTRO}.txt"
  local -a all=() repo_pkgs=() aur_pkgs=()
  local pkg

  if [[ "${DISTRO}" == "unknown" || ! -f "$list" ]]; then
    warn "No package list for this distro (see /etc/os-release). Skipping packages."
    return 0
  fi

  mapfile -t all < <(read_packages "$list" common "${SELECTED_ENVS[@]}")
  for pkg in "${all[@]}"; do
    if [[ "$pkg" == aur:* ]]; then
      aur_pkgs+=("${pkg#aur:}")
    else
      repo_pkgs+=("$pkg")
    fi
  done

  if (( ${#repo_pkgs[@]} )); then
    info "Installing packages from packages/${DISTRO}.txt (common ${SELECTED_ENVS[*]})..."
    pkg_install "${repo_pkgs[@]}"
    log "Packages installed."
  else
    warn "packages/${DISTRO}.txt is still a TODO. Skipping packages."
  fi

  if (( ${#aur_pkgs[@]} )); then
    if [[ "${DISTRO}" == "arch" ]]; then
      install_aur "${aur_pkgs[@]}"
    else
      warn "Ignoring AUR entries outside Arch: ${aur_pkgs[*]}"
    fi
  fi
}

# Neovim formatters / LSPs that need extra runtimes (Arch package names)
install_optional_deps() {
  local choice

  if [[ "${DISTRO}" != "arch" ]]; then
    info "Optional Neovim runtimes (Java, PHP, Go, Rust, Nix): install them with your package manager if needed."
    return 0
  fi

  echo ""
  info "Some Neovim plugins need additional runtimes for formatters / LSPs."
  echo "The following are OPTIONAL – only install what you actually use:"
  echo ""
  echo "  [1] Java  – jdk-openjdk  (jdtls, google-java-format)"
  echo "  [2] PHP   – php          (php-cs-fixer)"
  echo "  [3] Go    – go           (gofumpt)"
  echo "  [4] Rust  – rustup       (rustfmt, rust-analyzer)"
  echo "  [5] Nix   – nix          (alejandra formatter)"
  echo "  [6] ALL of the above"
  echo "  [0] Skip"
  echo ""

  choice="$(ask "Enter your choice (0-6): " 0)"

  case "$choice" in
    1) pkg_install jdk-openjdk ;;
    2) pkg_install php ;;
    3) pkg_install go ;;
    4)
      pkg_install rustup
      rustup default stable 2>/dev/null || true
      ;;
    5)
      if ! command -v nix &>/dev/null; then
        warn "Nix requires the multi-user install. See https://nixos.org/download"
      fi
      ;;
    6)
      pkg_install jdk-openjdk php go rustup
      rustup default stable 2>/dev/null || true
      ;;
    0) info "Skipping optional dependencies." ;;
    *) warn "Invalid choice. Skipping." ;;
  esac
}

# ── Services ─────────────────────────────────────────────────────────────────
# greetd shows the login screen for every environment (Hyprland, Xfce).
# Only enabled, not started: starting it now would switch to the login screen
# in the middle of the run. A LightDM set up by an older install.sh is
# replaced; any other display manager (gdm, sddm...) is kept.
enable_display_manager() {
  local current
  current="$(readlink -e "${DM_UNIT_LINK}" 2>/dev/null || true)"
  current="${current##*/}"

  case "$current" in
    "" | greetd.service) ;;
    lightdm.service)
      info "Replacing LightDM with greetd."
      sudo systemctl disable lightdm || warn "Could not disable lightdm."
      ;;
    *)
      info "Display manager already set (${current}), keeping it."
      return 0
      ;;
  esac

  if sudo systemctl enable greetd; then
    log "greetd enabled (login screen from the next boot)."
  else
    warn "Could not enable greetd."
  fi
}

enable_services() {
  local svc enable_sshd ssh_unit=sshd

  if [[ "${DISTRO}" == "ubuntu" ]]; then ssh_unit=ssh; fi

  info "Enabling system services..."

  for svc in NetworkManager bluetooth; do
    if sudo systemctl enable --now "$svc"; then
      log "${svc} enabled."
    else
      warn "Could not enable ${svc}."
    fi
  done
  sudo systemctl enable tailscaled 2>/dev/null || true

  if has_env xfce || has_env hyprland; then
    enable_display_manager
  fi

  # sshd opens remote login (password auth by default), so only on request
  enable_sshd="$(ask "Enable SSH server (${ssh_unit})? [y/N]: " n)"
  if [[ "${enable_sshd,,}" == "y" ]]; then
    sudo systemctl enable "${ssh_unit}"
    log "${ssh_unit} enabled."
  else
    info "Skipping ${ssh_unit}."
  fi
}

# ── Linking (GNU Stow) ───────────────────────────────────────────────────────
# XFCE writes machine data into the linked files: Wi-Fi network names in
# xfce4-panel.xml, monitor names and /home/<user> paths in xfce4-desktop.xml,
# the last window sizes in xfce4-desktop.xml and thunar.xml, the programs that
# sent a notification in xfce4-notifyd.xml. These git filters
# strip them on commit (see .gitattributes).
setup_git_filter() {
  if git -C "${DOTFILES_DIR}" rev-parse --git-dir &>/dev/null; then
    git -C "${DOTFILES_DIR}" config filter.xfce-panel.clean "awk -f tools/xfce-panel-clean.awk"
    git -C "${DOTFILES_DIR}" config filter.xfce-desktop.clean "awk -f tools/xfce-desktop-clean.awk"
    git -C "${DOTFILES_DIR}" config filter.xfce-thunar.clean "awk -f tools/xfce-thunar-clean.awk"
    git -C "${DOTFILES_DIR}" config filter.xfce-notifyd.clean "awk -f tools/xfce-notifyd-clean.awk"
    log "Git filters for xfce4-panel.xml, xfce4-desktop.xml, thunar.xml and xfce4-notifyd.xml configured."
  fi
}

ensure_stow() {
  if command -v stow &>/dev/null; then return 0; fi
  if [[ "${DISTRO}" == "unknown" ]]; then
    err "GNU Stow not found. Install it and run: $0 link"
    exit 1
  fi
  info "Installing GNU Stow..."
  pkg_install stow
}

is_shared_dir() {
  local dir
  for dir in "${SHARED_DIRS[@]}"; do
    if [[ "$dir" == "$1" ]]; then return 0; fi
  done
  return 1
}

# Clears the way for stow under $HOME for one package:
# - links into this repo are removed and made again by stow. This covers the
#   ~/.config/<name> links of the old install.sh, which pointed at the
#   repo's old .config/ folder and are now broken.
# - anything else in the way is renamed to <name>.bak (nothing is deleted)
# Shared folders (.config, ...) are entered instead of linked.
clear_stow_targets() {
  local pkg_dir="$1" rel="${2:-}"
  local src name dst target backup
  local skip_re='^(README|LICENSE).*$|^COPYING$'   # stow skips these too

  while IFS= read -r -d '' src; do
    name="${src##*/}"
    if [[ -z "$rel" && "$name" =~ $skip_re ]]; then continue; fi
    name="${rel:+${rel}/}${name}"
    dst="${HOME}/${name}"

    if [[ -d "$src" ]] && is_shared_dir "$name"; then
      mkdir -p "$dst"
      clear_stow_targets "$pkg_dir" "$name"
      continue
    fi

    if [[ -L "$dst" ]]; then
      target="$(readlink -m "$dst")"
      if [[ "$target" == "$src" ]]; then continue; fi   # already linked
      if [[ "$target" == "${DOTFILES_DIR}/"* ]]; then
        rm "$dst"
        info "Removed old link ~/${name}"
        continue
      fi
    fi

    if [[ -e "$dst" || -L "$dst" ]]; then
      backup="${dst}.bak"
      if [[ -e "$backup" || -L "$backup" ]]; then
        backup="${dst}.bak.$(date +%Y%m%d_%H%M%S)"
      fi
      mv "$dst" "$backup"
      warn "Moved existing ~/${name} to ${backup}"
    fi
  done < <(find "${pkg_dir}${rel:+/${rel}}" -mindepth 1 -maxdepth 1 -print0)
}

# The old layout kept the configs in the repo's .config/ and linked
# ~/.config/<name> to it, so apps also wrote untracked files there (XFCE panel
# launchers, other xfconf channels, ...). git pull only moves tracked files:
# move what is left to the package that now holds that folder.
migrate_old_layout() {
  local old="${DOTFILES_DIR}/.config"
  local src rel top env pkg dest moved=0

  if [[ ! -d "$old" ]]; then return 0; fi
  info "Moving files left in the old .config/ folder to the new packages..."

  while IFS= read -r -d '' src; do
    rel="${src#"${old}/"}"
    top="${rel%%/*}"
    pkg=""
    for env in common "${ENVS_AVAILABLE[@]}"; do
      if [[ -e "${DOTFILES_DIR}/${env}/.config/${top}" ]]; then
        pkg="$env"
        break
      fi
    done
    if [[ -z "$pkg" ]]; then continue; fi
    dest="${DOTFILES_DIR}/${pkg}/.config/${rel}"
    if [[ -e "$dest" || -L "$dest" ]]; then
      warn "Kept .config/${rel}: ${pkg}/.config/${rel} already exists"
      continue
    fi
    mkdir -p "$(dirname "$dest")"
    mv "$src" "$dest"
    moved=$((moved + 1))
  done < <(find "$old" \( -type f -o -type l \) -print0)

  find "$old" -depth -type d -empty -delete
  log "Moved ${moved} file(s) from the old .config/ folder."
  if [[ -d "$old" ]]; then
    warn "Some files stayed in ${old}. Check them by hand."
  fi
}

# Lists the *.bak that clear_stow_targets left in ~/.config, so the copies
# from earlier runs don't pile up unnoticed. Only warns, deletes nothing.
report_bak_files() {
  local -a baks=()
  local f shown=0 max=10

  if [[ ! -d "${CONFIG_DST}" ]]; then return 0; fi
  mapfile -t baks < <(find "${CONFIG_DST}" -mindepth 1 -maxdepth 1 \
    \( -name '*.bak' -o -name '*.bak.[0-9]*' \) -print | sort)
  if (( ${#baks[@]} == 0 )); then return 0; fi

  warn "${#baks[@]} copy(ies) *.bak in ~/.config (files that were in the way of a link):"
  for f in "${baks[@]}"; do
    if (( shown == max )); then
      echo "    ... and $(( ${#baks[@]} - max )) more"
      break
    fi
    echo "    ~${f#"${HOME}"}"
    shown=$((shown + 1))
  done
  info "Check them and delete what you no longer need."
}

# Removes the ~/.config/<name> links of DROPPED_CONFIGS that are broken and
# pointed into this repo. A real folder, a link that still works or one that
# points elsewhere stays.
remove_dropped_links() {
  local name dst target
  for name in "${DROPPED_CONFIGS[@]}"; do
    dst="${CONFIG_DST}/${name}"
    if [[ ! -L "$dst" || -e "$dst" ]]; then continue; fi
    target="$(readlink -m "$dst")"
    if [[ "$target" == "${DOTFILES_DIR}/"* ]]; then
      rm "$dst"
      info "Removed old link ~/.config/${name}"
    fi
  done
}

# ~/.bashrc loads the repo's bash settings (the Starship prompt): two lines,
# a marker comment and the source, added once at the end. The rest of the
# file is never touched; a missing ~/.bashrc is made with just those. A
# ~/.bashrc that is a link (someone else's dotfiles) is left alone.
BASHRC_MARK="# dotfiles: shell settings and prompt (~/.config/bash/dotfiles.bash)"
setup_bashrc() {
  local rc="${HOME}/.bashrc"
  if [[ -L "$rc" ]]; then
    warn "~/.bashrc is a link: not adding the dotfiles' bash settings"
    return 0
  fi
  if [[ -f "$rc" ]] && grep -qxF "$BASHRC_MARK" "$rc"; then return 0; fi
  {
    if [[ -s "$rc" ]]; then printf '\n'; fi
    printf '%s\n' "$BASHRC_MARK"
    printf '%s\n' 'if [[ -f ~/.config/bash/dotfiles.bash ]]; then . ~/.config/bash/dotfiles.bash; fi'
  } >> "$rc"
  log "~/.bashrc loads ~/.config/bash/dotfiles.bash"
}

# The code accounts (Configurações → Contas de código): the real
# ~/.gitconfig includes the file the shell writes (~/.config/git/contas.conf),
# in a marked block kept as the last thing in it, since a [user] that
# git config --global adds later lands after an earlier include and wins.
# Never a link to the repo (git config --global would write into it): a
# ~/.gitconfig that is a link, or not a plain file, is left alone with a
# warning. Outside the block the file stays as it was.
GITCONFIG_BEGIN="# >>> dotfiles: code accounts (written by install.sh) >>>"
GITCONFIG_END="# <<< dotfiles: code accounts <<<"
setup_gitconfig() {
  local gc="${HOME}/.gitconfig" block tmp
  block="$(printf '%s\n[include]\n\tpath = ~/.config/git/contas.conf\n%s' "$GITCONFIG_BEGIN" "$GITCONFIG_END")"
  if [[ -L "$gc" ]]; then
    warn "~/.gitconfig is a link: not adding the code accounts' include"
    return 0
  fi
  if [[ -e "$gc" && ! -f "$gc" ]]; then
    warn "~/.gitconfig is not a plain file: not adding the code accounts' include"
    return 0
  fi
  if [[ -f "$gc" ]]; then
    if [[ "$(tail -n 4 "$gc")" == "$block" ]]; then return 0; fi
    # Not exactly one begin and one end (or none): someone edited the
    # block by hand; never guess
    local nb ne
    nb="$(grep -cxF "$GITCONFIG_BEGIN" "$gc" || true)"; ne="$(grep -cxF "$GITCONFIG_END" "$gc" || true)"
    if [[ "$nb" != "$ne" || "$nb" -gt 1 ]]; then
      warn "~/.gitconfig has an unfinished code accounts block: left as it is"
      return 0
    fi
    # A file git does not read: its fault, not a write that failed
    if command -v git >/dev/null 2>&1 && ! git config --file "$gc" --list >/dev/null 2>&1; then
      warn "~/.gitconfig is not read by git: left as it is"
      return 0
    fi
  fi
  # git keeps its own settings in ~/.config/git/config only while there is
  # no ~/.gitconfig: from now on git config --global writes to ~/.gitconfig
  if [[ ! -e "$gc" && -f "${XDG_CONFIG_HOME:-$HOME/.config}/git/config" ]]; then
    warn "~/.gitconfig created for the code accounts: git config --global now writes there, not to ~/.config/git/config"
  fi
  tmp="$(mktemp "${gc}.XXXXXX")" || { warn "could not write ~/.gitconfig"; return 0; }
  local ok=1 cut=0
  {
    if [[ -f "$gc" ]]; then
      # The end before the begin: the rest would be dropped (exit 1)
      awk -v b="$GITCONFIG_BEGIN" -v e="$GITCONFIG_END" '$0 == b { skip = 1; next } skip && $0 == e { skip = 0; next } !skip { print } END { exit skip }' "$gc" || cut=1
    fi
    printf '%s\n' "$block"
  } > "$tmp" || ok=0
  if (( cut )); then
    rm -f -- "$tmp"
    warn "~/.gitconfig has an unfinished code accounts block: left as it is"
    return 0
  fi
  # git must still read it (a ~/.gitconfig git does not read is left alone)
  if (( ok )) && command -v git >/dev/null 2>&1; then
    git config --file "$tmp" --list >/dev/null 2>&1 || ok=0
  fi
  if (( ok )) && [[ -f "$gc" ]]; then chmod --reference="$gc" "$tmp" || ok=0; fi
  if (( ok )); then mv -f -- "$tmp" "$gc" || ok=0; fi
  if (( ! ok )); then
    rm -f -- "$tmp"
    warn "could not write ~/.gitconfig"
    return 0
  fi
  log "~/.gitconfig includes the code accounts' file (~/.config/git/contas.conf)"
}

link_configs() {
  local -a pkgs=(common)
  local env pkg

  for env in "${SELECTED_ENVS[@]}"; do
    if is_empty_package "$env"; then
      warn "Skipping ${env}: no configs in ${env}/ yet."
    else
      pkgs+=("$env")
    fi
  done

  ensure_stow
  setup_git_filter
  migrate_old_layout

  info "Linking with GNU Stow: ${pkgs[*]} -> ${HOME}"
  mkdir -p "${CONFIG_DST}"
  for pkg in "${pkgs[@]}"; do
    clear_stow_targets "${DOTFILES_DIR}/${pkg}"
  done
  stow --dir="${DOTFILES_DIR}" --target="${HOME}" --restow --verbose=1 "${pkgs[@]}"
  remove_dropped_links
  log "Linked: ${pkgs[*]}"
  report_bak_files
  setup_bashrc
  setup_gitconfig
}

# Without arguments removes the links of every package
unlink_configs() {
  local -a pkgs=()
  local pkg

  if (( $# )); then
    for pkg in "$@"; do
      if [[ "$pkg" != "common" ]] && ! is_known_env "$pkg"; then
        err "Unknown environment: ${pkg} (available: common ${ENVS_AVAILABLE[*]})"
        exit 1
      fi
      pkgs+=("$pkg")
    done
  else
    pkgs=(common "${ENVS_AVAILABLE[@]}")
  fi

  if ! command -v stow &>/dev/null; then
    err "GNU Stow not found, nothing was linked by it."
    exit 1
  fi

  info "Removing links: ${pkgs[*]}"
  stow --dir="${DOTFILES_DIR}" --target="${HOME}" --delete --verbose=1 "${pkgs[@]}"
  if [[ " ${pkgs[*]} " == *" hyprland "* ]]; then
    unmask_hypr_applets
  fi
  log "Links removed. Files renamed to *.bak were left as they are."
}

# ── User directories ─────────────────────────────────────────────────────────
# Creates the folders named in the linked ~/.config/user-dirs.dirs (Imagens,
# Downloads...). xdg-user-dirs-update resets a missing folder to $HOME and
# rewrites the file, which replaces the stow link with a plain file.
create_user_dirs() {
  local conf="${HOME}/.config/user-dirs.dirs" line

  [[ -f "$conf" ]] || return 0
  while IFS= read -r line; do
    if [[ "$line" =~ ^XDG_[A-Z]+_DIR=\"\$HOME/(.+)\"$ ]]; then
      mkdir -p "${HOME}/${BASH_REMATCH[1]}"
    fi
  done < "$conf"
}

# ── Default apps ─────────────────────────────────────────────────────────────
# Prints the path of an installed .desktop file, or fails
find_desktop_file() {
  local dir IFS=:

  for dir in ${XDG_DATA_DIRS:-/usr/local/share:/usr/share}; do
    if [[ -f "${dir}/applications/$1" ]]; then
      echo "${dir}/applications/$1"
      return 0
    fi
  done
  return 1
}

# Makes an app the default for every type its .desktop file declares under a
# prefix (image/, video/): xdg-mime has no wildcards. Skipped when the app is
# not installed. Writes ~/.config/mimeapps.list (not in the repo).
set_default_app() {
  local desktop="$1" prefix="$2" file
  local -a types

  file="$(find_desktop_file "$desktop")" || return 0
  mapfile -t types < <(grep -m1 '^MimeType=' "$file" | cut -d= -f2- | tr ';' '\n' | grep "^${prefix}")
  if ((${#types[@]} == 0)); then
    return 0
  fi
  if xdg-mime default "$desktop" "${types[@]}"; then
    log "Default for ${prefix}*: ${desktop%.desktop} (${#types[@]} types)"
  else
    warn "Could not set ${desktop%.desktop} as the default for ${prefix}*"
  fi
}

# Makes an app the default for exactly the types given, of those its
# .desktop file declares (a type it does not declare is left alone).
# Skipped when the app is not installed.
set_default_types() {
  local desktop="$1" file t
  local -a declared types=()
  shift

  file="$(find_desktop_file "$desktop")" || return 0
  mapfile -t declared < <(grep -m1 '^MimeType=' "$file" | cut -d= -f2- | tr ';' '\n')
  for t in "$@"; do
    if printf '%s\n' "${declared[@]}" | grep -qxF -- "$t"; then
      types+=("$t")
    fi
  done
  if ((${#types[@]} == 0)); then
    return 0
  fi
  if xdg-mime default "$desktop" "${types[@]}"; then
    log "Default for ${types[*]}: ${desktop%.desktop}"
  else
    warn "Could not set ${desktop%.desktop} as the default for ${types[*]}"
  fi
}

# Images open in swayimg, videos in mpv, links in Firefox and PDFs,
# documents and spreadsheets in the Craft apps. swayimg needs
# Wayland: in the XFCE session (X11) images don't open (README). This is
# only the starting point: Configurações → Apps padrão changes them later.
set_default_apps() {
  if ! command -v xdg-mime &>/dev/null; then
    warn "xdg-mime not found (xdg-utils), skipping the default apps."
    return 0
  fi
  set_default_app swayimg.desktop image/
  set_default_app mpv.desktop video/
  set_default_types firefox.desktop x-scheme-handler/http x-scheme-handler/https text/html application/xhtml+xml
  # The Craft apps (installed by the ArtCraft Launcher): PDF, documents and
  # spreadsheets, the same types as those rows of Configurações → Apps padrão
  set_default_types ai.storyteller.pdfcraft.desktop application/pdf
  set_default_types ai.storyteller.wordcraft.desktop \
    application/vnd.openxmlformats-officedocument.wordprocessingml.document application/msword \
    application/vnd.oasis.opendocument.text application/rtf text/rtf
  set_default_types ai.storyteller.gridcraft.desktop \
    application/vnd.openxmlformats-officedocument.spreadsheetml.sheet application/vnd.ms-excel \
    application/vnd.oasis.opendocument.spreadsheet text/csv
  # The browser some apps ask xdg-settings for; never fails the install
  if find_desktop_file firefox.desktop >/dev/null && command -v xdg-settings &>/dev/null; then
    xdg-settings set default-web-browser firefox.desktop 2>/dev/null \
      || warn "Could not set Firefox as the default web browser (xdg-settings)"
  fi
}

# ── XFCE ─────────────────────────────────────────────────────────────────────
# The wallpaper is not in xfce4-desktop.xml: xfdesktop keys it by monitor name.
# ~/.local/bin/xfce-wallpaper sets it at every XFCE login (autostart).
configure_xfce() {
  local wallpaper="${DOTFILES_DIR}/common/.config/wallpapers/${WALLPAPER_FILE}"

  if [[ -f "$wallpaper" ]]; then
    info "Wallpaper is set at the next XFCE login (xfce-wallpaper)."
  else
    warn "Wallpaper not found: ${wallpaper}"
  fi
}

# Files of the login screen (Quickshell in cage, run by greetd as the
# "greeter" user): the greeter's QML, the session's theme and the parts of
# the lock screen it shares, and start-greeter. Regular root files, never
# links into the repo: the greeter must not run code the user can edit.
# Only the files of the list go in. The greeter's cache folder (last user
# and session) is its own, 700. Does not touch config.toml: greetd keeps
# showing the old login screen until configure_login_screen.
install_greeter_files() {
  local pair dir="${GREETD_DIR}/quickshell"

  if [[ ! -d "${GREETD_DIR}" ]]; then
    warn "greetd is not installed, skipping the login screen."
    return 1
  fi

  # Every step returns on failure: the caller only points greetd at the
  # new screen when all of it is in place
  sudo install -d -m755 -o root -g root "${dir}" "${dir}/greeter" "${dir}/theme" "${dir}/lock" || return 1
  for pair in "${GREETER_FILES[@]}"; do
    sudo install -m644 -o root -g root "${DOTFILES_DIR}/${pair%%:*}" "${dir}/${pair#*:}" || return 1
  done
  sudo install -m755 -o root -g root "${DOTFILES_DIR}/system/greetd/start-greeter" "${GREETD_DIR}/start-greeter" || return 1
  if id greeter &>/dev/null; then
    sudo install -d -m700 -o greeter -g greeter "${GREETER_CACHE}" || return 1
  else
    warn "No greeter user (greetd's package creates it): the login screen won't remember the last choices."
  fi
  log "Login screen files installed (${dir})."
}

# Points greetd at the Quickshell login screen (config.toml). The packaged
# config.toml is kept as .bak once. The old ReGreet files in /etc/greetd stay
# where they are (unused).
configure_login_screen() {
  local src="${DOTFILES_DIR}/system/greetd"

  if [[ ! -d "${GREETD_DIR}" ]]; then
    warn "greetd is not installed, skipping the login screen."
    return 0
  fi
  # config.toml only changes once every file of the new screen is in place
  if ! install_greeter_files; then
    err "Could not install the login screen files; greetd keeps the old login screen (config.toml unchanged)."
    return 0
  fi
  if [[ -f "${GREETD_DIR}/config.toml" && ! -e "${GREETD_DIR}/config.toml.bak" \
        && "$(< "${GREETD_DIR}/config.toml")" != "$(< "${src}/config.toml")" ]]; then
    sudo cp -p "${GREETD_DIR}/config.toml" "${GREETD_DIR}/config.toml.bak"
  fi
  sudo install -m644 -o root -g root "${src}/config.toml" "${GREETD_DIR}/config.toml"
  log "Login screen set (greetd + Quickshell)."
}

# Text consoles log out by themselves after 10 minutes without a command
# (system/profile.d/tmout.sh): a console left open after a lock-screen
# recovery does not stay logged in. SSH and the graphical session's
# terminals are not touched. A regular root file; not fatal.
install_console_timeout() {
  sudo install -o root -g root -m644 "${DOTFILES_DIR}/system/profile.d/tmout.sh" /etc/profile.d/tmout.sh \
    && log "Text consoles log out after 10 minutes idle (/etc/profile.d/tmout.sh)." \
    || warn "Could not install /etc/profile.d/tmout.sh (text consoles keep no time limit)."
}

# PAM service of the Quickshell lock screen (hyprland/.config/quickshell/lock).
# Without it PAM falls back to "other" (deny) and no password would unlock,
# so hypr-travar refuses to lock while it is missing. A regular root file,
# never a link into the repo: a user-owned link would let the user rewrite
# the rules that guard the lock.
install_lock_pam() {
  sudo install -o root -g root -m644 "${DOTFILES_DIR}/system/pam.d/quickshell-lock" "${PAM_DIR}/quickshell-lock"
  log "Lock screen PAM service installed (${PAM_DIR}/quickshell-lock)."
}

# Battery conservation (Configurações → Energia; Lenovo IdeaPad and Yoga):
# the "bateria" group (sysusers) may turn the charge limit on and off, by a
# udev rule that opens only that sysfs file to it, so the page needs no
# password. The user who installs joins the group (from the next login).
# A destination folder that is a link is refused (install would write
# through it); install -T replaces a file or link at the name itself. On a
# machine without the device the rule never matches.
BATTERY_GROUP="bateria"
install_battery_rule() {
  local user="${SUDO_USER:-$(id -un)}" dir
  local sysusers="${DOTFILES_DIR}/system/sysusers.d/dotfiles-bateria.conf"
  local rule="${DOTFILES_DIR}/system/udev/90-dotfiles-bateria.rules"
  for dir in "$SYSUSERS_DIR" "$UDEV_RULES_DIR"; do
    if [[ -L "$dir" ]]; then
      warn "${dir} is a link: skipping the battery limit rule"
      return 0
    fi
  done
  if ! sudo install -d -m755 -o root -g root "$SYSUSERS_DIR" "$UDEV_RULES_DIR"; then
    warn "Could not prepare ${SYSUSERS_DIR} and ${UDEV_RULES_DIR}: skipping the battery limit rule"
    return 0
  fi
  sudo install -T -m644 -o root -g root "$sysusers" "${SYSUSERS_DIR}/dotfiles-bateria.conf" \
    && sudo systemd-sysusers "${SYSUSERS_DIR}/dotfiles-bateria.conf" \
    || { warn "Could not create the ${BATTERY_GROUP} group"; return 0; }
  if ! id -nG "$user" | tr ' ' '\n' | grep -qx "$BATTERY_GROUP"; then
    if sudo usermod -aG "$BATTERY_GROUP" "$user"; then
      info "${user} joined the ${BATTERY_GROUP} group (the battery limit works from the next login)"
    else
      warn "Could not add ${user} to the ${BATTERY_GROUP} group"
    fi
  fi
  if ! sudo install -T -m644 -o root -g root "$rule" "${UDEV_RULES_DIR}/90-dotfiles-bateria.rules"; then
    warn "Could not install the battery limit rule"
    return 0
  fi
  if command -v udevadm &>/dev/null; then
    sudo udevadm verify "${UDEV_RULES_DIR}/90-dotfiles-bateria.rules" >/dev/null 2>&1 \
      || warn "udevadm verify did not accept the battery limit rule"
    sudo udevadm control --reload \
      || warn "udevadm did not reload the rules (the battery limit works from the next boot)"
    sudo udevadm trigger --action=add --subsystem-match=platform --sysname-match=VPC2004:00 \
      || warn "udevadm did not apply the battery limit rule now (it works from the next boot)"
  fi
  log "Battery limit rule installed (${UDEV_RULES_DIR}/90-dotfiles-bateria.rules)."
}

# Applets the Hyprland session does without: the network lives in the bar
# and the control center, the printers in Configurações → Dispositivos. In
# Hyprland they start from the units systemd-xdg-autostart-generator makes
# of /etc/xdg/autostart (started by uwsm); XFCE runs its autostart itself
# (xfce4-session), so it keeps them. Masked by a link to /dev/null, as
# "systemctl --user mask" does, which also works without the user's manager
# running. A real file with the same name is left alone. blueman stays: its
# applet is the Bluetooth pairing agent.
HYPR_MASKED_UNITS=('app-nm\x2dapplet@autostart.service' 'app-print\x2dapplet@autostart.service')
mask_hypr_applets() {
  local dir="${HOME}/.config/systemd/user" unit link
  mkdir -p "$dir"
  # A folder that resolves into the repo (stow folded it) is never written
  if [[ "$(readlink -f -- "$dir")" == "${DOTFILES_DIR}/"* ]]; then
    warn "~/.config/systemd/user is a link into the repo: the applets were not masked"
    return 0
  fi
  for unit in "${HYPR_MASKED_UNITS[@]}"; do
    link="${dir}/${unit}"
    if [[ -L "$link" && "$(readlink -- "$link")" == /dev/null ]]; then
      continue
    fi
    if [[ -e "$link" || -L "$link" ]]; then
      warn "Not masked: ~/.config/systemd/user/${unit} already exists"
      continue
    fi
    ln -s /dev/null "$link"
    info "Masked ${unit} for Hyprland (from the next login)."
  done
}

# unlink of the hyprland environment: only the links this script made
unmask_hypr_applets() {
  local unit link
  for unit in "${HYPR_MASKED_UNITS[@]}"; do
    link="${HOME}/.config/systemd/user/${unit}"
    if [[ -L "$link" && "$(readlink -- "$link")" == /dev/null ]]; then
      rm -- "$link"
      info "Unmasked ${unit}."
    fi
  done
}

# The folders of the GTK colors the shell writes for the OLED material
# (gtk.css): real folders of the user's, made when missing. A folder stow
# already linked (xfce's gtk-3.0) or that exists is left as it is.
ensure_gtk_dirs() {
  local d
  for d in gtk-3.0 gtk-4.0; do
    if [[ ! -e "${CONFIG_DST}/${d}" && ! -L "${CONFIG_DST}/${d}" ]]; then
      mkdir -p "${CONFIG_DST}/${d}"
    fi
  done
}

# ── The glass material's shader ──────────────────────────────────────────────

# Compiles the glass material's shader for the shell. The repo has only its
# source; the compiled file is out of git, next to the source as the shell
# sees it, with the source's hash in its name (state/GlassState). Without it
# the glass stays frosted, so nothing here stops the install.
build_shader() {
  if [[ -f "${CONFIG_DST}/quickshell/shaders/liquid.frag" ]] && ! compile_shader; then
    warn "The glass material's shader was not compiled: without it the glass stays frosted."
  fi
}

# Whether a compiled shader can be used: an ordinary file of the user's own
# (never a link), that no one else can write, of a sane size, and that qsb can
# read. Its name only tells the version of the source, not what is inside; and
# qsb answers 0 for any junk, so what counts is what it prints
shader_ok() {   # file, qsb
  local file="$1" qsb="$2" perm size dump
  [[ -f "$file" && ! -L "$file" && -O "$file" ]] || return 1
  perm="$(stat -c %a -- "$file")" && size="$(stat -c %s -- "$file")" || return 1
  [[ "$perm" =~ ^[0-7]*[0145][0145]$ ]] && (( size >= 1000 && size <= 1048576 )) || return 1
  dump="$(timeout --foreground -k 5 30 "$qsb" -d "$file" 2>/dev/null)" || return 1
  [[ "$dump" == "Stage: Fragment"*"SPIR-V 100"*"GLSL 150"* ]]
}

# (a subshell: the trap that removes the temporary file is only its own)
compile_shader() (
  # Only the system's own qsb, by its full path: never one from the
  # environment or the PATH
  qsb=/usr/lib/qt6/bin/qsb
  dir="${CONFIG_DST}/quickshell/shaders"
  repo="${DOTFILES_DIR}/hyprland/.config/quickshell/shaders"
  tmp=""

  if [[ ! -e "$qsb" ]]; then
    warn "qsb not found (package qt6-shadertools)"
    exit 1
  fi
  # An ordinary file, not a link, root's, that only root can write
  if [[ ! -f "$qsb" || -L "$qsb" || ! -x "$qsb" || ! "$(stat -c '%u %a' -- "$qsb")" =~ ^0\ [0-7]*[0145][0145]$ ]]; then
    warn "${qsb} is not as its package leaves it: not run"
    exit 1
  fi

  # The folder is the repo's (linked by stow) or a real one in ~/.config, and
  # the source the repo's or an ordinary file there: never a link to elsewhere
  folder="$(realpath -e -- "$dir")" && home="$(realpath -e -- "$HOME")" && src="$(realpath -e -- "${dir}/liquid.frag")" || exit 1
  if [[ ( "$folder" != "$repo" && "$folder" != "${home}/.config/quickshell/shaders" ) || ! -O "$folder" ]]; then
    warn "${dir} leads to an unexpected folder: left as it is"
    exit 1
  fi
  if [[ ( "$src" != "${repo}/liquid.frag" && "$src" != "${folder}/liquid.frag" ) || ! -f "$src" || ! -O "$src" ]]; then
    warn "${dir}/liquid.frag leads to an unexpected file: not compiled"
    exit 1
  fi
  name="$(md5sum < "$src" | cut -c1-12)"
  [[ "$name" =~ ^[0-9a-f]{12}$ ]] || exit 1
  out="${folder}/liquid.${name}.frag.qsb"

  if ! shader_ok "$out" "$qsb"; then
    # Written next to it and renamed over it, so it is never half written
    trap '[[ -z "$tmp" ]] || rm -f -- "$tmp"' EXIT
    tmp="$(mktemp "${folder}/.liquid.XXXXXX")" || exit 1
    timeout --foreground -k 5 30 "$qsb" --qt6 -o "$tmp" "$src" >/dev/null 2>&1 \
      && chmod 644 -- "$tmp" && shader_ok "$tmp" "$qsb" && mv -fT -- "$tmp" "$out" || exit 1
    log "Glass material's shader compiled"
  fi

  # Those made from older versions of the source (ordinary files of this name
  # only), and temporary files lost over an hour ago
  find "${folder}/" -maxdepth 1 -type f -regextype posix-extended \
    \( -regex '.*/liquid\.[0-9a-f]{12}\.frag\.qsb' ! -name "liquid.${name}.frag.qsb" \
       -o -regex '.*/\.liquid\.[A-Za-z0-9]{6}' -mmin +60 \) -delete 2>/dev/null || true
)

# ── Printing and removable drives (Configurações → Dispositivos) ─────────────

# A folder that exists, is not a link and is root's
root_dir_ok() {
  [[ -d "$1" && ! -L "$1" && "$(stat -c %u -- "$1" 2>/dev/null)" == 0 ]]
}

# Puts a file at a path under /etc in one step: written by install (root's,
# 0644) to <path>.dotfiles-new and renamed over the path, so it is never half
# written. The first time a different file is there, it is kept as
# <path>.bak-dotfiles (only once). A destination that is a link, or a folder
# that is a link or not root's, is refused; the same content is left alone.
# Warns about a .pacnew next to it (a package brought a newer default).
install_etc_file() {   # source, destination
  local src="$1" dest="$2"
  if [[ -L "$dest" ]] || ! root_dir_ok "$(dirname -- "$dest")"; then
    warn "${dest}: the file or its folder is a link or not root's; left as it is"
    return 1
  fi
  if [[ -f "$dest" ]] && cmp -s -- "$src" "$dest"; then
    return 0
  fi
  if [[ -e "$dest" && ! -e "${dest}.bak-dotfiles" ]] && ! sudo cp -a -- "$dest" "${dest}.bak-dotfiles"; then
    warn "Could not back up ${dest}; left as it is"
    return 1
  fi
  if ! sudo install -m0644 -o root -g root -T -- "$src" "${dest}.dotfiles-new" \
      || ! sudo mv -f -T -- "${dest}.dotfiles-new" "$dest"; then
    sudo rm -f -- "${dest}.dotfiles-new" || true
    warn "Could not install ${dest}"
    return 1
  fi
  if [[ -e "${dest}.pacnew" ]]; then
    warn "${dest}.pacnew exists: a package update brought a new default; compare it with ${dest}"
  fi
  return 0
}

# nsswitch.conf: printers named "<name>.local" are found through
# mdns_minimal, which only answers while avahi runs. The hosts: line changes
# only when it is exactly Arch's stock one; any other line is left alone (a
# broken nsswitch.conf breaks login and sudo). After the change, localhost
# and the DNS name (when it resolved before) must still resolve, else the
# file goes back as it was. Only those are checked: a .local name needs
# avahi, which is off here. Every command may fail without stopping the
# install (set -e).
NSS_STOCK_HOSTS='hosts: mymachines resolve [!UNAVAIL=return] files myhostname dns'
NSS_MDNS_HOSTS='hosts: mymachines mdns_minimal [NOTFOUND=return] resolve [!UNAVAIL=return] files myhostname dns'
resolves() {
  timeout 10 getent hosts "$1" >/dev/null 2>&1
}
configure_nss_mdns() {
  local conf="$NSSWITCH_CONF" new="" orig="" dns_before=0
  if grep -qxF -- "$NSS_MDNS_HOSTS" "$conf" 2>/dev/null; then
    return 0
  fi
  if ! grep -qxF -- "$NSS_STOCK_HOSTS" "$conf" 2>/dev/null; then
    warn "${conf}: the hosts: line is not the stock one, left as it is (printers named .local are not found by name)"
    return 0
  fi
  if resolves "$NSS_CHECK_NAME"; then dns_before=1; fi
  if ! new="$(mktemp)" || ! orig="$(mktemp)" || ! cp -- "$conf" "$orig" \
      || ! awk -v stock="$NSS_STOCK_HOSTS" -v mdns="$NSS_MDNS_HOSTS" \
             '$0 == stock { print mdns; next } { print }' "$conf" > "$new"; then
    warn "Could not prepare the change of ${conf}; left as it is"
    rm -f -- "$new" "$orig"
    return 0
  fi
  if install_etc_file "$new" "$conf"; then
    if ! resolves localhost || { (( dns_before )) && ! resolves "$NSS_CHECK_NAME"; }; then
      if install_etc_file "$orig" "$conf"; then
        warn "${conf} went back as it was: names stopped resolving after the change"
      else
        # The copy of this run is kept for that (.bak-dotfiles may be older)
        warn "${conf} could NOT go back after names stopped resolving; the file as it was before is in ${orig}"
        orig=""
      fi
    else
      log "Printers named .local resolve while printer discovery is on (${conf})."
    fi
  fi
  rm -f -- "$new"
  [[ -n "$orig" ]] && rm -f -- "$orig"
  return 0
}

# A unit systemd knows (installed), whatever its state
unit_exists() {
  [[ -n "$(systemctl list-unit-files --no-legend -- "$1" 2>/dev/null || true)" ]]
}
unit_state() {
  systemctl is-enabled -- "$1" 2>/dev/null || true
}

# CUPS starts when something prints (cups.socket; the service itself is not
# enabled), listens only on this machine (its default) and gets its web
# interface turned off the CUPS way (cupsctl, which rewrites cupsd.conf).
# cups-browsed never runs: it is masked (a bug of 2024 let anyone on the
# network add queues that run commands). avahi (a dependency of CUPS) stays
# installed but disabled, with nothing published: Configurações →
# Dispositivos starts and stops it on request to find network printers. A
# USB printer never becomes a queue on its own (the override of
# system-config-printer's udev rule). Nothing here asks (the same with
# --yes), and no step stops the install when it fails (set -e).
configure_printing() {
  local unit settings
  if ! command -v cupsctl &>/dev/null; then
    warn "CUPS is not installed, skipping printing."
    return 0
  fi
  info "Printing (CUPS) and printer discovery (avahi, off until turned on in Configurações)..."
  sudo systemctl mask --now cups-browsed.service >/dev/null 2>&1 || true
  if [[ "$(unit_state cups-browsed.service)" == masked ]]; then
    log "cups-browsed masked."
  else
    warn "cups-browsed is not masked."
  fi
  if sudo systemctl enable --now cups.socket; then
    log "CUPS starts when something prints (cups.socket)."
    info "cups.socket started now to turn off CUPS's web interface."
    settings=""
    if sudo cupsctl WebInterface=no; then
      settings="$(sudo cupsctl 2>/dev/null || true)"
    fi
    if grep -qix 'WebInterface=no' <<< "$settings"; then
      log "CUPS web interface off."
    else
      warn "Could not turn off CUPS's web interface (it listens only on this machine)."
    fi
  else
    warn "Could not enable cups.socket."
  fi
  # The socket first: it would start the daemon again in between
  for unit in avahi-daemon.socket avahi-daemon.service; do
    unit_exists "$unit" || continue
    if [[ "$(systemctl is-active -- "$unit" 2>/dev/null || true)" == active ]]; then
      warn "${unit} was running: stopped now (Configurações turns it on when you search for printers)."
      sudo systemctl disable --now "$unit" >/dev/null 2>&1 || warn "Could not stop ${unit}."
    else
      sudo systemctl disable "$unit" >/dev/null 2>&1 || warn "Could not disable ${unit}."
    fi
    if [[ "$(unit_state "$unit")" == enabled* ]]; then
      warn "${unit} is still enabled (it should only run when turned on in Configurações)."
    fi
  done
  if [[ -e "$AVAHI_CONF" ]] && install_etc_file "${DOTFILES_DIR}/system/avahi/avahi-daemon.conf" "$AVAHI_CONF"; then
    log "avahi publishes nothing about this machine (${AVAHI_CONF})."
  fi
  configure_nss_mdns
  if install_etc_file "${DOTFILES_DIR}/system/udev/70-printers.rules" "${UDEV_RULES_DIR}/70-printers.rules"; then
    sudo udevadm control --reload 2>/dev/null || true
    log "A USB printer is not added on its own (${UDEV_RULES_DIR}/70-printers.rules)."
  fi
  return 0
}

# Removable drives: udisks mounts them with noexec,nosuid,nodev,nosymfollow
# (mount_options.conf, also for Thunar and gio), and only Configurações →
# Dispositivos mounts on its own: the automount of gvfs (GNOME's setting,
# read by gvfs and Thunar) and of thunar-volman (its xfconf channel) is off.
# Each setting is read back after it is written.
configure_removable() {
  local key value got done_gs=0 done_xf=0 failed=0
  if [[ -d "$UDISKS_DIR" ]]; then
    if install_etc_file "${DOTFILES_DIR}/system/udisks2/mount_options.conf" "${UDISKS_DIR}/mount_options.conf"; then
      log "Removable drives mount with noexec,nosuid,nodev,nosymfollow (${UDISKS_DIR}/mount_options.conf)."
    fi
  else
    warn "udisks2 is not installed, skipping the mount options."
  fi
  if command -v gsettings &>/dev/null; then
    done_gs=1
    for key in automount:false automount-open:false autorun-never:true; do
      value="${key#*:}"
      key="${key%%:*}"
      gsettings set org.gnome.desktop.media-handling "$key" "$value" 2>/dev/null || true
      got="$(gsettings get org.gnome.desktop.media-handling "$key" 2>/dev/null || true)"
      [[ "$got" == "$value" ]] || failed=1
    done
  fi
  if command -v xfconf-query &>/dev/null; then
    done_xf=1
    for key in automount-drives automount-media autobrowse autoopen autorun; do
      xfconf-query -c thunar-volman -p "/${key}/enabled" -n -t bool -s false 2>/dev/null || true
      got="$(xfconf-query -c thunar-volman -p "/${key}/enabled" 2>/dev/null || true)"
      [[ "$got" == false ]] || failed=1
    done
  fi
  if (( failed )); then
    warn "Could not turn off every automount setting (run install.sh again inside the session)."
  elif (( done_gs && done_xf )); then
    log "Drives are not mounted or opened on their own by gvfs, Thunar or thunar-volman."
  elif (( done_gs )); then
    log "gvfs and Thunar do not mount drives on their own (thunar-volman is not installed)."
  else
    warn "gsettings is not available: gvfs's automount setting was not changed."
  fi
  return 0
}

# Background shared by the lock and login screens: lock/BackgroundPicker
# writes it, the greeter user only reads it. The parent folders stay root's;
# only the last one belongs to the user who installs (the real one, also
# under sudo), so the picker replaces the picture without sudo. The default
# picture goes in only while none exists: running install.sh again keeps the
# user's choice. No chown -R anywhere.
setup_shared_login() {
  local user="${SUDO_USER:-$(id -un)}" group default
  group="$(id -gn "$user")"
  default="${DOTFILES_DIR}/common/.config/wallpapers/${LOGIN_DEFAULT_FILE}"

  sudo install -d -m755 -o root -g root "$(dirname "${SHARED_LOGIN_DIR}")"
  sudo install -d -m755 -o "$user" -g "$group" "${SHARED_LOGIN_DIR}"
  if [[ ! -e "${SHARED_LOGIN_DIR}/fundo.png" && -f "$default" ]]; then
    sudo install -m644 -o "$user" -g "$group" "$default" "${SHARED_LOGIN_DIR}/fundo.png"
  fi
  log "Lock and login background folder ready (${SHARED_LOGIN_DIR})."
}

# System language and keyboard (Arch). Each part checks first: on a system
# already set, no sudo runs. The language only changes after a question
# (yes with --yes) and keeps every LC_* already set; it applies from the next
# login. The keyboard keeps the current X11 options (localectl would drop
# what is not passed); --no-convert keeps the console and X11 keymaps apart.
# Never fatal: a step that fails only warns, the install goes on.
setup_locale_keyboard() {
  local status lang others options line done_any="" generated=1
  local -a extra=()

  if [[ "${DISTRO}" != "arch" ]]; then
    warn "Language and keyboard: only set automatically on Arch; set ${SYSTEM_LOCALE} and ${CONSOLE_KEYMAP} by hand."
    return 0
  fi

  # The locale, generated once
  if ! locale -a 2>/dev/null | grep -qix "${SYSTEM_LOCALE/UTF-8/utf8}"; then
    if grep -qE "^#[[:space:]]*${SYSTEM_LOCALE//./\\.} UTF-8" "${LOCALE_GEN}" 2>/dev/null; then
      sudo sed -i "s/^#[[:space:]]*${SYSTEM_LOCALE//./\\.} UTF-8/${SYSTEM_LOCALE} UTF-8/" "${LOCALE_GEN}" \
        || warn "Could not enable ${SYSTEM_LOCALE} in ${LOCALE_GEN}."
    elif ! grep -qE "^${SYSTEM_LOCALE//./\\.} UTF-8" "${LOCALE_GEN}" 2>/dev/null; then
      echo "${SYSTEM_LOCALE} UTF-8" | sudo tee -a "${LOCALE_GEN}" >/dev/null \
        || warn "Could not add ${SYSTEM_LOCALE} to ${LOCALE_GEN}."
    fi
    sudo locale-gen || warn "locale-gen failed."
    done_any=1
    # Switching to a locale that does not exist would break every program
    if ! locale -a 2>/dev/null | grep -qix "${SYSTEM_LOCALE/UTF-8/utf8}"; then
      generated=""
      warn "${SYSTEM_LOCALE} is not available: the system language stays as it is."
    fi
  fi

  status="$(localectl status 2>/dev/null || true)"
  # "System Locale: LANG=… LC_TIME=…" (the extra ones on the lines below)
  # (grep finds nothing on most systems: no LC_* set; that is not an error)
  lang="$(sed -n '/System Locale:/,/Keymap:/p' <<<"${status}" | grep -oE 'LANG=[^[:space:]]+' | head -n 1 || true)"
  others="$(sed -n '/System Locale:/,/Keymap:/p' <<<"${status}" | grep -oE '[A-Z_]+=[^[:space:]]+' | grep -v '^LANG=' | tr '\n' ' ' || true)"
  # One argument per LC_*, with no word splitting or globbing
  read -r -a extra <<<"${others}"
  if [[ -n "${generated}" && "${lang}" != "LANG=${SYSTEM_LOCALE}" ]]; then
    if [[ "$(ask "Use ${SYSTEM_LOCALE} as the system language (now ${lang:-unset})? [Y/n] " "y")" =~ ^[Yy] ]]; then
      if sudo localectl set-locale "LANG=${SYSTEM_LOCALE}" "${extra[@]}"; then
        log "System language: ${SYSTEM_LOCALE}${others:+ (kept: ${others% })} (from the next login)."
      else
        warn "Could not set the system language to ${SYSTEM_LOCALE}."
      fi
      done_any=1
    else
      info "System language kept (${lang:-unset})."
    fi
  fi

  line="$(sed -n 's/^ *VC Keymap: *//p' <<<"${status}")"
  if [[ "${line}" != "${CONSOLE_KEYMAP}" ]]; then
    sudo localectl set-keymap --no-convert "${CONSOLE_KEYMAP}" \
      || warn "Could not set the console keyboard to ${CONSOLE_KEYMAP}."
    done_any=1
  fi

  if [[ "$(sed -n 's/^ *X11 Layout: *//p' <<<"${status}")" != "${XKB_LAYOUT}" \
        || "$(sed -n 's/^ *X11 Model: *//p' <<<"${status}")" != "${XKB_MODEL}" ]]; then
    options="$(sed -n 's/^ *X11 Options: *//p' <<<"${status}")"
    sudo localectl set-x11-keymap --no-convert "${XKB_LAYOUT}" "${XKB_MODEL}" "" "${options}" \
      || warn "Could not set the X11/Wayland keyboard to ${XKB_LAYOUT} ${XKB_MODEL}."
    done_any=1
  fi

  if [[ -z "${done_any}" ]]; then
    log "Language and keyboard already ${SYSTEM_LOCALE} / ${CONSOLE_KEYMAP}."
  fi
}

# ── Install ──────────────────────────────────────────────────────────────────
# Notifications (the Quickshell shell): another program that also answers
# org.freedesktop.Notifications (xfce4-notifyd, dunst, mako...) takes the
# name when it starts first, and then the shell shows none. Nothing is
# written or disabled (Xfce still uses its own): only a warning at the end;
# the clock panel says it too. Fills NOTIFICATION_DAEMONS with the programs'
# names (basename of Exec, letters, digits and "._-" only)
NOTIFICATION_DAEMONS=()
check_notification_daemons() {
  local f exe name
  NOTIFICATION_DAEMONS=()
  for f in "${DBUS_SERVICES_DIR:-/usr/share/dbus-1/services}"/*.service; do
    [[ -f "$f" ]] || continue
    grep -qx 'Name=org.freedesktop.Notifications' "$f" 2>/dev/null || continue
    exe="$(sed -n 's/^Exec=\([^ ]*\).*/\1/p' "$f" | head -n 1)"
    name="$(basename -- "${exe:-$f}")"
    [[ "$name" =~ ^[A-Za-z0-9._-]{1,64}$ ]] || name="(unknown)"
    NOTIFICATION_DAEMONS+=("$name")
  done
}

print_summary() {
  echo ""
  echo "============================================================"
  log "Installation complete! 🎉"
  echo "============================================================"
  echo ""
  echo "  📋 Next steps:"
  if has_env xfce || has_env hyprland; then
    echo "  • Reboot and pick the session (Hyprland or Xfce) on the login screen"
  fi
  echo "  • Open Neovim and let lazy.nvim bootstrap the plugins"
  echo "    (just run 'nvim' and wait – it's automatic)"
  echo "  • If you installed optional deps, run :Mason inside nvim"
  echo "    to verify your LSPs/formatters are installed"
  echo ""
  echo "  📁 Configuration:"
  echo "  • Linked with GNU Stow from ${DOTFILES_DIR}"
  echo "    packages: common ${SELECTED_ENVS[*]}"
  echo "  • Edit configs in the repo, changes take effect immediately"
  echo ""
  echo "  💡 Tips:"
  echo "  • Link again after a pull: $0 link"
  echo "  • Backup your current setup: $0 backup"
  echo "  • Restore from backup: $0 restore"
  echo "  • List available backups: $0 list"
  echo ""
  if has_env xfce; then
    echo "  ⚙️  XFCE Configuration:"
    echo "  • Panel settings: xfce/.config/xfce4/panel/"
    echo "  • Theme & shortcuts: xfce/.config/xfce4/xfconf/"
    echo "  • Wallpaper: set at login by ~/.local/bin/xfce-wallpaper"
    echo "  • Login screen: system/greetd/ (copied to /etc/greetd)"
    echo ""
  fi
  if has_env hyprland; then
    echo "  🪟 Hyprland:"
    echo "  • On the login screen pick \"Hyprland (uwsm-managed)\""
    echo "  • Machine settings (monitor, scale, VM fixes):"
    echo "    cp ~/.config/hypr/local.lua.example ~/.config/hypr/local.lua"
    echo "    and keep only the block for this machine"
    echo "  • Keybinds: Super+F1 or hyprland/README.md"
    echo "  • The Quickshell bar starts with the session; Super+D opens the launcher (rofi for now)"
    echo ""
    if (( ${#NOTIFICATION_DAEMONS[@]} > 0 )); then
      warn "Another notification program is installed: ${NOTIFICATION_DAEMONS[*]}"
      echo "    Quickshell shows the notifications only while it holds the name. If the clock"
      echo "    panel (Super+N) says another program is active, stop it (pkill -x <name>)"
      echo "    and Quickshell takes over. Nothing was changed: Xfce keeps using its own."
      echo ""
    fi
  fi
  echo "============================================================"
}

main() {
  local -a args=()
  local arg

  # Options may come anywhere: ./install.sh --yes install xfce
  for arg in "$@"; do
    case "$arg" in
      -y|--yes) ASSUME_YES=1 ;;
      *)        args+=("$arg") ;;
    esac
  done
  set -- "${args[@]}"

  local command="${1:-install}"
  if (( $# )); then shift; fi
  command="${command#--}"   # accept --backup, --install, ...

  # ── Root check ──
  if [[ $EUID -eq 0 ]]; then
    err "Do not run this script as root. It will use sudo when needed."
    exit 1
  fi

  DISTRO="$(detect_distro)"
  log "Dotfiles directory: ${DOTFILES_DIR}"

  case "${command}" in
    backup)
      backup_config
      exit $?
      ;;
    restore)
      if [[ -z "${1:-}" ]]; then
        list_backups
        backup_file="$(ask "Enter backup file path to restore: " "")"
        if [[ -z "${backup_file}" ]]; then
          err "No backup file given. Usage: $0 restore <file>"
          exit 1
        fi
        restore_config "${backup_file}"
      else
        restore_config "$1"
      fi
      exit $?
      ;;
    list)
      list_backups
      exit 0
      ;;
    help|-h)
      usage
      exit 0
      ;;
    link)
      info "Distro: ${DISTRO}"
      choose_envs "$@"
      link_configs
      if has_env hyprland; then
        build_shader
      fi
      exit 0
      ;;
    unlink)
      unlink_configs "$@"
      exit 0
      ;;
    install)
      ;;
    *)
      err "Unknown command: ${command}"
      usage
      exit 1
      ;;
  esac

  if [[ "${DISTRO}" == "unknown" ]]; then
    warn "Unknown distro (see /etc/os-release). Packages are skipped, configs are still linked."
  else
    info "Distro: ${DISTRO} (packages/${DISTRO}.txt)"
  fi

  choose_envs "$@"
  install_packages
  setup_locale_keyboard
  enable_services
  install_optional_deps
  link_configs

  if has_env xfce; then
    configure_xfce
  fi
  if has_env xfce || has_env hyprland; then
    configure_login_screen
  fi
  if has_env xfce || has_env hyprland; then
    setup_shared_login
  fi
  if has_env hyprland; then
    install_lock_pam
    install_battery_rule
    mask_hypr_applets
    ensure_gtk_dirs
    build_shader
    check_notification_daemons
  fi
  if has_env xfce || has_env hyprland; then
    configure_printing
    configure_removable
  fi
  install_console_timeout

  create_user_dirs
  info "Running xdg-user-dirs-update to populate user directories..."
  xdg-user-dirs-update 2>/dev/null || true
  set_default_apps

  print_summary
}

# Run only when executed, so the functions can be sourced for testing
if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
  main "$@"
fi
