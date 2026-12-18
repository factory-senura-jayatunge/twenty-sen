---
name: qa-web
description: >-
  Browser QA for the Twenty CRM web app on the local stack via droid-control. Use when front, ui or shared code changes. NOT for API-only checks.
metadata:
  version: '1.0.0'
---

# QA: Web app (twenty-front)

Use the `droid-control` skill for every browser interaction: its web route (agent-browser) plus Capture and Verify. Load Compose only when both `video_evidence` and `droid_control.compose` are true in `.factory/skills/qa/config.yaml`. This file says WHAT to test and what success looks like; droid-control owns HOW.

## Testing Target

This repo has no preview deployments, so always test a stack built from the checked-out branch (local dev server strategy):

1. If `curl -sf http://localhost:3000/healthz` already succeeds (CI starts the stack before QA), use it.
2. Otherwise run `.factory/skills/qa/scripts/start-local-stack.sh prepare` (blocking, allow 25 minutes), then start `.factory/skills/qa/scripts/start-local-stack.sh serve` as a background job and poll `/healthz` until it answers (up to 5 minutes).
3. Base URL: `http://localhost:3000`. After login the app moves to `http://app.localhost:3000` and then `http://apple.localhost:3000`; both are in scope.

**NEVER fall back to a hosted environment** (twenty.com, app.twenty.com) for PR QA. If the stack cannot start, report every web flow BLOCKED with the last 50 lines of `${QA_LOG_DIR:-/tmp/qa-stack}/server.log`.

## Authentication

No secrets are needed. All seeded users share one public dev password: read `DEFAULT_PASSWORD` from `packages/twenty-e2e-testing/.env.example` at run time and never copy it into the report.

Login steps (multi-workspace mode):

1. Open the base URL. If "Continue with Email" is visible, click it.
2. The email field may be prefilled with the default user. Clear it and type the persona email from config.yaml, then Continue.
3. Enter the password, click "Sign in".
4. On "Choose a workspace", pick **Apple**. Wait until the URL no longer contains `verify`.

Use a separate browser session per persona so sessions do not leak. Personas: admin `jane.austen@apple.dev`, member `jony.ive@apple.dev`, guest `phil.schiler@apple.dev`, restricted `tim@apple.dev`.

## Flow Menu

Pick only the flows the diff touches, plus adjacent integration checks. Prefix every record, view or object you create with `qa-<RUN_ID>`.

### W1. Login and workspace picker
Trigger: auth, sign-in pages, workspace selection, session handling.
Steps: log in as the restricted persona, then as admin. Success: the app lands on a record index page, the left navigation shows workspace "Apple", no error toast. Negative: a wrong password shows an inline error and stays on the sign-in step.

### W2. Signup and onboarding (new_user)
Trigger: signup, workspace creation, onboarding steps, invite pages.
Steps: from the sign-in page, use a `qa+signup_<RUN_ID>@example.com` email, choose a password, create a workspace, fill the profile, skip optional sync/invite steps. Success: lands in the new empty workspace. Verification emails (if required) are printed in `worker.log` (the worker sends email; `EMAIL_DRIVER=LOGGER`); read the link from there. Google/Microsoft sync steps are BLOCKED by design; choose the skip option.

### W3. Record create, edit, delete with timeline
Trigger: record table, record creation, field inputs, mutations, timeline, soft delete.
Steps: on Companies (or the object the diff touches) create a record, set two fields, open the record, edit a field, then delete it. Success: the record appears in the table, values persist after reload, the record's Timeline shows the creation and update events (wait a few seconds for the worker), deleted records leave the table. Check the new `server.log`/`worker.log` lines for exceptions.

### W4. Views, filters, sorts, kanban
Trigger: view bar, filters, sorts, grouping, kanban, view persistence.
Steps: on Opportunities add a filter and a sort, save as a new view; create a kanban view grouped by stage and move a card. Success: counts match the filter, the view persists after reload, the card keeps its new column.

### W5. Record show page
Trigger: show page layout, field widgets, relations, tabs, notes/tasks.
Steps: open a seeded Person, edit an inline field, link a Company, add a Note. Success: values persist, the relation is visible on both records, the note appears in the Notes tab and timeline.

### W6. Search and command menu
Trigger: search, command menu, keyboard shortcuts, navigation.
Steps: open the command menu (Cmd/Ctrl+K), search a seeded company name, open it; run one command-menu action relevant to the diff. Success: the result appears and opens the right record.

### W7. Workflows
Trigger: workflow builder, triggers, actions, runs.
Steps: as admin create a workflow with a manual trigger and a "Create Record" action, activate it, run it. Success: a run appears with a completed status and the record exists. AI steps are BLOCKED (no AI keys locally).

### W8. Settings: data model and members
Trigger: settings pages, objects/fields metadata, members, roles, workspace settings.
Steps: as admin create a custom field on Companies (or a custom object if the diff touches objects) and confirm it shows in the table; open Members and Roles and confirm the seeded roles are listed. Success: the new field is usable in W3. Negative personas: as member, settings that require "update settings" (Data model edit, Members, Roles, APIs) are hidden or read-only.

### W9. API keys (UI side)
Trigger: Settings > Developers (API keys, webhooks, playground).
Steps: as admin open Settings > Developers > API Keys (`/settings/developers/apis/new`), create an API key named `qa-<RUN_ID>` with a role, and confirm the token is shown once and the key is listed. Never paste the token into evidence. Hand the API itself to qa-api.

### W10. Persona permission checks
Trigger: roles, permissions, object-level access, read-only states.
- Guest (Phil): can open records, but create, inline edit and delete controls are absent or disabled; an attempted edit is refused.
- Member (Jony): can create/edit records; cannot change the data model or members.
- Restricted (Tim): the Rockets object is not readable; Pet records cannot be updated.
- No admin panel (Scott, `scott.forstall@apple.dev`): Settings > Admin Panel is not available. Every other seeded user can open it, because it is a server-level permission, not a workspace role.

### W11. Feature-flagged UI
Trigger: code guarded by a `FeatureFlagKey`. As Jane (or any seeded user except Scott) open Settings > Admin Panel, enable the flag for the Apple workspace, reload, and test the guarded UI both on and off.

## Known Failure Modes

1. **Prefilled login email.** `SIGN_IN_PREFILLED=true` prefills `tim@apple.dev`; clear the field before typing another persona's email.
2. **Workspace subdomains.** After sign-in the app redirects to `app.localhost:3000` then `apple.localhost:3000`. Cookies are per subdomain, so do not hard-navigate back to `localhost:3000` mid-session.
3. **Timeline lag.** Timeline entries are written by the worker; wait 3-10 seconds and reload before failing a timeline check. If the worker is not running, there will be no entries at all: check `worker.log`.
4. **Cold first load.** The first page load after boot can take 10-20 seconds while metadata caches warm.
5. **Server `.env` mismatch.** The stack script refuses to overwrite a different `packages/twenty-server/.env` locally unless `QA_ALLOW_ENV_RESET=1`; report BLOCKED with that hint.
6. **Disabled integrations.** Billing, Gmail/Microsoft sync, SSO and AI chat are off in the local stack; report flows that need them as BLOCKED, not FAIL.
