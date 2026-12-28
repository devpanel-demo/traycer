#!/bin/bash
# Turn on bash's job control
set -m

DATA_ROOT="${APP_ROOT:-${WEB_ROOT:-/var/www/html}}"
export DATA_ROOT
export APP_ROOT="${APP_ROOT:-$DATA_ROOT}"
export WEB_ROOT="${WEB_ROOT:-$DATA_ROOT}"

# --- LiteLLM default with BYOK precedence ---
# DevPanel injects DP_AI_VIRTUAL_KEY and DP_AI_BASE_URL when isUsingAIKey is enabled.
# Mapping runs only when DP_AI_USE_LITELLM is not disabled and both values are set.
# User-provided provider keys always win. This block only exports process env and
# never writes to TRAYCER_HOME, so persisted Traycer credentials and settings stay intact.
dp_ai_use_litellm="${DP_AI_USE_LITELLM:-true}"
dp_ai_use_litellm_lc="$(printf '%s' "$dp_ai_use_litellm" | tr '[:upper:]' '[:lower:]')"
if [[ "$dp_ai_use_litellm_lc" != "false" && "$dp_ai_use_litellm_lc" != "0" && "$dp_ai_use_litellm_lc" != "no" ]] \
  && [[ -n "${DP_AI_VIRTUAL_KEY:-}" && -n "${DP_AI_BASE_URL:-}" ]]; then
  LITELLM_BASE="${DP_AI_BASE_URL}"
  while [[ "$LITELLM_BASE" == */ ]]; do
    LITELLM_BASE="${LITELLM_BASE%/}"
  done

  # Anthropic / Claude Code: never set ANTHROPIC_API_KEY from the virtual key.
  # Setting ANTHROPIC_API_KEY overrides/breaks Claude Code auth.
  if [[ -z "${ANTHROPIC_API_KEY:-}" && -z "${ANTHROPIC_AUTH_TOKEN:-}" && -z "${ANTHROPIC_BASE_URL:-}" ]]; then
    export ANTHROPIC_AUTH_TOKEN="$DP_AI_VIRTUAL_KEY"
    export ANTHROPIC_BASE_URL="$LITELLM_BASE"
  fi

  # OpenAI / Codex (OpenAI-compatible)
  if [[ -z "${OPENAI_API_KEY:-}" && -z "${OPENAI_BASE_URL:-}" ]]; then
    export OPENAI_API_KEY="$DP_AI_VIRTUAL_KEY"
    export OPENAI_BASE_URL="${LITELLM_BASE}/v1"
  fi
fi
unset LITELLM_BASE dp_ai_use_litellm dp_ai_use_litellm_lc

# --- Custom packages ---
[ -f "${APP_ROOT}/.devpanel/custom_package_installer.sh" ] && /bin/bash "${APP_ROOT}/.devpanel/custom_package_installer.sh" >> /tmp/custom_package_installer.log

# --- code-server ---
if [[ "$CODES_ENABLE" == "yes" ]]; then
if [[ "$CODES_AUTH" == "yes" ]]; then
sudo -u www -E -- code-server --port $CODES_PORT --host 0.0.0.0 $CODES_WORKING_DIR --user-data-dir=$CODES_USER_DATA_DIR &
else
sudo -u www -E -- code-server --auth none --port $CODES_PORT --host 0.0.0.0 $CODES_WORKING_DIR --user-data-dir=$CODES_USER_DATA_DIR &
fi
fi

# --- Persist Traycer state on the DevPanel volume ---
# Traycer CLI 1.5.4 stores runtime data in $HOME/.traycer. On Linux,
# `traycer data init` / `data migrate` are unavailable, and TRAYCER_DATA_DIR
# does not change the runtime folder. ~/.traycer may be a symlink, but
# ~/.traycer-bootstrap must stay a real directory: Traycer refuses a link.
if [[ -z "${HOME:-}" ]]; then
  export HOME=/home/www
fi
mkdir -p "$HOME"

