---
name: qa
description: >-
  Diff-driven functional QA for Twenty CRM (web, API, CLI, website). Use when testing a PR or smoke testing the local stack. NOT for unit tests, lint or CI checks.
metadata:
  version: '1.0.0'
---

# QA Orchestrator

**SCOPE: This skill performs manual/functional QA only -- verifying that the application actually works by interacting with it as a real user would (browser, TUI, API calls). Do NOT run or report on CI checks, linting, ESLint, typecheck, unit tests, Playwright suites, or any static analysis. Those are handled by separate workflows.**

## Step 1: Load Configuration

Read `.factory/skills/qa/config.yaml` for environment URLs, personas, app definitions, integrations and cleanup.

For every affected interactive app (web, cli, website), invoke the `droid-control` skill before interacting with the app. Follow its routing tables:

- Load the target driver selected for the app (`agent-browser` for web and website, `tuistory` through `tctl` for the CLI).
- Use the Capture and Verify stages on every run.
- Load Compose only when both `video_evidence: true` and `droid_control.compose: true`.
- When `droid_control.compose` is false, never invoke Compose. Keep raw captures and text snapshots as evidence.

Treat `video_evidence` and `droid_control.compose` as runtime toggles. Read them on every run; do not cache values from an earlier run.

The API app (`qa-api`) is driven with `curl` and does not need droid-control, except for the one browser step that mints an API key.

## Step 2: Determine Target Environment

Use `default_target` from config (`local`) unless the user names another environment. Respect every `restrictions` entry.

