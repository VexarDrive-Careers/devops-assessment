# syntax=docker/dockerfile:1

# --- Stage 1: install deps with dev tooling available ----------------------
FROM node:22-alpine AS deps
WORKDIR /app
COPY package.json package-lock.json* ./
# npm ci for reproducible, lockfile-exact installs; omit=dev keeps devDeps
# (eslint, supertest) out of the runtime image entirely.
RUN npm ci --omit=dev --no-audit --no-fund

# --- Stage 2: minimal runtime image -----------------------------------------
FROM node:22-alpine AS runtime
ENV NODE_ENV=production
WORKDIR /app

# Alpine already ships a non-root "node" user (uid 1000) - reuse it instead
# of running as root, which the original image did by default.
COPY --from=deps /app/node_modules ./node_modules
COPY package.json ./
COPY server.js validators.js ./

# curl is only needed for the container HEALTHCHECK below; alpine's base is
# already minimal so this is a small, deliberate addition, not bloat.
RUN apk add --no-cache curl \
    && chown -R node:node /app

USER node
EXPOSE 3000
# No SSH, no shell access baked in, no extra ports exposed.

HEALTHCHECK --interval=30s --timeout=3s --start-period=10s --retries=3 \
  CMD curl -fs http://localhost:3000/health || exit 1

# Plain `node` as PID 1 forwards SIGTERM correctly for our graceful-shutdown
# handler in server.js; no need for tini/dumb-init since we don't spawn
# child processes.
CMD ["node", "server.js"]