export TRAYCER_HOME="${TRAYCER_HOME:-$DATA_ROOT/.traycer}"
TRAYCER_BOOTSTRAP_HOME="${TRAYCER_BOOTSTRAP_HOME:-$DATA_ROOT/.traycer-bootstrap}"

persist_traycer_home() {
  mkdir -p "$TRAYCER_HOME"
  chmod 700 "$TRAYCER_HOME" 2>/dev/null || true

  if [[ -L "$HOME/.traycer" ]]; then
    ln -sfn "$TRAYCER_HOME" "$HOME/.traycer"
    return 0
  fi

  if [[ -d "$HOME/.traycer" ]]; then
    if [[ -z "$(ls -A "$TRAYCER_HOME" 2>/dev/null)" ]]; then
      cp -a "$HOME/.traycer"/. "$TRAYCER_HOME"/
    fi
    rm -rf "$HOME/.traycer"
  elif [[ -e "$HOME/.traycer" ]]; then
    rm -f "$HOME/.traycer"
  fi

  ln -sfn "$TRAYCER_HOME" "$HOME/.traycer"
}

persist_traycer_bootstrap() {
  mkdir -p "$TRAYCER_BOOTSTRAP_HOME"
  chmod 700 "$TRAYCER_BOOTSTRAP_HOME" 2>/dev/null || true

  if [[ -L "$HOME/.traycer-bootstrap" ]]; then
    rm -f "$HOME/.traycer-bootstrap"
  fi
  mkdir -p "$HOME/.traycer-bootstrap"
  chmod 700 "$HOME/.traycer-bootstrap" 2>/dev/null || true

  if [[ -n "$(ls -A "$TRAYCER_BOOTSTRAP_HOME" 2>/dev/null)" ]] \
    && [[ -z "$(ls -A "$HOME/.traycer-bootstrap" 2>/dev/null)" ]]; then
    cp -a "$TRAYCER_BOOTSTRAP_HOME"/. "$HOME/.traycer-bootstrap"/
  fi
  if [[ -n "$(ls -A "$HOME/.traycer-bootstrap" 2>/dev/null)" ]]; then
    cp -a "$HOME/.traycer-bootstrap"/. "$TRAYCER_BOOTSTRAP_HOME"/
  fi
}

persist_traycer_home
persist_traycer_bootstrap

# --- Optional DP_APP_CMD override ---
if [ -n "$DP_APP_CMD" ]; then
  echo "🚀 Running: $DP_APP_CMD"
  cd "$WEB_ROOT"
  eval "$DP_APP_CMD"
  exit $?
fi

# --- Default: Traycer Host as the foreground main process ---
# Traycer has no public web UI. The host listens on a localhost WebSocket and
# reaches Traycer Desktop / mobile through Traycer's relay after `traycer login`.
# `traycer host start` is the documented foreground supervisor and does not need
# systemd. `host ensure` / `host service` register a systemd user service, which
# this container does not provide.
host_install_record="$HOME/.traycer/host/install/install.json"
if [[ ! -f "$host_install_record" ]]; then
  echo "📦 Installing Traycer Host into ${TRAYCER_HOME}"
  # --no-service-register installs bytes only and skips OS service registration.
  # --accept-store-format-loss is required here because the CLI refuses a first
  # install when it cannot reach a systemd user session to prove quiescence.
  # A fresh DevPanel volume has no existing Traycer chat stores to lose.
  if ! traycer host install --no-service-register --accept-store-format-loss; then
    echo "Traycer Host install failed. The container needs outbound network access on first start."
    exit 1
  fi
fi

if ! traycer whoami --local >/dev/null 2>&1; then
  echo "🔐 Traycer is not signed in. Open a terminal in this container and run: traycer login"
  echo "   Then connect from Traycer Desktop or the mobile app. This image has no web UI."
fi

echo "🚀 Starting Traycer Host in the foreground (data: ${TRAYCER_HOME})"
exec traycer host start --cwd "$WEB_ROOT"