This fork has **no preview deployments** (upstream's preview workflow dispatches to a repository this fork cannot reach). PR QA therefore always runs against a stack built from the checked-out branch:

- `local`: server on `http://localhost:3000` serving the built front; workspace pages on `*.localhost:3000` subdomains. Start it with `.factory/skills/qa/scripts/start-local-stack.sh` (the app sub-skills explain how).
- `local-dev`: a developer's own `yarn start` (front on 3001, API on 3000). Use it only when it is already running and the user asks for it.
- `website-local`: `next dev` for the marketing site on `http://localhost:3002`.

Never fall back to a hosted environment (twenty.com, app.twenty.com, api.twenty.com) to test a branch. If the local stack cannot start, report the affected flows as BLOCKED.

## Step 3: Analyze Git Diff

Determine the diff base: `origin/main` unless the caller names one (CI passes it in the prompt). Run `git fetch origin main --depth=200` if the ref is missing, then `git diff --name-only <base>...HEAD`.

Map changed files to apps with the `path_patterns` in config.yaml. A file may map to several apps (`packages/twenty-shared/**` affects both `web` and `api`).

Files that don't match ANY app's path_patterns (e.g., `.factory/**`, `.github/**`, `.claude/**`, `packages/twenty-docs/**`, root `package.json`/`yarn.lock`, translation catalogs only) are NOT associated with any app. Do NOT run app test flows for them.

For each affected app:

- Run ONLY that app's relevant flows from its sub-skill
- Generate ADDITIONAL targeted tests based on the specific changes in the diff

For apps NOT affected by the diff:

- Do NOT load or run their sub-skill. Do NOT run their flows. Do NOT run their pre-flight checks. They are completely out of scope.
- Do NOT test the CLI if only front files changed. Do NOT test the website if only server files changed. The diff determines scope, period.

If NO app is affected by the diff (docs-only, CI-only, skill-only or config-only changes), report INCONCLUSIVE: "No app code changed -- QA not applicable for this diff." Do NOT run any app flows and do NOT start the stack.

## Step 4: Pre-flight Checks (affected apps only)

- `web` or `api` affected: the local stack answers `GET http://localhost:3000/healthz` with 200 (start it if it is not running), and Postgres and Redis are reachable.
- `cli` affected: `packages/twenty-cli/dist/cli.cjs` exists after `npx nx build twenty-cli`.
- `website` affected: `http://localhost:3002/` answers.
- Any interactive app affected: `droid-control@factory-plugins` is active (`droid plugin list --scope project`).
- Only when `droid_control.compose: true`: the Compose prerequisites listed by the droid-control skill. When Compose is on, let the droid-control Compose stage resolve its own plugin root; if its `remotion/node_modules` is missing, install from its lockfile in that `remotion` directory before rendering. Never install Remotion dependencies when Compose is off.

**Branch code only.** The web, API and CLI sub-skills test the stack started from this checkout (Strategy 2: local dev server). There is no preview URL to wait for.

If a pre-flight check fails for an affected app, report its flows as BLOCKED with the exact error and remediation steps, then continue with the other affected apps.

## Step 5: Execute Diff-Relevant Flows Only

For each affected app, read `.factory/skills/qa-<app>/SKILL.md` (`qa-web`, `qa-api`, `qa-cli`, `qa-website`).

The sub-skill contains a MENU of available flows. You must:

1. Read the diff carefully and identify which flows are relevant to the change.
2. Run those flows PLUS adjacent flows that verify the change integrates correctly (e.g., a new record field also shows in the table view, the show page and search).
3. Do NOT run unrelated flows.
4. If no existing flow covers the change, write a NEW ad-hoc test that directly verifies the changed behavior.
5. Use the personas from config.yaml. When the diff touches permissions, roles, settings or record mutations, include at least one negative persona check (a Guest cannot edit, a Member cannot edit workspace settings such as the data model or members, the Restricted user cannot see Rockets).
6. Do NOT run unit tests, lint, typecheck, Playwright or any automated suite.

## Step 6: Evidence Capture

After each significant test step, capture evidence. Use **text snapshots as primary evidence**; they render inline in the PR comment.

Generate a run ID once (`RUN_ID=${GITHUB_RUN_ID:-local-$(date +%s)}`) and keep all files under `./qa-results/$RUN_ID/`.

For the CLI (tuistory):

- Use the `droid-control` terminal route and its `tctl` wrapper. Never launch raw `tuistory` directly.
- Use a unique, run-scoped session name as droid-control requires so concurrent QA jobs cannot collide.
- Capture terminal state as text through the routed driver and embed it as a labeled fenced code block.
- When `video_evidence: true`, let droid-control Capture record a `.cast` alongside snapshots. A raw `.cast` is a downloadable artifact, not an inline video; Compose must be on to render an uploadable MP4.
- Each snapshot MUST show something DIFFERENT. Wait for the UI to change before capturing again.

For web and website (agent-browser):

- Use the `droid-control` web route; let its agent-browser atom own browser mechanics and its Capture atom own the recording lifecycle.
- Capture the page's accessibility tree as text evidence, trimmed to the relevant region.
- Save screenshots to `./qa-results/$RUN_ID/` for the artifact upload.
- When `video_evidence` is false (or an upload fails): do NOT embed `![image](url)` markdown in the report; mention the filename and note it is in the downloadable artifacts.

For the API (curl):

- Embed the request line and a trimmed response (status, relevant JSON fields) as fenced code blocks. Never include the `Authorization` header value or any token.

Server and worker logs (emails sent with `EMAIL_DRIVER=LOGGER` land in `worker.log`): the stack script writes `server.log` and `worker.log` under `${QA_LOG_DIR:-/tmp/qa-stack}`. Record their line counts before testing and, after each write flow, scan only the new lines for stack traces, `QueryFailedError`, `error` and `exception`. A new backend exception caused by a flow fails that flow even when the UI looked fine.

**Video evidence (only when `video_evidence: true`):**

1. Follow the droid-control Capture atom for recording start, interactions, recording stop and raw-output verification. Record exactly one video per flow.
2. If `droid_control.compose` is false, keep the driver's raw output (WebM for browser flows, cast for terminal flows). Upload a raw recording only when it is a verified playable video; keep `.cast` files in artifacts.
3. If `droid_control.compose` is true, hand the raw recording to the droid-control Compose atom and render `./qa-results/$RUN_ID/<flow-slug>.mp4` with a `single` layout and the literal `"preset": "factory"`. Do not use any other preset. Trim dead time, add a concise title card, keep it at 60 seconds or less, and run the Compose finalization checks.
4. Verify the evidence file exists and is non-empty. If capture or Compose fails, retry once, then fall back to text evidence and keep any raw capture in artifacts.
5. Upload to GitHub's user-attachments endpoint (undocumented; trust the live response):

   ```bash
   REPO_ID="${REPO_ID:-$(gh api "repos/$GITHUB_REPOSITORY" --jq .id)}"
   curl -sS --fail-with-body --request POST \
     --header "Authorization: Bearer $QA_EVIDENCE_TOKEN" \
     --header "Content-Type: application/octet-stream" \
     --header "Accept: application/json" \
     --header "X-GitHub-Api-Version: 2022-11-28" \
     "https://uploads.github.com/user-attachments/assets?name=<evidence-file>&content_type=<url-encoded-content-type>&repository_id=$REPO_ID" \
     --data-binary "@./qa-results/$RUN_ID/<evidence-file>" \
   | jq -e '.url'
   ```

   `QA_EVIDENCE_TOKEN` must be a classic PAT with `repo` scope. A 404 means an installation token was used; 403 `Resource not accessible by personal access token` means a fine-grained PAT; 403 `Resource protected by organization SAML enforcement` means the PAT needs SSO authorization. Never upload a `.cast` as video.
6. Put each returned video URL alone on its own line under the flow's label (never wrapped in `![]()`); screenshots use `![name](asset-url)`. Never embed a link that did not come back from the upload response. If an upload fails, use the text-first rules above.

Evidence quality rules:

- Focus on the relevant content and label each snapshot: what it shows and why it matters.
- NEVER embed broken image links. The workflow uploads `./qa-results/` as a downloadable artifact.
- Never put passwords, API keys, session cookies or tokens in evidence or the report.

## Step 7: Test Quality Gate

1. CHANGE-SPECIFIC FIRST. At least half of the tests verify the new or changed behavior itself.
2. INTEGRATION TESTS ARE VALID. Checks that the change integrates with existing features (table view, show page, search, timeline, command menu) are not smoke tests.
3. NO UNRELATED FLOWS.
4. NO AUTOMATED TEST SUITES. No jest, vitest, Playwright, `nx test` or CI-style checks.
5. NEGATIVE TESTS. Include at least one test of error handling, a boundary, or a persona that must be refused.
6. INTERACTIVE TESTING. Interact with the app as a real user would.
7. INCONCLUSIVE IF UNSURE. If you cannot articulate what the PR changes, mark INCONCLUSIVE rather than PASS.

## Step 8: Handle Failures

**Never silently skip a flow. If a flow cannot complete, report it as BLOCKED with what was tried and how the user can fix it.** Then continue with the next flow; never abort the whole run for one failure.

Flows that need a disabled integration (Stripe billing, Gmail/Microsoft sync, AI providers, SSO) are BLOCKED with the reason "integration disabled in the local stack", per `integrations` in config.yaml.

## Step 9: Generate Report

Write `./qa-results/report.md` following `.factory/skills/qa/REPORT-TEMPLATE.md`:

- Start with `## QA Report` followed by the results table.
- Result column uses emojis: :white_check_mark: PASS, :x: FAIL, :no_entry: BLOCKED, :warning: FLAKY, :grey_question: INCONCLUSIVE.
- Keep it concise: the table, a short "Action Required" section if needed, and one collapsed `<details>` block with all evidence.
- Do NOT include a behavioral change summary, blocked-flow prose, metadata tables or restatements of the diff.
- Do NOT report setup steps (install, build, stack startup, login) as test rows unless the diff changes them.
- TUI and API evidence: labeled fenced code blocks. Web evidence: accessibility tree text plus screenshot filenames in the artifacts.
- With `video_evidence: true`: bare user-attachments URLs on their own lines for videos, `![name](asset-url)` for screenshots; for failed uploads use the text-first rules.

## Step 10: Suggest Skill Updates (Failure Learning)

After the report, check whether any BLOCKED or FAIL result revealed a **testing environment insight** that would help future runs (not a bad selector or an expected change from the PR).

Good: "The workspace picker only appears when IS_MULTIWORKSPACE_ENABLED=true", "The worker needs 20s after boot before timeline entries appear", "agent-browser must open app.localhost:3000, not localhost:3000, after login".
Bad: "Selector X doesn't exist" (fix the skill directly), "Button text changed" (expected from the diff).

When there is at least one genuinely new insight not already in the sub-skill's Known Failure Modes, append:

## Suggested Skill Updates (N issues found)

| #   | Severity        | File     | Issue               | Fix Prompt                                                                           |
| --- | --------------- | -------- | ------------------- | ------------------------------------------------------------------------------------ |
| 1   | <emoji> <level> | `<file>` | <short description> | <details><summary>Copy</summary><br>`<full droid prompt to fix the issue>`</details> |

Severity: `🔴 Breaking` (fails every run), `🟡 Degraded` (intermittent or suboptimal), `🔵 Info` (new knowledge). Each Fix Prompt is a self-contained instruction Droid can execute when pasted, naming the target file and the Known Failure Modes section. Omit the section when there is nothing new.

`failure_learning` in config.yaml decides delivery:

- `suggest_in_report`: include the table in the report only. Do NOT write `skill-updates.json`.
- `auto_commit` or `open_pr`: also write `qa-results/skill-updates.json` (`[{ "file", "section", "action": "append|replace", "content" }]`). The workflow then needs a step that applies it; add one before switching modes.

## Cleanup

Per `cleanup` in config.yaml: CI starts from a freshly seeded database. Locally, tell the user to run `npx nx database:reset twenty-server` after the run (or run it before testing when they agree), and stop any background jobs you started.
