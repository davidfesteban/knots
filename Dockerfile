FROM node:24-alpine AS tested
WORKDIR /app
COPY server/package*.json ./
RUN npm ci --omit=dev --ignore-scripts --no-audit --no-fund
COPY server/*.js ./
RUN npm test && rm app.test.js

FROM node:24-alpine
COPY --from=tested /app /app
WORKDIR /app
ENV HOST=0.0.0.0
USER node
HEALTHCHECK --interval=30s --timeout=4s CMD node -e "fetch('http://127.0.0.1:8080/health').then(r=>process.exit(r.ok?0:1))"
CMD ["node", "main.js"]
