---
name: qa-api
description: >-
  curl QA for the Twenty server API (REST, GraphQL, metadata, health, auth errors) on the local stack. Use when twenty-server or emails change. NOT for browser UI checks (use qa-web).
metadata:
  version: '1.0.0'
---

# QA: Server API (twenty-server)

Drive the API with `curl` (and `jq` for responses). The only browser step is minting an API key; use the `droid-control` web route (agent-browser) for it.

## Testing Target

Always the stack built from this checkout:

1. If `curl -sf http://localhost:3000/healthz` succeeds (CI starts the stack before QA), use it.
2. Otherwise run `.factory/skills/qa/scripts/start-local-stack.sh prepare` (blocking, allow 25 minutes), then `.factory/skills/qa/scripts/start-local-stack.sh serve` as a background job, and poll `/healthz`.
3. API base: `http://localhost:3000`. Endpoints: `/healthz`, `/rest/<objectNamePlural>`, `/graphql` (workspace data), `/metadata` (data model), `/rest/metadata/...`.

Never call a hosted API (api.twenty.com) for PR QA. If the stack is down, report all API flows BLOCKED with the tail of `${QA_LOG_DIR:-/tmp/qa-stack}/server.log`.

## Authentication

Sessions are cookie-based and scoped to workspace subdomains, so API QA uses a per-run API key:

1. Sign in as admin `jane.austen@apple.dev` in the browser (password: `DEFAULT_PASSWORD` from `packages/twenty-e2e-testing/.env.example`; steps in config.yaml `auth.login_steps`).
2. Settings > Developers > API Keys (`/settings/developers/apis/new`): create key `qa-<RUN_ID>`, pick a role (Admin unless the diff is about API-key permissions), save, copy the token shown once.
3. Write it to `/tmp/qa-<RUN_ID>/api-key` (mode 600). Never under `qa-results/`, never in the report, never echoed in a command line you capture as evidence. Read it per request: `-H "Authorization: Bearer $(cat /tmp/qa-$RUN_ID/api-key)"`.

If key creation fails, report API flows BLOCKED with the UI error.

## Flow Menu

Pick the flows the diff touches plus adjacent checks. Record the request (without the auth header) and a trimmed response as evidence. Watch the new lines of `server.log` and `worker.log` after every write.

### A1. Health
`GET /healthz` returns 200. Run first when the stack, boot, migrations or health code change.

### A2. REST record CRUD
Trigger: REST controllers, query builders, record services, object metadata.
`POST /rest/companies` with `{"name":"qa-<RUN_ID>"}` -> 201 with an `id`; `GET /rest/companies/<id>` returns it; `PATCH` a field and re-read; `DELETE` -> later `GET` is 404 or the record is soft-deleted as the API documents. Check list pagination (`limit`, `starting_after`) and a filter (`filter=name[eq]:qa-<RUN_ID>`).

### A3. GraphQL records
Trigger: GraphQL resolvers, workspace schema, query args.
`POST /graphql` with a `companies(filter: ...)` query and a `createCompany` mutation. Success: data with no `errors`; the created record is visible through REST too.

### A4. Metadata API
Trigger: metadata modules, object/field creation, data model.
`POST /metadata` with an `objects` query; create a custom field `qa<RUN_ID with non-alphanumerics removed>` on Company (names must be camelCase, e.g. `qaLocal1700000000`) via the metadata mutation, then confirm A2 can write it. Success: the field appears in metadata and in REST responses.

### A5. Auth and error handling (negative)
- No `Authorization` header -> 401/403 with a JSON error, no stack trace in the body.
- Malformed bearer token -> 401.
- Unknown object (`/rest/notanobject`) -> 4xx with a clear message.
- Invalid payload (wrong type for a field) -> 400 with field-level detail.
- Each must leave no unhandled exception in `server.log`.

### A6. Permissions through API keys
Trigger: role/permission services, API-key role assignment.
The seeded Member and Guest roles cannot be assigned to API keys. As admin, first create a role in Settings > Members > Roles with "assignable to API keys" on and record update off, mint a second key with it, then confirm a write returns a permission error while a read still works.

### A7. Async side effects
Trigger: jobs, BullMQ queues, timeline, search vectors, webhooks.
After A2/A3 writes, wait a few seconds and confirm the side effect landed (timeline activity via GraphQL `timelineActivities`, search via the search query). A clean API response with a worker exception in `worker.log` is a FAIL.

### A8. Emails
Trigger: `packages/twenty-emails/**` or email services. Trigger the email (invite a member in Settings, or password reset) and read the rendered email from `worker.log` (the worker runs the email job; `EMAIL_DRIVER=LOGGER`). Success: the subject and the key link/text render, no template errors.

## Known Failure Modes

1. **Workspace subdomain cookies.** Do not try to reuse browser cookies with curl; use the API key.
2. **API key shown once.** If the token was not captured, delete the key and create another.
3. **Worker lag.** Side effects (timeline, search) are asynchronous; poll for up to 15 seconds before failing.
4. **Rate limiting.** The e2e env raises `APPLICATION_API_RATE_LIMITING_LIMIT`; a 429 against a developer's own `.env` is environmental, report FLAKY with the header values.
5. **Billing endpoints.** Stripe is disabled locally; billing flows are BLOCKED.
