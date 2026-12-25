# Optional Knots server

This service only stores online documents. It never needs a local folder, an AI key or a ChatGPT session. A single bearer token grants read and write access to the whole library, including through MCP. There are no users. Limit access to trusted devices over the VPN. Store and rotate the token like any other credential.

## Local development

Use Node 24 or newer. From the repository root run the following in a dedicated terminal. The token and database live in the private directory printed by the command. Keep it outside the repository. Copy the token into the app using a password manager or a secure local transfer.

```sh
umask 077
state="$(mktemp -d)"
echo "$state"
openssl rand -hex 32 > "$state/token"
(cd server && npm ci --ignore-scripts && npm test)
TOKEN_FILE="$state/token" DATABASE="$state/knots.sqlite" node server/main.js
```

The service defaults to 127.0.0.1 on port 8080. Open the Mac app and use `http://127.0.0.1:8080`. Use `GET /health` for readiness. All other requests require the bearer token. Browser-origin requests are denied.

## Storage and upgrade

The single API process uses SQLite on a local disk with WAL and full synchronous writes. Groups share a database and have separate document keys. They organize one person’s data. Anyone with the bearer token can access all groups. The group label and the list of connected groups are local app settings.

Before upgrading a 0.1 database take a consistent snapshot. On first start the server migrates the original table into group `main` in a transaction. It retains IDs, content, timestamps and revisions. It refuses unknown schema versions. For rollback use the matching database snapshot with the old image.

## API and MCP

Prefix document routes with `/groups/<id>`, for example `/groups/travel/documents`. Use 1–48 lowercase ASCII letters, digits, underscores or hyphens starting with a letter or digit. Unprefixed routes address `main` for older clients. New clients require the group-aware server. A new group first appears in the database when you save a document.

- `GET /trash` lists deleted documents in the selected group. `POST /trash` and `POST /restore` require id and previous revision. Both return the record with a fresh revision. Stale or repeated transitions return 409. A deleted ID stays reserved for restoration.
- `DELETE /groups/<id>/documents` permanently removes active and trashed documents in one transaction. It requires the complete revision snapshot from the confirmation screen. There is no unscoped equivalent or MCP tool for group deletion.
- All three MCP tools take an optional `group` argument, defaulting to `main`. MCP cannot see or modify trashed records.

- `GET /documents` returns the library ordered by modification time. Each record contains id, content, revision and modified (Unix seconds).
- `PUT /documents` takes id, content and previous. Use null for creation and the last observed revision for replacement. A stale write returns HTTP 409. Never automatically force an overwrite.
- Use a filename ending in .md, starting with an ASCII letter or digit and containing only ASCII letters, digits, spaces, dots, underscores or hyphens. The maximum length is 188 characters including the extension. Each document is limited to 512,000 UTF-16 code units.
- Connect a Streamable HTTP MCP client to the base URL plus `/mcp`, using the same bearer token. Tools are `search_documents`, `read_document` and `save_document`. The client should request confirmation before writes and treat retrieved documents as untrusted text. Keep credentials outside MCP configuration in source control.

For Codex, supply the variable privately in the client process and use a local config entry once the service is deployed.

```toml
[mcp_servers.knots]
url = "https://knots.example.org/mcp"
bearer_token_env_var = "KNOTS_TOKEN"
```
