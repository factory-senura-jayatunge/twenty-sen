---
name: qa-website
description: >-
  Browser QA for the twenty.com marketing site (packages/twenty-website, Next.js) on next dev port 3002 via droid-control. Use when website code changes. NOT for the CRM app.
metadata:
  version: '1.0.0'
---

# QA: Marketing website (twenty-website)

Use the `droid-control` skill for every browser interaction: its web route (agent-browser) plus Capture and Verify. Load Compose only when both `video_evidence` and `droid_control.compose` are true in `.factory/skills/qa/config.yaml`.

## Testing Target

Test the branch's own build, never twenty.com:

1. `npx nx run-many -t build -p twenty-shared twenty-ui` (the site imports both).
2. Start `npx nx run twenty-website:dev` as a background job (Next.js dev server on port 3002).
3. Poll `http://localhost:3002/` until it returns 200; allow up to 3 minutes, the first compile is slow. Each page also compiles on first visit.

If it never comes up, report every website flow BLOCKED with the dev server output.

## Configuration

No credentials are needed. All website env vars (`packages/twenty-website/.env.example`) are unset locally, which means:
- Partner, client-brief and affiliate forms have no webhook: submitting must fail gracefully, never post to production.
- Stripe enterprise checkout is not configured: checkout flows are BLOCKED.
- The apps marketplace reads the public catalog from `https://api.twenty.com` by default (read-only). If that request fails, the page should still render.

Never submit a form or checkout against a production webhook or live Stripe key.

## Flow Menu

Prefer the pages the diff touches; check one adjacent page for shared layout changes.

### S1. Home and navigation
`/`: hero renders, header navigation and footer links work, no console errors. Follow the header links to Product, Pricing and Customers.

### S2. Localized routing
`/fr` and `/fr/pricing` render in French; `/en/pricing` redirects (301) to `/pricing`; an unknown path such as `/qa-missing-page` returns the 404 page. Use these when routing, i18n or `src/locales/**` change.

### S3. Pricing and compare pricing
`/pricing`: plan cards, monthly/yearly toggle, CTAs; a comparison page such as `/compare-pricing/hubspot` renders. Enterprise checkout CTAs are BLOCKED (no Stripe config); verify they show an error state or redirect without crashing.

### S4. Content pages
`/product`, `/why-twenty`, `/customers` (and a case study), `/releases`, `/partners`, `/apps`, `/support`, `/organization/activate`, `/privacy-policy`, `/terms`: page renders with its main heading, images load, no hydration error overlay.

### S5. Forms (negative)
Client brief (`/partners/brief`) and the partner and affiliate application forms linked from `/partners` (they post to `/api/partner-application`, `/api/client-brief`, `/api/affiliate-application`): fill required fields with `qa-<RUN_ID>` values and submit. Success: client-side validation works for empty fields; a submit without a configured webhook shows an error message, not a crash. Never configure a real webhook URL for QA.

### S6. SEO and machine-readable routes
`/sitemap.xml` and `/robots.txt` return 200 and point at `https://twenty.com` (the default origin while `NEXT_PUBLIC_WEBSITE_URL` is unset); `/.well-known/api-catalog` responds.

### S7. Responsive layout
For layout or component changes, repeat the touched page at a mobile viewport (390x844): navigation collapses into a menu and content does not overflow.

## Known Failure Modes

1. **Dev compile latency.** Each route compiles on first hit in `next dev`; wait for the page before asserting.
2. **Workerd-only bugs.** `next dev` does not run the Cloudflare/OpenNext adapter. Routing bugs that only appear in the Worker build are covered by `ci-website.yaml`'s smoke test, not this skill.
3. **External catalog.** `/apps` depends on api.twenty.com; a network failure there is environmental, report FLAKY rather than FAIL if the rest of the page renders.
4. **Locale cookies.** A locale picked on one page can persist; use a fresh browser session for S2.
