# syntax=docker/dockerfile:1

# ---- Base -------------------------------------------------------------
# Pinned major+minor version (not `latest`) so builds are reproducible and
# don't silently pick up a breaking Node release. Node 24 is the current
# Active LTS line ("Krypton") - Node 20 reached end-of-life in April 2026
# and would ship with no further security patches. Alpine keeps the image
# small and reduces attack surface vs the full Debian-based image.
FROM node:24.18-alpine3.24 AS base
WORKDIR /app

# ---- Dependencies -------------------------------------------------------
# Installed in their own stage, from just the manifest files, so this layer
# only invalidates when dependencies actually change - not on every source
# edit. npm ci (not install) uses package-lock.json exactly as committed,
# for reproducible, audit-able installs.
FROM base AS deps
COPY package.json package-lock.json ./
RUN npm ci --omit=dev --no-audit --no-fund

# ---- Runtime --------------------------------------------------------------
FROM base AS runtime
ENV NODE_ENV=production

# Run as a dedicated non-root, non-privileged user rather than root or the
# image's default `node` user, so the container's UID/GID is explicit and
# doesn't depend on upstream image defaults changing.
RUN addgroup -S vexar && adduser -S vexar -G vexar

# Only the pruned production node_modules and application source are
# copied in - no build tools, dev dependencies, .git, tests, or .env files
# (see .dockerignore) end up in the final image or its layer history.
COPY --from=deps /app/node_modules ./node_modules
COPY package.json ./
COPY server.js ./
COPY src ./src
# Note: schema.sql is deliberately NOT copied in - it's a migration
# artifact applied via the migration process (see Deliverable 5), not
# something the running application reads. Keeping it out of the image
# avoids shipping unused files into the runtime attack surface.

RUN chown -R vexar:vexar /app
USER vexar

EXPOSE 3000

# Container-level health signal, independent of any orchestrator-level
# probe config (Deliverable 3) - lets `docker ps` / `docker inspect` and
# tools like Compose reflect real app health, not just process liveness.
HEALTHCHECK --interval=30s --timeout=3s --start-period=10s --retries=3 \
  CMD node -e "require('http').get('http://127.0.0.1:3000/healthz', r => process.exit(r.statusCode === 200 ? 0 : 1)).on('error', () => process.exit(1))"

# Exec form (not shell form) so Node runs as PID 1 directly and receives
# SIGTERM/SIGINT straight from the container runtime - this is what makes
# the graceful-shutdown handling in server.js actually work in a container.
# No shell wrapper is interposed to swallow the signal.
CMD ["node", "server.js"]
