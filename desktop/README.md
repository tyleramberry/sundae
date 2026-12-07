# Sundae for macOS

Native SwiftUI desktop client for Sundae. It's a thin client over the same
Next.js API the web app uses — the planning engine, KPI math, and calendar
writes all stay server-side — with native screens for the dashboard (weekly
score, role rings, 6-week trends, drag-to-reorder), daily follow-ups, and the
full weekly session (role setup, priority, chat, propose, revise, confirm).
Billing opens in the browser.

Requires macOS 14+ and Swift 6 (Command Line Tools are enough; no Xcode
project).

## Build and run

```sh
cd desktop
./scripts/build-app.sh --open     # release build → build/Sundae.app, signed ad-hoc
swift run Sundae                  # debug build straight from the package
swift test                        # SundaeCore tests
```

The app talks to `https://app.sundaeplanner.com` by default. Point it at a
local `next dev` from **Settings → Server** or with
`SUNDAE_SERVER_URL=http://localhost:3000 swift run Sundae`.

To distribute, sign with a Developer ID (`SUNDAE_SIGN_IDENTITY="Developer ID
Application: …" ./scripts/build-app.sh`) and notarize.

## How sign-in works

1. The app mints a one-time AES-256-GCM key and opens
   `/auth/native/start?key=…` in an ephemeral `ASWebAuthenticationSession`.
2. The server keeps the key in a short-lived cookie and runs the normal Google
   sign-in, so `/auth/callback` still stores the user's calendar tokens.
3. `/auth/native/complete` seals the Supabase session with that key and
   redirects to `sundae://auth-callback?payload=…`; the app opens it with
   CryptoKit and stores it in the Keychain.
4. API calls send `Authorization: Bearer <access token>`
   (`src/lib/supabase/server.ts` accepts it alongside cookies). The app
   refreshes the token against Supabase Auth before it expires.

The browser session is ephemeral so the app is the only holder of that
session's refresh token.

## Layout

- `Sources/SundaeCore` — API client, session refresh, Keychain, models, and
  the pure planning helpers (draft blocks, plan merge, conflict lines) ported
  from `weekly-session/page.tsx`. Unit-tested.
- `Sources/Sundae` — the SwiftUI app.
- `scripts/mock-server.py` — canned API for UI work without Supabase/Google/
  Anthropic. Debug builds accept `SUNDAE_DEBUG_SESSION` (in-memory session)
  and `SUNDAE_SNAPSHOT_DIR` (render every screen to PNGs, then quit); see the
  script header for the exact invocation.
