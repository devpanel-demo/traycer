# DevPanel Traycer

Standalone DevPanel Docker template for [Traycer](https://traycer.ai), the agent orchestration host and CLI (`@traycerai/cli`). The image is published to Docker Hub as [`devpanel/traycer`](https://hub.docker.com/r/devpanel/traycer).

It extends `devpanel/nodejs:26-base` (Debian Bookworm, Node 26, user `www`, code-server on port 8080) and adds AI SDKs, coding CLIs, and a pinned Traycer CLI. Tailscale is not included.

Traycer Host starts automatically as the container's main process. Traycer does **not** ship a public web UI. The host listens on a localhost WebSocket and is reached from Traycer Desktop or the mobile app after you sign in. You do not need to set `DP_APP_CMD`.

## Image tags

| Branch | Base image | Tags |
| --- | --- | --- |
| `main` | `devpanel/nodejs:26-base` | `devpanel/traycer:latest`, `devpanel/traycer:vX.Y.Z` |
| `develop` | `devpanel/nodejs:26-base-rc` | `devpanel/traycer:rc`, `devpanel/traycer:vX.Y.Z-rc.<run>` |

Release tags are immutable. If `devpanel/traycer:vX.Y.Z` already exists, the `main` publish job fails until `VERSION` is bumped.

## Deploy on DevPanel

1. Create an application from this repository, or point DevPanel at the published image `devpanel/traycer:latest`.
2. Persist Traycer state (see [Persistence](#persistence)).
3. Leave `DP_APP_CMD` empty so the entrypoint starts the Traycer Host. Set `DP_APP_CMD` only when you want to replace that default process.
4. Open a DevPanel terminal in the running container and sign in (see [First login](#first-login)).
5. Connect from Traycer Desktop or the mobile app. This image has no browser UI on `$PORT`.

On boot the entrypoint:

1. Maps LiteLLM defaults from `DP_AI_VIRTUAL_KEY` and `DP_AI_BASE_URL` when BYOK credentials are not already set.
2. Runs `.devpanel/custom_package_installer.sh` when that file exists.
3. Starts code-server when `CODES_ENABLE=yes`.
4. If `DP_APP_CMD` is set, `cd`s to `$WEB_ROOT` and runs that command instead of Traycer.
5. Otherwise persists `~/.traycer` onto the application volume, installs the Traycer Host if needed, and `exec`s:

```bash
traycer host start --cwd "$WEB_ROOT"
```

`traycer host start` is the documented foreground supervisor. It blocks until the host exits. This container has no systemd user session, so the entrypoint does **not** run `traycer host ensure` or `traycer host service start`. Those commands register a systemd user service.

The first start downloads the signed Traycer Host archive into the persistent data folder. Later restarts reuse the installed host.

### Optional `DP_APP_CMD` override

If `DP_APP_CMD` is set, the entrypoint changes to `$WEB_ROOT` and runs that command instead of Traycer Host:

```bash
cd "$WEB_ROOT"
eval "$DP_APP_CMD"
```

Use this only when you need a custom foreground process.

## First login

Traycer Host can start before you sign in, but it stays unprovisioned until the machine is authorized. Remote Desktop and mobile clients cannot attach until then.

1. Start the application and wait until the container logs show `Starting Traycer Host`.
2. Open a DevPanel terminal in the running container.
3. Sign in:

```bash
traycer login
```

4. Open the printed URL on any device, enter the short code, and approve. This also authorizes a host that is already running.
5. Confirm the session:

```bash
traycer whoami
traycer host status
```

6. In Traycer Desktop, open Settings, open the computer picker, and choose the DevPanel host. Then start a Task on that host.

`traycer login` uses a device code, so it works over SSH and in a DevPanel terminal. Credentials are stored in `$TRAYCER_HOME/cli/credentials`.

If the host is running but Desktop cannot see it, check `traycer host logs --tail 200`. An unsigned host logs that the relay uplink is down until `traycer login` succeeds.

## Persistence

Traycer CLI 1.5.4 stores runtime data in `$HOME/.traycer` (credentials, CLI config, host install, host identity, worktrees). On Linux, `traycer data init` and `traycer data migrate` are not available, and `TRAYCER_DATA_DIR` does not change the runtime folder.

The entrypoint therefore keeps the image `HOME` and:

- symlinks `$HOME/.traycer` to `${TRAYCER_HOME:-${APP_ROOT:-${WEB_ROOT}}/.traycer}`
- keeps `$HOME/.traycer-bootstrap` as a real directory, because Traycer refuses a symlink there, and copies that folder to `${APP_ROOT:-${WEB_ROOT}}/.traycer-bootstrap`

| Path | When to use |
| --- | --- |
| `${APP_ROOT:-${WEB_ROOT}}/.traycer` | Default. Resolves from `$APP_ROOT`, then `$WEB_ROOT`. Falls back to `/var/www/html/.traycer` only if neither variable is set. |
| `/traycer` | Pre-created and owned by `www:www`. Mount a dedicated PVC here and set `TRAYCER_HOME=/traycer`. |

Keep `$APP_ROOT` / `$WEB_ROOT` (or `/traycer`) on persistent storage so sign-in, host identity, and the installed host survive restarts. The first start re-downloads the host only when `~/.traycer/host/install/install.json` is missing.

## Environment variables

| Variable | Default | Description |
| --- | --- | --- |
| `TRAYCER_HOME` | `${APP_ROOT:-${WEB_ROOT}}/.traycer` | Persistent Traycer data directory. The entrypoint symlinks `$HOME/.traycer` here. |
| `TRAYCER_BOOTSTRAP_HOME` | `${APP_ROOT:-${WEB_ROOT}}/.traycer-bootstrap` | Persistent copy of Traycer's location-record directory. `$HOME/.traycer-bootstrap` itself stays a real directory. |
| `PORT` | `3000` from the base image | Unused by Traycer Host. The host listens on a localhost WebSocket with a dynamic port. The Dockerfile does not hard-code `EXPOSE`. |
| `CLAUDE_CODE_EXECUTABLE` | `/usr/local/bin/claude` | Makes integrations use the system Claude Code CLI. |
| `ANTHROPIC_API_KEY` | empty | Anthropic API key. When set, LiteLLM mapping leaves Anthropic settings untouched. |
| `ANTHROPIC_AUTH_TOKEN` | unset | Claude Code auth token. Filled from `DP_AI_VIRTUAL_KEY` only when LiteLLM mapping runs and Anthropic BYOK is unset. |
| `ANTHROPIC_BASE_URL` | unset | Anthropic API base URL. Filled from `DP_AI_BASE_URL` only when LiteLLM mapping runs and Anthropic BYOK is unset. |
| `OPENAI_API_KEY` | empty | OpenAI API key. When set, LiteLLM mapping leaves OpenAI settings untouched. |
| `OPENAI_BASE_URL` | unset | OpenAI-compatible API base URL. Filled from `${DP_AI_BASE_URL}/v1` only when LiteLLM mapping runs and OpenAI BYOK is unset. |
| `GEMINI_API_KEY` | empty | Google Gemini API key. |
| `XAI_API_KEY` | empty | xAI API key. |
| `LANGCHAIN_API_KEY` | empty | LangChain API key. This is for LangSmith tracing and is never set from LiteLLM. |
| `DP_AI_VIRTUAL_KEY` | unset | LiteLLM virtual API key injected by DevPanel when `isUsingAIKey` is enabled. |
| `DP_AI_BASE_URL` | unset | LiteLLM proxy base URL (for example `https://ai.drupalforge.org`). Trailing slashes are stripped. |
| `DP_AI_USE_LITELLM` | enabled | Opt-out toggle for LiteLLM mapping. Set `false`, `0`, or `no` (any case) to disable. |
| `CODES_ENABLE` | `yes` | Start code-server. |
| `CODES_AUTH` | unset | Set `yes` to require code-server authentication. |
| `CODES_PORT` | `8080` | code-server port. |
| `DP_APP_CMD` | unset | Optional override. When set, this command replaces the default Traycer Host process. |
| `DP_HOSTNAME` | set by DevPanel | Public hostname for the application. Traycer Host does not consume it. |

Pass API keys at runtime. They are empty placeholders in the image.

Traycer provider credentials are configured in Traycer Desktop under Settings › Providers, or through the provider CLIs already installed in this image (`claude`, `codex`, `gemini`, `grok`, `opencode`). The LiteLLM mapping exports process environment variables for those CLIs. It does not write Traycer settings files.

### Default LiteLLM access and BYOK

When DevPanel enables `isUsingAIKey`, it injects `DP_AI_VIRTUAL_KEY` and `DP_AI_BASE_URL`. If `DP_AI_USE_LITELLM` is not disabled and both values are present, the entrypoint maps those defaults onto Claude Code and Codex:

- Anthropic / Claude Code: if `ANTHROPIC_API_KEY`, `ANTHROPIC_AUTH_TOKEN`, and `ANTHROPIC_BASE_URL` are all empty, export `ANTHROPIC_AUTH_TOKEN` from the virtual key and `ANTHROPIC_BASE_URL` from the LiteLLM base URL. The entrypoint does not set `ANTHROPIC_API_KEY`, because that variable overrides Claude Code auth.
- OpenAI / Codex: if `OPENAI_API_KEY` and `OPENAI_BASE_URL` are empty, export `OPENAI_API_KEY` from the virtual key and `OPENAI_BASE_URL` as `${DP_AI_BASE_URL}/v1`.

Bring Your Own Key takes precedence. Set `ANTHROPIC_API_KEY` to use your Anthropic key, and set `OPENAI_API_KEY` to use your OpenAI key. For each provider you configure, the entrypoint leaves that provider's key and base URL unchanged and does not inject the LiteLLM URL. To turn the default LiteLLM mapping off entirely, set `DP_AI_USE_LITELLM=false`. Mapping only exports process environment variables; it does not overwrite keys or settings already persisted under `TRAYCER_HOME`.

## What's installed

- AI SDKs: `@anthropic-ai/sdk`, `openai`, `@openai/codex`, `@google/genai`, `@ai-sdk/xai`, `ai`, `langchain`
- OpenCode: `opencode-ai@latest` (`opencode`)
- AI CLIs: Gemini CLI (`gemini`), Claude Code (`claude`), Grok CLI (`grok`) — installed at `@latest`
- Traycer CLI: global install of `@traycerai/cli`, with `traycer` on `PATH`

The Traycer Host binary is not baked into the image. The CLI downloads and verifies it on first start.

### Pinned versions

Only the main template application is pinned. AI CLI tools stay on `@latest`. Bump `TRAYCER_VERSION` together with `VERSION` for each new release.

| ARG | Default | Package |
| --- | --- | --- |
| `TRAYCER_VERSION` | `1.5.4` | `@traycerai/cli` |

## Release workflow

Image versions come from the [`VERSION`](VERSION) file and must be SemVer `X.Y.Z`.

1. Land changes on `develop`. CI publishes `devpanel/traycer:rc` and `devpanel/traycer:vX.Y.Z-rc.<run>`.
2. Bump `VERSION` when you are ready for a production release (`1.0.0` → `1.0.1`, `1.1.0`, or `2.0.0`). Also bump `TRAYCER_VERSION` in the Dockerfile when the Traycer CLI version changes.
3. Merge to `main`. CI publishes `devpanel/traycer:latest` and `devpanel/traycer:vX.Y.Z`.
4. If `vX.Y.Z` already exists on Docker Hub, the publish job fails. Bump `VERSION` and publish again.

GitHub Actions needs `DOCKERHUB_USERNAME` and `DOCKERHUB_TOKEN`.

## CI automation

Required repository secrets:

| Secret | Purpose |
| --- | --- |
| `DOCKERHUB_USERNAME` | Docker Hub login for image publish and README sync |
| `DOCKERHUB_TOKEN` | Docker Hub token for image publish and README sync |
| `ANTHROPIC_API_KEY` | Claude Code Actions for implement, review, and fix jobs |
| `PAT_TOKEN` | Personal access token with `repo` and `workflow` scopes so automation can push branches, open PRs, and update workflow files |

The automated pipeline uses the `develop` branch plus these labels: `ai-task`, `ai-review-round-0` through `ai-review-round-5`, `needs-human-review`, and `release`. Create the `develop` branch and those labels before enabling the AI workflows.

## Local build

```bash
docker build -t devpanel/traycer:local .
docker run --rm -it \
  -e APP_ROOT=/data \
  -e WEB_ROOT=/data \
  -e CODES_ENABLE=yes \
  -p 8080:8080 \
  -v "$PWD/.traycer-data:/data" \
  devpanel/traycer:local
```

Then, in another terminal:

```bash
docker exec -it <container> traycer login
docker exec -it <container> traycer host status
```

Traycer Host does not serve a page on port 3000. Use code-server on 8080 for an in-browser editor, and Traycer Desktop or mobile to work with the host.
