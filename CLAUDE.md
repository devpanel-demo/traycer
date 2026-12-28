# CLAUDE.md — DevPanel Traycer image

## Project purpose

This repo builds and publishes the standalone DevPanel Traycer Docker image to Docker Hub as `devpanel/traycer`.

The image extends `devpanel/nodejs:26-base` (Debian Bookworm, Node 26, user `www`, code-server on 8080, default `PORT=3000`).

## Conventions

- Base image: `ARG BASE_IMAGE=devpanel/nodejs:26-base` / `FROM ${BASE_IMAGE}`.
- Do **not** install Tailscale.
- Install OpenCode globally as `opencode-ai@latest` (CLI binary `opencode`). Do **not** install OpenClaw.
- Install the Traycer CLI globally: `npm install -g @traycerai/cli@${TRAYCER_VERSION}` so `traycer` is on `PATH` for user `www`.
- Pin only the main template application: `ARG TRAYCER_VERSION=1.5.4` → `@traycerai/cli@${TRAYCER_VERSION}`. Bump `TRAYCER_VERSION` alongside `VERSION` for every new release.
- Keep AI CLI tools on `@latest`: `@anthropic-ai/claude-code`, `@openai/codex`, `@google/gemini-cli`, `@xai-official/grok`, and `opencode-ai`. Do **not** add pinned version `ARG`s for those CLIs.
- Set `ENV CLAUDE_CODE_EXECUTABLE=/usr/local/bin/claude`.
- Set `ENV CODES_ENABLE=yes` and `ENV CODES_PORT=8080`.
- Traycer Host is the default foreground main process when `DP_APP_CMD` is unset. Use `traycer host start --cwd "$WEB_ROOT"`. Do **not** invent a Traycer web UI, and do **not** bind Traycer to `$PORT`. The host listens on a localhost WebSocket and is reached from Traycer Desktop or mobile after `traycer login`.
- Do **not** use `traycer host ensure`, `traycer host service`, or systemd. This container has no systemd user session. Install the host with `traycer host install --no-service-register --accept-store-format-loss` when `~/.traycer/host/install/install.json` is missing.
- Do **not** hard-code `EXPOSE` in the Dockerfile.
- Leave `TRAYCER_HOME` unset in the image. At runtime it defaults to `${APP_ROOT:-${WEB_ROOT}}/.traycer`, falling back to `/var/www/html/.traycer` only if neither `$APP_ROOT` nor `$WEB_ROOT` is set. The entrypoint symlinks `$HOME/.traycer` to `$TRAYCER_HOME` because Traycer CLI 1.5.4 always uses `$HOME/.traycer` on Linux (`traycer data init` is unavailable, and `TRAYCER_DATA_DIR` does not change the runtime folder).
- Keep `$HOME/.traycer-bootstrap` as a real directory. Traycer refuses a symlink or junction there. Copy that folder to `${APP_ROOT:-${WEB_ROOT}}/.traycer-bootstrap` for persistence.
- Do not hard-code `/var/www/html` as the application mount; DevPanel may set `$APP_ROOT` or `$WEB_ROOT` to another path.
- Preserve the DevPanel custom package installer hook and the `code-server` block in `scripts/docker-entrypoint.sh`.
- Preserve the LiteLLM default with BYOK fallback: `DP_AI_USE_LITELLM` opt-out, map only when `DP_AI_VIRTUAL_KEY` and `DP_AI_BASE_URL` are set, never set `ANTHROPIC_API_KEY` or `LANGCHAIN_API_KEY` from the virtual key, and never overwrite existing user config.
- `VERSION` must be SemVer `X.Y.Z`. On `main`, `devpanel/traycer:v${VERSION}` is immutable; bump `VERSION` before republishing.

## Image tags

- `develop` → `devpanel/traycer:rc` and `devpanel/traycer:v${VERSION}-rc.${GITHUB_RUN_NUMBER}` using `devpanel/nodejs:26-base-rc`
- `main` → `devpanel/traycer:latest` and `devpanel/traycer:v${VERSION}` using `devpanel/nodejs:26-base`

## AI agent pipeline

1. Label an issue `ai-task`, or comment `@claude` on an issue.
2. `ai-implement.yml` implements the issue on a branch from `main` and opens a PR to `develop` with labels `ai-task` and `ai-review-round-0`.
3. `ai-review.yml` reviews the PR. `REVIEW_DECISION: APPROVE` squash-merges into `develop`. `REVIEW_DECISION: REQUEST_CHANGES` starts the fix loop (max 5 rounds, then `needs-human-review`).
4. After CI passes on `develop`, `ai-promote.yml` opens a `develop` → `main` Release PR labeled `release` for manual merge.

Required secrets: `DOCKERHUB_USERNAME`, `DOCKERHUB_TOKEN`, `ANTHROPIC_API_KEY`, `PAT_TOKEN`.
