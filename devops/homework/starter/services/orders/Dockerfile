FROM node:20.20.2-bookworm-slim AS builder

WORKDIR /app

COPY package*.json ./
COPY packages ./packages
COPY services ./services

RUN npm ci
RUN npm run build
RUN npm prune --omit=dev

FROM node:20.20.2-bookworm-slim

ENV NODE_ENV=production
WORKDIR /app

COPY --from=builder /app /app

USER node
EXPOSE 8080

CMD ["npm", "run", "start", "-w", "@aceup/orders-service"]
# differential CI validation
