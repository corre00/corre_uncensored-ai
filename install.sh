#!/bin/sh
# uncensored-ai installer for macOS and Linux.
#
#   bash ./install.sh
#
# What it does (safe to run again, it only updates what it made):
#   1. Makes sure Python 3.9 or newer exists. If not, it installs uv with the
#      official installer from astral.sh and runs `uv python install 3.12`.
#   2. Puts the app in ~/.uncensored-ai/app (git clone or pull if git exists,
#      otherwise it downloads the main branch zip from GitHub).
#   3. Creates the launcher ~/.local/bin/uai and makes sure ~/.local/bin is on
#      your PATH (one line added to your shell startup file, only if needed).
#   4. Starts `uai`.
#
# It never uses sudo. Your models, settings and other files are not touched.
#
# Optional environment variables:
#   UAI_NO_RUN=1           do everything except starting uai at the end
#   UAI_MODEL=<id>         then install this model from the list (uai install <id>) instead of the setup
#   UAI_NO_MODIFY_PATH=1   do not edit your shell startup file
#   UAI_HOME=/some/dir     put the app somewhere other than ~/.uncensored-ai
#   UAI_REPO_URL, UAI_ZIP_URL   use a fork or mirror instead of the configured repo
#   UAI_BRANCH               branch to install (default: auditoria-seguridad)

set -eu

REPO_URL="${UAI_REPO_URL:-https://github.com/corre00/corre-uncensored-ai.git}"
UAI_BRANCH="${UAI_BRANCH:-auditoria-seguridad}"
ZIP_URL="${UAI_ZIP_URL:-https://github.com/corre00/corre-uncensored-ai/archive/refs/heads/$UAI_BRANCH.zip}"
UV_INSTALLER_URL="https://astral.sh/uv/install.sh"
WINDOWS_CMD="powershell -ExecutionPolicy Bypass -File install.ps1"
MARKER="uncensored-ai launcher (made by install.sh)"
PATH_MARKER="# added by the uncensored-ai installer"

# Filled in by main().
OS_NAME=""
UAI_HOME_DIR=""
APP_DIR=""
BIN_DIR=""
LAUNCHER=""
PY=""
UV=""
TMP_DIR=""
DONE_LIST=""
PATH_NOTE=""

# ---------- output helpers ----------

if [ -t 1 ] && [ -z "${NO_COLOR:-}" ]; then
  C_BOLD="$(printf '\033[1m')"
  C_GREEN="$(printf '\033[32m')"
  C_YELLOW="$(printf '\033[33m')"
  C_RED="$(printf '\033[31m')"
  C_OFF="$(printf '\033[0m')"
else
  C_BOLD=""; C_GREEN=""; C_YELLOW=""; C_RED=""; C_OFF=""
fi

say()  { printf '%s\n' "$*"; }
step() { printf '\n%s==> %s%s\n' "$C_BOLD" "$*" "$C_OFF"; }
ok()   { printf '  %sok%s  %s\n' "$C_GREEN" "$C_OFF" "$*"; }
warn() { printf '  %swarning%s  %s\n' "$C_YELLOW" "$C_OFF" "$*" >&2; }
die() {
  printf '\n%sError:%s %s\n' "$C_RED" "$C_OFF" "$*" >&2
  printf 'Fix the problem above, then run the same install command again (it is safe to repeat).\n' >&2
  exit 1
}
done_add() {
  if [ -z "$DONE_LIST" ]; then
    DONE_LIST="  - $*"
  else
    DONE_LIST="$DONE_LIST
  - $*"
  fi
}

