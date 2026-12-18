---
name: qa-cli
description: >-
  Terminal QA for the twenty CLI (packages/twenty-cli) through droid-control and tctl against the local stack. Use when CLI or SDK code changes. NOT for web UI checks.
metadata:
  version: '1.0.0'
---

# QA: twenty CLI

Use the `droid-control` skill for all terminal interactions: route the target through its tuistory backend and `tctl` wrapper, plus Capture and Verify. Load Compose only when both `video_evidence` and `droid_control.compose` are true in `.factory/skills/qa/config.yaml`. Do not call tuistory directly. Running `vitest` or `nx test` is not QA.

## Build and launch

1. Build from the checkout: `npx nx build twenty-cli` (it builds `twenty-shared` and other dependencies first). The executable is `node packages/twenty-cli/dist/cli.cjs`; below it is written `twenty`.
2. Isolate saved connections so QA never touches the user's `~/.twenty/config.json`: launch every session with `HOME=$(mktemp -d)`.
3. In CI, prefix the launch with `env -u CI` so the CLI renders as in an interactive terminal, and use a unique run-scoped droid-control session name with `--cols 110 --rows 36`.
4. If the build fails, report every CLI flow BLOCKED with the first error lines.

## Authentication

Offline flows need nothing. Workspace flows use the local stack (`http://localhost:3000`; start it as described in `.factory/skills/qa/scripts/start-local-stack.sh`) and an API key minted per run in the browser (Settings > Developers > API Keys, signed in as admin `jane.austen@apple.dev` with `DEFAULT_PASSWORD` from `packages/twenty-e2e-testing/.env.example`). Store the key at `/tmp/qa-<RUN_ID>/api-key` (mode 600), never in `qa-results/`.

Pass credentials through the environment the CLI documents, never on the visible command line:
- `TWENTY_API_URL=http://localhost:3000` and `TWENTY_API_KEY` set from that file (both required, not saved), or
- `twenty auth login --with-token --url http://localhost:3000 --name qa` with the key on standard input.

## Flow Menu

### C1. Startup, help and version
Trigger: any CLI change. Run `twenty --help`, `twenty --version`, `twenty commands`. Success: help lists the command groups (auth, remote, doctor, open, metadata, data, api, app, local), version matches `packages/twenty-cli/package.json`, exit code 0. A new or renamed command from the diff must appear in help and in `twenty commands --json`.

### C2. Doctor
Trigger: `src/doctor/**`, config, network. `twenty doctor --offline` passes its local checks; with the stack running and credentials set, `twenty doctor` reports the server reachable.

### C3. Auth and remotes
Trigger: `src/commands/auth/**`, `src/commands/remote/**`, `src/oauth/**`, `src/config/**`. Log in with `--with-token`, then `twenty auth status`, `twenty remote list`, rename and remove the remote. Success: status shows the localhost remote; config lives only in the temporary HOME. Negative: a bad token is rejected with a clear message and a non-zero exit code, and nothing is saved. Browser OAuth login needs a human; mark it BLOCKED in CI.

### C4. Metadata and records
Trigger: `src/commands/metadata/**`, `src/commands/data/**`, `src/output/**`. `twenty metadata object list`, `twenty data list companies --limit 5`, the same with `--json`. Success: human output is a readable table; `--json` prints exactly one JSON document with `"ok": true`. Negative: an unknown object gives `"ok": false` with an error `code` and a non-zero exit.

### C5. Raw API requests
Trigger: `src/commands/api/**`. `twenty api rest '/rest/companies?limit=5'` returns the same data as C4; `twenty api graphql --query '{ companies(first: 2) { edges { node { name } } } }'` returns data; with `--json` REST includes `status` 200. A REST write needs an explicit `--method`.

### C6. App scaffolding
Trigger: `src/commands/app/**`, `app-template/**`, `packages/twenty-sdk/**`, `packages/create-twenty-app/**`. In a temp dir: `twenty app init qa-app`, then `yarn install` and `twenty app build`. Success: project files are written and the build succeeds. `app apply`/`app dev` need the stack and an API key; run them only when the diff touches them.

### C7. Interactive behavior and cancellation
Trigger: prompts, spinners, watch modes, signal handling. Start a long-running command (`twenty app dev` or `twenty local logs` if relevant), press Ctrl+C, and confirm it exits cleanly with the documented message and no stack trace.

`twenty local ...` needs Docker; report BLOCKED in CI unless Docker is available and the diff touches `src/commands/local/**`.

## Known Failure Modes

1. **Node version.** The repo targets Node 26 (`.nvmrc`); the CLI needs at least 24.5. An older Node fails at startup with a syntax or engine error; report BLOCKED.
2. **Stale twenty-shared build.** After switching branches run `npx nx build twenty-shared --skip-nx-cache` before trusting a failure.
3. **CI rendering.** Without `env -u CI` the CLI may switch to non-interactive output and snapshots will not match what a user sees.
4. **Env and remote precedence.** `--remote` overrides `TWENTY_REMOTE`, which cannot be combined with `TWENTY_API_URL`/`TWENTY_API_KEY`; mixing them is a usage error, not a bug.
