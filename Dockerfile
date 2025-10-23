# Accept target platform as build argument (defaults to amd64)
ARG TARGETPLATFORM=linux/amd64

FROM --platform=$TARGETPLATFORM node:22-alpine AS base

# Install dependencies only when needed
FROM base AS deps
RUN apk add --no-cache libc6-compat
WORKDIR /app

# Copy root lockfile and package.json
COPY package.json package-lock.json* ./

# Copy package.json files for workspace dependencies  
COPY admin/package.json ./admin/package.json
COPY shared/package.json ./shared/package.json

# Install dependencies
RUN npm ci --only=production && npm cache clean --force
# Install the correct platform-specific lightningcss binary for Alpine (musl)
RUN npm install lightningcss-linux-x64-musl

# Install all dependencies (including dev dependencies for build)
FROM base AS deps-dev
RUN apk add --no-cache libc6-compat
WORKDIR /app

COPY package.json package-lock.json* ./
COPY admin/package.json ./admin/package.json
COPY shared/package.json ./shared/package.json

RUN npm ci && npm cache clean --force
RUN npm install lightningcss-linux-x64-musl

# Build the app
FROM base AS builder
WORKDIR /app

# Copy dependencies
COPY --from=deps-dev /app/node_modules ./node_modules

# Copy source code
COPY . .

# Accept build arguments for Next.js configuration
ARG NODE_ENV=production
ARG CDN_URL

# Build the admin app
ENV NEXT_TELEMETRY_DISABLED=1
ENV NODE_ENV=${NODE_ENV}
ENV CDN_URL=${CDN_URL}
RUN npm run build --workspace=admin

# Production runner
FROM base AS runner
WORKDIR /app

ENV NODE_ENV=production
ENV NEXT_TELEMETRY_DISABLED=1

RUN addgroup --system --gid 1001 nodejs
RUN adduser --system --uid 1001 nextjs

# Create .next directory with correct permissions
RUN mkdir -p admin/.next
RUN chown -R nextjs:nodejs admin/.next

# Copy standalone output and static files
COPY --from=builder --chown=nextjs:nodejs /app/admin/.next/standalone ./
# Copy static files from the correct location in builder
COPY --from=builder --chown=nextjs:nodejs /app/admin/.next/static ./admin/.next/static

USER nextjs

EXPOSE 3000
ENV PORT=3000
ENV HOSTNAME="0.0.0.0"
# For local testing - remove in production
ENV NEXTAUTH_URL=http://localhost:3000
ENV AUTH_TRUST_HOST=true

# Work from /app/admin where the static files will be
WORKDIR /app/admin
CMD ["node", "server.js"]