# Show paths under $HOME as ~/...
pretty() {
  # shellcheck disable=SC2088  # the ~ is display text, not a path to expand
  case "$1" in
    "$HOME"/*) printf '~/%s' "${1#"$HOME"/}" ;;
    *) printf '%s' "$1" ;;
  esac
}

# Quote a string for safe use inside a generated sh script.
sh_quote() {
  printf "'%s'" "$(printf '%s' "$1" | sed "s/'/'\\\\''/g")"
}

cleanup() {
  if [ -n "$TMP_DIR" ] && [ -d "$TMP_DIR" ]; then
    rm -rf "$TMP_DIR"
  fi
}

have() { command -v "$1" >/dev/null 2>&1; }

# On a Mac without the Command Line Tools, /usr/bin/git and /usr/bin/python3
# are stubs that pop up an install dialog. Treat them as missing.
is_macos_stub() {
  [ "$OS_NAME" = "Darwin" ] || return 1
  case "$1" in
    /usr/bin/git|/usr/bin/python3) ;;
    *) return 1 ;;
  esac
  if xcode-select -p >/dev/null 2>&1; then
    return 1
  fi
  return 0
}

have_git() {
  have git || return 1
  is_macos_stub "$(command -v git)" && return 1
  return 0
}

github_token() {
  if [ -n "${GH_TOKEN:-}" ]; then printf '%s' "$GH_TOKEN"; return 0; fi
  if [ -n "${GITHUB_TOKEN:-}" ]; then printf '%s' "$GITHUB_TOKEN"; return 0; fi
  if have gh; then gh auth token 2>/dev/null && return 0; fi
  return 1
}

download() {
  # download <url> <output file>; authenticate private GitHub archive URLs when possible.
  case "$1" in
    https://github.com/corre00/corre-uncensored-ai/archive/*)
      token="$(github_token || true)"
      if [ -n "$token" ]; then
        if have curl; then
          curl -fsSL --retry 3 --connect-timeout 20 -H "Authorization: Bearer $token" -o "$2" "$1"
        elif have wget; then
          wget -q --tries=3 --timeout=30 --header="Authorization: Bearer $token" -O "$2" "$1"
        else
          die "Neither curl nor wget was found. Install one of them and run the installer again."
        fi
        return $?
      fi
      ;;
  esac
  if have curl; then
    curl -fsSL --retry 3 --connect-timeout 20 -o "$2" "$1"
  elif have wget; then
    wget -q --tries=3 --timeout=30 -O "$2" "$1"
  else
    die "Neither curl nor wget was found. Install one of them and run the installer again."
  fi
}

# ---------- Python ----------

# Prints the interpreter path if the given command is Python 3.9+.
# Keeps the PATH name (for example /opt/homebrew/bin/python3) so upgrades do not
# break the launcher. Inside a virtualenv it uses the base Python instead.
python_ok() {
  py_path="$(command -v "$1" 2>/dev/null)" || return 1
  [ -n "$py_path" ] || return 1
  if is_macos_stub "$py_path"; then
    return 1
  fi
  "$py_path" -c 'import sys; sys.exit(0 if sys.version_info >= (3, 9) else 1)' >/dev/null 2>&1 || return 1
  py_base="$("$py_path" -c 'import sys; print(getattr(sys, "_base_executable", "") if sys.prefix != sys.base_prefix else "")' 2>/dev/null)" || py_base=""
  if [ -n "$py_base" ] && [ -x "$py_base" ]; then
    py_path="$py_base"
  fi
  printf '%s' "$py_path"
}

python_version() {
  "$1" -c 'import sys; print("%d.%d.%d" % sys.version_info[:3])' 2>/dev/null || printf '?'
}

find_system_python() {
  for cand in python3 python python3.14 python3.13 python3.12 python3.11 python3.10 python3.9; do
    if found="$(python_ok "$cand")"; then
      PY="$found"
      return 0
    fi
  done
  return 1
}

find_uv() {
  if have uv; then
    UV="$(command -v uv)"
    return 0
  fi
  for uv_cand in \
    "${UV_INSTALL_DIR:-/nonexistent}/uv" \
    "${UV_INSTALL_DIR:-/nonexistent}/bin/uv" \
    "${XDG_BIN_HOME:-/nonexistent}/uv" \
    "${XDG_DATA_HOME:-/nonexistent}/../bin/uv" \
    "$HOME/.local/bin/uv" \
    "$HOME/.cargo/bin/uv"; do
    if [ -x "$uv_cand" ]; then
      UV="$uv_cand"
      return 0
    fi
  done
  return 1
}

install_uv() {
  say "  Python 3.9 or newer was not found."
  say "  Installing uv (official installer from astral.sh) to get Python 3.12. No sudo needed."
  uv_script="$TMP_DIR/uv-install.sh"
  download "$UV_INSTALLER_URL" "$uv_script" \
    || die "Could not download the uv installer from $UV_INSTALLER_URL. Check your internet connection."
  # Same as the official `curl -LsSf https://astral.sh/uv/install.sh | sh`, but we
  # handle PATH ourselves (UV_NO_MODIFY_PATH is a documented uv installer option).
  env UV_NO_MODIFY_PATH=1 sh "$uv_script" </dev/null \
    || die "The uv installer failed. See the messages above."
  find_uv || die "uv was installed but its program was not found (looked in ~/.local/bin and ~/.cargo/bin)."
  done_add "Installed uv: $(pretty "$UV")"
}

ensure_python() {
  step "Checking Python (3.9 or newer)"
  if find_system_python; then
    ok "Found Python $(python_version "$PY"): $(pretty "$PY")"
    done_add "Python: using $(pretty "$PY") (version $(python_version "$PY"))"
    return 0
  fi
  if find_uv; then
    ok "Found uv: $(pretty "$UV")"
  else
    install_uv
  fi
  say "  Getting Python 3.12 with uv (already there = nothing to download)..."
  "$UV" python install 3.12 </dev/null || die "uv could not install Python 3.12. See the messages above."
  # --system skips virtualenvs; older uv versions do not know it, so try without.
  uv_py="$("$UV" python find --system 3.12 2>/dev/null)" \
    || uv_py="$("$UV" python find 3.12 2>/dev/null)" \
    || die "uv installed Python 3.12 but could not find it."
  PY="$(python_ok "$uv_py")" || die "The Python that uv installed ($uv_py) does not start."
  ok "Python $(python_version "$PY"): $(pretty "$PY")"
  done_add "Python: Python $(python_version "$PY") from uv: $(pretty "$PY")"
}

# ---------- app ----------

extract_zip() {
  # extract_zip <zip file> <dest dir>
  mkdir -p "$2"
  if have unzip; then
    unzip -q "$1" -d "$2"
  else
    "$PY" -m zipfile -e "$1" "$2"
  fi
}

fetch_fresh_copy() {
  # Puts a fresh copy of the repo in $TMP_DIR/app and sets HOW_FETCHED.
  new_dir="$TMP_DIR/app"
  HOW_FETCHED=""
  if have_git; then
    say "  Downloading with git..."
    if GIT_TERMINAL_PROMPT=0 git clone --quiet --depth 1 --single-branch --branch "$UAI_BRANCH" "$REPO_URL" "$new_dir" </dev/null; then
      HOW_FETCHED="git clone"
    else
      warn "git clone failed, trying the zip download instead."
      rm -rf "$new_dir"
    fi
  fi
  if [ -z "$HOW_FETCHED" ]; then
    say "  Downloading the zip from GitHub..."
    download "$ZIP_URL" "$TMP_DIR/main.zip" \
      || die "Could not download $ZIP_URL. Check your internet connection."
    extract_zip "$TMP_DIR/main.zip" "$TMP_DIR/unzipped" \
      || die "Could not unpack the downloaded zip."
    src_dir=""
    for d in "$TMP_DIR/unzipped"/*; do
      if [ -d "$d" ]; then
        src_dir="$d"
        break
      fi
    done
    [ -n "$src_dir" ] || die "The downloaded zip is empty."
    mv "$src_dir" "$new_dir"
    HOW_FETCHED="zip download"
  fi
  [ -f "$new_dir/uai.py" ] || die "The downloaded copy has no uai.py. Please report this at github.com/corre00/corre-uncensored-ai/issues"
}

ensure_app() {
  step "Getting the app into $(pretty "$APP_DIR")"
  if [ -d "$APP_DIR/.git" ] && have_git; then
    # Never pull the repository default branch. Refuse to switch a modified tree.
    if ! git -C "$APP_DIR" diff --quiet || ! git -C "$APP_DIR" diff --cached --quiet || [ -n "$(git -C "$APP_DIR" ls-files --others --exclude-standard)" ]; then
      die "The existing app folder has local changes. Back it up or move it aside before updating: $(pretty "$APP_DIR")"
    fi
    GIT_TERMINAL_PROMPT=0 git -C "$APP_DIR" fetch --depth 1 origin "$UAI_BRANCH" </dev/null \
      || die "Could not fetch branch '$UAI_BRANCH'. Check repository access and credentials."
    git -C "$APP_DIR" checkout --quiet -B "$UAI_BRANCH" FETCH_HEAD \
      || die "Could not switch the existing checkout to '$UAI_BRANCH'."
    [ -f "$APP_DIR/uai.py" ] || die "$(pretty "$APP_DIR") has no uai.py. Check the selected branch."
    ok "Updated from branch $UAI_BRANCH"
    done_add "App: updated $(pretty "$APP_DIR") from branch $UAI_BRANCH"
    return 0
  fi

  fetch_fresh_copy
  if [ -e "$APP_DIR" ]; then
    # Swap the old copy for the new one. Only our own app folder is replaced.
    old_dir="$TMP_DIR/app-old"
    mv "$APP_DIR" "$old_dir" || die "Could not move the old $(pretty "$APP_DIR") out of the way."
    if ! mv "$TMP_DIR/app" "$APP_DIR"; then
      mv "$old_dir" "$APP_DIR" || true
      die "Could not put the new copy in $(pretty "$APP_DIR")."
    fi
    ok "Updated ($HOW_FETCHED)"
    done_add "App: replaced $(pretty "$APP_DIR") with a fresh copy ($HOW_FETCHED)"
  else
    mv "$TMP_DIR/app" "$APP_DIR" || die "Could not create $(pretty "$APP_DIR")."
    ok "Installed ($HOW_FETCHED)"
    done_add "App: downloaded to $(pretty "$APP_DIR") ($HOW_FETCHED)"
  fi
}

# ---------- launcher + PATH ----------

check_launcher_free() {
  if [ -e "$LAUNCHER" ] && ! grep -q "$MARKER" "$LAUNCHER" 2>/dev/null; then
    die "$(pretty "$LAUNCHER") already exists and was not made by this installer. Rename or remove it, then run the installer again."
  fi
}

create_launcher() {
  step "Creating the uai command"
  mkdir -p "$BIN_DIR" || die "Could not create $(pretty "$BIN_DIR")."
  check_launcher_free
  tmp_launcher="$LAUNCHER.tmp.$$"
  # shellcheck disable=SC2016  # the $ signs belong to the launcher being written
  {
    say "#!/bin/sh"
    say "# $MARKER. Safe to delete; run the installer again to recreate it."
    say "UAI_PY=$(sh_quote "$PY")"
    say "UAI_APP=$(sh_quote "$APP_DIR")"
    say '# If that Python moved (for example after an upgrade), use one from PATH.'
    say 'if [ ! -x "$UAI_PY" ]; then'
    say '  for c in python3 python3.12 python; do'
    say '    if command -v "$c" >/dev/null 2>&1; then UAI_PY="$c"; break; fi'
    say '  done'
    say 'fi'
    say 'exec "$UAI_PY" "$UAI_APP/uai.py" "$@"'
  } >"$tmp_launcher" || die "Could not write $(pretty "$LAUNCHER")."
  chmod 755 "$tmp_launcher"
  mv "$tmp_launcher" "$LAUNCHER" || die "Could not write $(pretty "$LAUNCHER")."
  ok "$(pretty "$LAUNCHER")"
  done_add "Launcher: $(pretty "$LAUNCHER")"
}

shell_rc_file() {
  case "$(basename "${SHELL:-sh}")" in
    zsh) printf '%s' "${ZDOTDIR:-$HOME}/.zshrc" ;;
    bash)
      if [ "$OS_NAME" = "Darwin" ]; then
        printf '%s' "$HOME/.bash_profile"
      else
        printf '%s' "$HOME/.bashrc"
      fi
      ;;
    fish) printf '%s' "${XDG_CONFIG_HOME:-$HOME/.config}/fish/conf.d/uncensored-ai.fish" ;;
    *) printf '%s' "$HOME/.profile" ;;
  esac
}

ensure_path() {
  case ":${PATH:-}:" in
    *":$BIN_DIR:"*)
      done_add "PATH: $(pretty "$BIN_DIR") is already on your PATH"
      return 0
      ;;
  esac
  rc="$(shell_rc_file)"
  if [ -n "${UAI_NO_MODIFY_PATH:-}" ]; then
    PATH_NOTE="Add $(pretty "$BIN_DIR") to your PATH to type uai anywhere (UAI_NO_MODIFY_PATH is set, so we did not)."
    done_add "PATH: not changed (UAI_NO_MODIFY_PATH is set)"
    return 0
  fi
  if [ -f "$rc" ] && grep -q "$PATH_MARKER" "$rc" 2>/dev/null; then
    PATH_NOTE="Open a new terminal window, then type: uai"
    done_add "PATH: $(pretty "$rc") already adds $(pretty "$BIN_DIR")"
    return 0
  fi
  mkdir -p "$(dirname "$rc")" 2>/dev/null || true
  # shellcheck disable=SC2016  # these lines go into the startup file unexpanded
  case "$rc" in
    *.fish)
      line='contains $HOME/.local/bin $PATH; or set -gx PATH $HOME/.local/bin $PATH'
      ;;
    *)
      line='case ":$PATH:" in *":$HOME/.local/bin:"*) ;; *) export PATH="$HOME/.local/bin:$PATH" ;; esac'
      ;;
  esac
  if { printf '\n%s\n%s\n' "$PATH_MARKER" "$line" >>"$rc"; } 2>/dev/null; then
    PATH_NOTE="Open a new terminal window, then type: uai"
    done_add "PATH: added $(pretty "$BIN_DIR") in $(pretty "$rc")"
  else
    warn "Could not edit $(pretty "$rc")."
    PATH_NOTE="Add $(pretty "$BIN_DIR") to your PATH to type uai anywhere."
    done_add "PATH: could not edit $(pretty "$rc"), see below"
  fi
}

# ---------- main ----------

main() {
  OS_NAME="$(uname -s 2>/dev/null || printf unknown)"
  case "$OS_NAME" in
    Darwin|Linux) ;;
    MINGW*|MSYS*|CYGWIN*|Windows_NT)
      die "This is the macOS/Linux installer. On Windows, open PowerShell and run: $WINDOWS_CMD"
      ;;
    *) die "Unsupported system: $OS_NAME. This installer supports macOS and Linux." ;;
  esac
  if [ -z "${HOME:-}" ] || [ ! -d "$HOME" ]; then
    die "HOME is not set to a real folder."
  fi

  UAI_HOME_DIR="${UAI_HOME:-$HOME/.uncensored-ai}"
  APP_DIR="$UAI_HOME_DIR/app"
  BIN_DIR="$HOME/.local/bin"
  LAUNCHER="$BIN_DIR/uai"

  say "${C_BOLD}all-uncensored-ai installer${C_OFF} (macOS/Linux). Safe to run again."
  if [ "$(id -u 2>/dev/null || printf 1)" = "0" ]; then
    warn "You are running this as root. Everything will be installed for the root user only."
    warn "Normally you should run it as yourself, without sudo."
  fi
  check_launcher_free

  mkdir -p "$UAI_HOME_DIR" || die "Could not create $(pretty "$UAI_HOME_DIR")."
  TMP_DIR="$(mktemp -d "$UAI_HOME_DIR/.install.XXXXXX")" || die "Could not create a temporary folder in $(pretty "$UAI_HOME_DIR")."
  trap cleanup EXIT
  trap 'cleanup; exit 130' INT TERM

  ensure_python
  ensure_app
  create_launcher
  ensure_path

  step "Done. What this installer did:"
  say "$DONE_LIST"
  if [ -n "$PATH_NOTE" ]; then
    say ""
    say "  $PATH_NOTE"
  fi

  if [ -n "${UAI_NO_RUN:-}" ]; then
    say ""
    say "UAI_NO_RUN is set, so uai was not started. Start it any time with: uai"
    return 0
  fi

  UAI_ARGS=""
  if [ -n "${UAI_MODEL:-}" ]; then
    case "$UAI_MODEL" in
      *[!A-Za-z0-9._:/-]*|[!A-Za-z0-9]*) die "UAI_MODEL is not a model id from the list: $UAI_MODEL" ;;
    esac
    UAI_ARGS="install"
  fi

  # When piped from curl, stdin is the script itself, so talk to the terminal directly.
  if [ -n "$UAI_ARGS" ] && [ -t 0 ]; then
    step "Installing $UAI_MODEL"
    "$LAUNCHER" install "$UAI_MODEL" || say "uai stopped with an error. You can try again with: uai install $UAI_MODEL"
  elif [ -n "$UAI_ARGS" ] && [ -r /dev/tty ] && (true </dev/tty) 2>/dev/null; then
    step "Installing $UAI_MODEL"
    "$LAUNCHER" install "$UAI_MODEL" </dev/tty || say "uai stopped with an error. You can try again with: uai install $UAI_MODEL"
  elif [ -n "$UAI_ARGS" ]; then
    say ""
    say "No terminal found to talk to. Install the model any time with: uai install $UAI_MODEL"
  elif [ -t 0 ]; then
    step "Starting uai"
    "$LAUNCHER" || say "uai stopped with an error. You can start it again with: uai"
  elif [ -r /dev/tty ] && (true </dev/tty) 2>/dev/null; then
    step "Starting uai"
    "$LAUNCHER" </dev/tty || say "uai stopped with an error. You can start it again with: uai"
  else
    say ""
    say "No terminal found to talk to, so uai was not started. Start it any time with: uai"
  fi
}

main "$@"
