ARG BASE_IMAGE=devpanel/nodejs:26-base
FROM ${BASE_IMAGE}

# Pin the main template application so each SemVer release is reproducible.
ARG TRAYCER_VERSION=1.5.4

# Debian Bookworm, Node 26, user www (UID/GID 1000) with passwordless sudo,
# code-server on 8080, and default PORT=3000 come from the base image.
# Tailscale is intentionally not installed in this image.

# AI API keys — pass at runtime, never bake values into the image
ENV ANTHROPIC_API_KEY=""
ENV OPENAI_API_KEY=""
ENV GEMINI_API_KEY=""
ENV XAI_API_KEY=""
ENV LANGCHAIN_API_KEY=""

USER root

# Install AI SDKs globally
RUN npm install -g \
    @anthropic-ai/sdk \
    openai \
    @openai/codex@latest \
    @google/genai \
    @ai-sdk/xai \
    ai \
    langchain

# OpenCode CLI (binary: opencode)
RUN npm install -g --allow-scripts=opencode-ai opencode-ai@latest \
    && opencode --version

# AI coding CLIs: Gemini CLI, Claude Code, Grok CLI
RUN npm install -g @google/gemini-cli@latest @anthropic-ai/claude-code@latest @xai-official/grok@latest \
      --allow-scripts=@anthropic-ai/claude-code,@xai-official/grok \
    && gemini --version && claude --version && grok --version \
    && rm -rf /root/.grok

# Traycer and the bundled coding agents should use the system Claude Code.
ENV CLAUDE_CODE_EXECUTABLE=/usr/local/bin/claude

# Traycer CLI (@traycerai/cli). The npm package is a bundled Node script with
# no runtime npm dependencies. Requires Node >= 22.13; this image uses Node 26.
# The Traycer Host itself is a separate signed binary downloaded on first start
# into the persistent data folder.
RUN npm install -g "@traycerai/cli@${TRAYCER_VERSION}" \
    && traycer --version \
    && npm cache clean --force

# Runtime defaults from the task / sibling templates. The entrypoint starts
# the Traycer Host as the foreground main process. TRAYCER_HOME is left unset
# so it resolves at runtime from APP_ROOT/WEB_ROOT.
# Do not hard-code EXPOSE; Traycer Host has no public web UI, and code-server
# stays on CODES_PORT.
ENV CODES_ENABLE=yes
ENV CODES_PORT=8080

# Dedicated PVC mount point, in case a user mounts Traycer state at /traycer
RUN mkdir -p /traycer && chown www:www /traycer

COPY scripts /scripts
RUN chmod +x /scripts/docker-entrypoint.sh

USER www

#=== Start
CMD ["/bin/bash", "-c", "/scripts/docker-entrypoint.sh"]
