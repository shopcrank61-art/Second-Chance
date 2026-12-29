# Second Chance voice Worker

The server half of the voice ladder in `../VOICE-PLAN.md`. One small
Cloudflare Worker, three endpoints, no user data at rest, no keys in the
repo or the APK.

| Rung | What it is | This Worker's job |
| --- | --- | --- |
| 1, default | On-device natural voice (Supertonic) + cloud brain | `POST /coach/turn` streams Workers AI replies |
| 2, optional pool | Gemini Live realtime speech-to-speech | `POST /voice/session` mints budget-capped ephemeral tokens |
| 3, floor | Local rule-based coach, fully offline | Nothing. The app never needs this Worker to work |

Realtime ships **off**: `REALTIME_ENABLED = "false"` and
`GEMINI_MONTHLY_CAP_USD = "0"` in `wrangler.toml`. The app works fully in
that state. Turning rung 2 on is a deliberate, separate decision (see
"Enabling Gemini Live" below).

## Endpoints

### `GET /health`

Monitoring state, no user data: coach models, whether realtime is enabled,
the monthly cap, month-to-date reserved spend (when KV is bound), and
`realtime_ready`.

### `POST /coach/turn`

Request JSON:

```json
{
  "install_id": "anonymous-per-install-id",
  "transcript": "Rough day. Cravings are loud tonight.",
  "persona": {
    "companion_name": "Michelle",
    "call_user": "Big Daddy",
    "traits": ["direct", "sassy", "warm"],
    "speaking_style": "short sentences, contractions",
    "story": "",
    "sober_days": 42,
    "mood": "tired",
    "my_why": "my daughter",
    "my_triggers": "payday, arguments",
    "what_helps": "a walk, calling Mike"
  },
  "recent_turns": [
    { "role": "user", "text": "..." },
    { "role": "assistant", "text": "..." }
  ]
}
```

`install_id` may also arrive as the `X-Install-Id` header. Only the persona
fields above are read; anything else in the packet is ignored. Journal
content is never part of the packet.

Response is Server-Sent Events by default:

```
event: meta
data: {"model":"@cf/google/gemma-4-26b-a4b-it","crisis":false}

event: delta
data: {"text":"Rough days are"}

event: sentence
data: {"text":"Rough days are the ones that count double."}

event: done
data: {"done":true,"truncated":false}
```

The app should speak each `sentence` event as it arrives (that is what makes
the reply feel immediate) and use `delta` events only for the on-screen
transcript. Send `"stream": false` in the request to get one JSON reply
(`{ text, sentences, model, crisis }`) instead, which is handy for tests.

Failure and step-down contract:

- Crisis or medical danger words in the transcript (overdose, severe
  withdrawal) short-circuit before any model call and return the 988 or 911
  reply (`crisis: true`, `kind: "crisis"` or `"medical"`, `resources: { lifeline: "988",
  emergency: "911" }`). The app's local crisis check still runs first and
  never depends on this Worker; this is a second net.
- Workers AI quota exhaustion (or any model failure, or an empty reply,
  after the fallback model also fails) returns HTTP 503 `{ "error": "quota_exhausted",
  "step_down": true }`. The app switches to the local coach with the same
  voice. No paywall, no dead button.
- Per-install rate limit hit returns HTTP 429 with `step_down: true` and
  `retry_after_seconds`. Same step-down behavior.
- A mid-stream failure sends an SSE `error` event with `step_down: true`;
  sentences already spoken stay valid.

Guardrails: output capped at `MAX_OUTPUT_TOKENS` (180) and
`MAX_OUTPUT_CHARS` (1200) so replies stay speakable; transcript, persona,
and history inputs are length-capped; per-install soft rate limit
(`RATE_LIMIT_COACH_PER_HOUR`, default 60) is best-effort per Worker isolate
and exists so one install cannot drain the shared free pool.

### `POST /voice/session`

Ask for a Gemini Live session. Request JSON: `install_id`, `persona` (same
packet as above), optional `gemini_voice` (must be a Gemini prebuilt voice
name, otherwise the configured default is used).

When realtime is disabled, the cap is $0, the secret is missing, the budget
store is not bound, the monthly budget is spent, or the install is rate
limited, the response is HTTP 200:

```json
{ "use_standard_voice": true, "reason": "realtime_disabled" }
```

The app treats that as "stay on rung 1", never as an error.

When every gate passes, the Worker first reserves
`GEMINI_SESSION_ESTIMATE_USD` (default $0.15) against the monthly cap in KV,
then mints a single-use Gemini ephemeral token locked to the configured
Live model, the persona system instruction, audio-only output, the chosen
voice, and **no tools** (no search, no code execution). Response:

```json
{
  "use_standard_voice": false,
  "token": "auth_tokens/...",
  "model": "models/gemini-live-1",
  "voice": "Kore",
  "expire_time": "...",
  "new_session_expire_time": "...",
  "ws_url": "wss://generativelanguage.googleapis.com/ws/google.ai.generativelanguage.v1alpha.GenerativeService.BidiGenerateContentConstrained?access_token=..."
}
```

The phone connects directly to Google with that token; audio never hops
through this Worker. The real Gemini key never leaves the Worker secret.

## Privacy

- Conversation text, persona details, and names are **never logged**. Logs
  carry event names, status codes, model names, and reason codes only.
- Nothing is stored at rest except the monthly realtime spend counter in KV
  (a dollar figure keyed by month, no user data), and it expires on its own.
- Only the current transcript, the compact persona packet, and recent turns
  leave the phone, and only when the user uses the cloud brain. The app's
  fully-offline toggle bypasses this Worker entirely.
- Gemini realtime must run on a billing-linked Google project. On the free
  tier Google may use submitted content to improve its products and says
  not to submit sensitive information; sobriety conversations are exactly
  that. See `../VOICE-PLAN.md`.

## Free tier notes (checked 2026-12-28, re-verify before public launch)

- Workers AI: 10,000 Neurons/day free on the Workers Free plan, resetting
  00:00 UTC. Going over fails with an error until reset; it does not create
  a bill. The coach instructions are about 400 tokens longer than the ones
  `../VOICE-PLAN.md` was estimated with, so expect roughly 14 Neurons a turn
  on Gemma 4 26B (about 700 coach turns/day) or 9 on Llama 3.1 8B fast (about
  1,090/day), across all users. An estimate, to confirm on the dashboard.
  Past that, users step down to the local coach until the reset.
- Workers platform free plan: 100,000 requests/day. This Worker only
  handles text turns and token mints, so it fits easily. Audio is never
  proxied through it.
- First paid step, only if Lee chooses it: Workers Paid ($5/month) bills
  Neuron overage at $0.011 per 1,000 Neurons, roughly $0.08 per 1,000 extra
  coach turns at Llama 8B rates.
- Gemini Live is not free in any production sense: the free tier is a demo
  quota (about 20 requests/day) with the privacy catch above. Paid audio
  runs roughly $0.12 per 10-minute conversation, which is why rung 2 sits
  behind a hard monthly cap the Worker enforces before minting.

## Deploy

Prerequisites: Node.js, a Cloudflare account, and Wrangler
(`npm install -g wrangler`, or use `npx wrangler ...` below).

```bash
cd worker
node --check src/index.js
npx wrangler login
npx wrangler deploy
curl https://second-chance-voice.<your-subdomain>.workers.dev/health
```

No secret is needed for rung 1: the Workers AI binding (`[ai]` in
`wrangler.toml`) is the whole setup. Point the app at the deployed URL.

Local development:

```bash
npx wrangler dev
curl -X POST http://localhost:8787/coach/turn \
  -H 'Content-Type: application/json' \
  -d '{"install_id":"dev-1","transcript":"Hey, rough day.","persona":{"companion_name":"Michelle","call_user":"Big Daddy"},"recent_turns":[]}'
curl -X POST http://localhost:8787/voice/session \
  -H 'Content-Type: application/json' -d '{"install_id":"dev-1"}'
# -> {"use_standard_voice":true,"reason":"realtime_disabled"}
```

Note: `wrangler dev` runs Workers AI against the real account allocation
(remote inference), so local coach turns count toward the daily Neurons.

## Enabling Gemini Live (rung 2), when Lee decides

All five steps, in order. Until every one is done, `/voice/session` keeps
returning `use_standard_voice: true`.

1. Create a Google AI Studio / Gemini API project under an account Lee
   controls, **with billing linked** (privacy, see above), and set a Google
   Cloud budget alert as a backstop.
2. Store the key as a Worker secret. It is typed at the prompt, never
   pasted into chat, code, or this repo:

   ```bash
   npx wrangler secret put GEMINI_API_KEY
   ```

   For local dev only, put it in a `.dev.vars` file in this folder
   (`GEMINI_API_KEY=...`); `.gitignore` already excludes it.
3. Create the budget KV namespace and bind it in `wrangler.toml`
   (uncomment the `[[kv_namespaces]]` block and paste the id):

   ```bash
   npx wrangler kv namespace create BUDGET_KV
   ```

   Without this binding the Worker refuses to mint, so the cap is always
   enforceable.
4. Set the monthly ceiling and flip the switch in `wrangler.toml`, e.g.
   `GEMINI_MONTHLY_CAP_USD = "25"` and `REALTIME_ENABLED = "true"`. Confirm
   `GEMINI_LIVE_MODEL` names a current Live model on the project.
5. `npx wrangler deploy`, then check `GET /health` shows
   `realtime_ready: true`.

To turn rung 2 off again, set `REALTIME_ENABLED = "false"` (or the cap to
`"0"`) and redeploy. Users step down to standard voice automatically.

## Files

- `wrangler.toml` - Worker config: AI binding, model names, budget gates,
  rate limits, optional KV binding (commented).
- `src/index.js` - the whole Worker. No dependencies.
- `test/` - run with `npm test`, no dependencies. The danger phrases in
  `../shared/safety_phrases.json` are checked here and in the app's tests, so
  both sides agree.
- `package.json` - marks the code as ES modules; `npm run check` syntax
  checks, `npm run dev` / `npm run deploy` wrap Wrangler.
