# Second Chance conversational voice plan

Date: 2026-12-28. Status: research and design only. No code pushed, no accounts created, no keys handled.

## What Lee asked for

Lee tested the Android build on 2026-12-28 and said the coach sounds robotic and is not what he wanted. He wants talking with the companion to feel like talking with Michelle: natural female voice option, real back-and-forth, personality, and the companion calling the user by their chosen name (for Lee, "Big Daddy"; for each user, whatever name they set in Design Your Person).

Hard constraints that do not move:

- Totally free for the user, forever. No paywall, no ads gate, no "premium voice" upsell.
- No API key ships in the APK. Anything secret lives server-side.
- Private journal, mood, streak, and coach data stay separate from the social layer.
- Crisis routing stays local and instant (988), never dependent on a network call.
- The companion is a peer sober coach, not a therapist, sponsor, or medical professional.

## The honest headline

There is no free tier anywhere that gives unlimited, production, realtime speech-to-speech voice for a public app. Every realtime voice API is either paid per minute with no free quota (OpenAI), or free only as a tiny demo quota with a privacy catch (Gemini). Anyone who promises "free realtime voice AI forever" for a public app is hiding a bill or a quota.

So the plan is a ladder, not a single provider:

1. **Default voice (always free, unlimited, offline-capable):** natural neural voice on the phone itself (Kokoro or Piper), fed by a real LLM brain through a Cloudflare Worker on free tiers. This is the workhorse. It sounds like a person, answers in character, uses the user's chosen name, and never runs out.
2. **Realtime voice (best feel, capped pool):** Gemini Live speech-to-speech for true interruption, laughter, and natural turn-taking, when quota/budget allows. When the pool is empty, the app quietly steps down to rung 1. The user never sees a paywall, only a slightly less fluid conversation.
3. **Floor (never fails):** today's local rule-based coach plus on-device voice. Works offline, works when every quota is exhausted, works in a crisis with no signal.

The user experience promise stays "free forever" because rung 1 and rung 3 are genuinely free at any scale, and rung 2 is a bonus layer Lee can fund, pause, or grow without breaking the promise.

## What the research found (checked 2026-12-28)

### Gemini Live (Google)

- Current models: Gemini Live 1 (`gemini-live-1`, released 2026-12-16) and Gemini Live Duplex 1 (listens while speaking). Audio in 16 kHz PCM, audio out 24 kHz, over a stateful WebSocket. Sources: dvnc.dev Gemini 4 Live guide checked 2026-12-02; wideedition.com Gemini Live 1 cost guide checked 2026-12-17; datastudios.org pricing post checked 2026-12-17.
- Paid price: audio input $3.00 per 1M tokens (about $0.005/min), audio output $12.00 per 1M tokens (about $0.018/min). A realistic 10-minute call where the model speaks 4 minutes costs about $0.12. Duplex 1 is $0.09/min of session time whether anyone talks or not, so it is the wrong default for a free app.
- Free tier: Live 1 allows 5 requests/min, 65,000 tokens/min, **20 requests/day**, 5 concurrent sessions. That is a demo quota, not production. One busy evening with a handful of users exhausts it.
- Privacy catch, decisive for this app: on the unpaid/free tier, Google uses submitted content and generated responses to improve its products, human reviewers may read inputs and outputs, and Google's terms say do not submit sensitive, confidential, or personal information to unpaid services. Paid services (a Cloud project with an active billing account) are excluded from product-improvement use. Sobriety conversations are exactly the sensitive content the free tier tells you not to send. **Conclusion: Gemini Live free tier must not carry real user coach conversations.** It is fine for Lee's own testing with his own words. Production use needs a billing-linked project, at which point it costs roughly a cent a minute and needs a budget cap.
- Session limits: audio-only Live sessions end after about 15 minutes without context compression; the socket closes after about 120 seconds idle. The app must handle resumption and reconnect gracefully, which is normal engineering, not a blocker.
- Key safety: Google supports ephemeral tokens. A backend holding the real key mints a short-lived, single-use token; the phone connects directly to Google with that token on the `BidiGenerateContentConstrained` endpoint. The real key never reaches the phone, audio does not hop through our server (lower latency), and tokens can be locked to a model and session configuration. Important: lock model, system instruction, and tools in the token, or a tampered client can change the persona or enable tools like code execution and billed search.

### OpenAI Realtime / GPT-Live

- No free quota for any audio model. `gpt-realtime-2.1` audio is $32 per 1M input tokens and $64 per 1M output tokens; the mini is $10/$20. A minute split evenly between user and model is about $0.048 flagship, about $0.015 mini, before conversation-history re-billing. GPT-Live is $0.05/min active. Sources: OpenAI pricing page crawled 2026-12-25; forasoft.com and micdrop.dev analyses re-checked Nov 2026.
- Verdict: excellent voices, wrong economics for a free-forever app as the default. Keep as a possible future paid-pool alternative only if Gemini quality disappoints. Do not build on it now.

### Cloudflare Workers AI (the free brain)

- 10,000 Neurons/day free on both Workers Free and Paid, resetting 00:00 UTC. On Workers Free, going over fails with an error until reset, it does not create a bill. Workers Paid is $5/month and bills overage at $0.011 per 1,000 Neurons. Source: Cloudflare Workers AI pricing docs, updated 2026-12-23.
- Text models suitable for a coach brain, per 1M tokens in Neurons: `@cf/meta/llama-3.1-8b-instruct-fp8-fast` 4,119 in / 34,868 out; `@cf/google/gemma-4-26b-a4b-it` 9,091 in / 27,273 out; `@cf/openai/gpt-oss-20b` 18,182 in / 27,273 out.
- Worked estimate: a coach turn with about 800 input tokens (persona, chosen name, recent turns, streak context) and 120 output tokens on Llama 3.1 8B fast costs about 7.5 Neurons. The free 10,000 Neurons/day therefore covers roughly **1,300 coach turns a day** across all users. At 20 turns per conversation that is about 65 full conversations a day, free, before any fallback. Gemma 4 26B is about 10.5 Neurons/turn, roughly 950 turns/day, likely better conversation quality. These are estimates from published rates, to be confirmed against the dashboard in testing.
- Audio on Workers AI: Whisper transcription $0.0005/audio minute (41 to 47 Neurons/min), Deepgram Aura-1 TTS $0.015 per 1k characters (1,364 Neurons/1k chars), Aura-2 $0.030 per 1k characters. Aura voices are natural, but at 1,364 Neurons per 1,000 characters the free day covers only about 7,300 characters of Aura-1 speech, roughly 10 minutes of talking. Cloud TTS eats the free tier; on-device TTS does not. MeloTTS was deprecated 2026-11-20, do not build on it.
- Workers platform free limits: 100,000 Worker requests/day, 10 ms CPU per HTTP request on free. A token-minting and chat-proxy Worker fits easily; audio must not be proxied through the Worker on the free plan.
- Privacy: Cloudflare states it does not use Workers AI content to train models (per Cloudflare docs summaries checked Dec 2026). Still, send the minimum: transcript text and persona context, never journal entries unless the user explicitly brings them into the conversation.

### Groq (secondary free brain / transcription)

- Free plan as of 2026-12-23: chat models 10 requests/min, **100 requests/day**, 8,000 tokens/min, 200,000 tokens/day. Whisper: 100 requests/day, 2 hours of audio/day. Limits are per organization, shared by all users. Sources: Groq rate-limit docs via laozhang.ai, aiforgeguide.com, freellm.today, all checked 22 to 28 Dec 2026.
- Verdict: useful as an overflow brain for a few hundred turns a day and as backup transcription, too small to be the primary. Free limits were cut sharply in mid-December 2026, which is a warning against depending on any single free tier.

### On-device natural voices (the robotic fix)

- **Kokoro-82M:** open-weight neural TTS, Apache 2.0 license including commercial use, 54 voices in v1.0 across 8 languages, named female American voices such as `af_heart` and `af_bella`, British `bf_emma`. Runs on Android through ONNX Runtime / sherpa-onnx. Sources: aloudy.app Kokoro guide checked Dec 2026; ttsusecases.com on-device TTS guide read 2026-12-18.
- **Piper:** free offline neural TTS, GPL-3.0 engine, voices across 44 locales, medium voice models about 60 MB, low about 15 MB. Catch: each voice has its own dataset license and some popular voices are research-only; the project grants no blanket voice license. Every voice shipped must be license-checked individually. Sources: testedintelligence.com Piper review verified 2026-11-17; piper-kotlin and piper-tts-android projects.
- Verdict: Kokoro first for license cleanliness. Ship one bundled female voice and one male voice, offer more as optional in-app downloads so the APK stays lean. This single change kills the robot sound even with no network and no quota.
- **Update 2026-12-29:** replaced by Supertonic 3 (MIT code, OpenRAIL-M model). Measured on one computer with the packs the app downloads: Kokoro without its GPL word reader skipped words such as "that's", "what's", "minutes" and "988" and needed 1.3 seconds per second of speech; Supertonic read them all and needed 0.17.

## Recommended architecture

### On the phone (Flutter app)

- **Ears:** keep `speech_to_text` (Android recognizer) for rung 1 and 3, with partial results shown live. For rung 2, stream microphone PCM 16 kHz directly to Gemini Live.
- **Brain (rung 1):** send transcript text plus a compact persona packet to the Cloudflare Worker; stream the reply back token by token.
- **Voice (rung 1 and 3):** Kokoro on-device via ONNX. Start speaking at the first complete sentence while the rest streams, so the pause feels human. Sentence-chunked playback with a small queue.
- **Interruption:** while the companion speaks, keep the microphone hot with echo handling where the device supports it; if the user starts talking, stop playback immediately and listen. On rung 1 this is barge-in detection on partial transcripts; on rung 2 Gemini handles it natively. A tap-to-interrupt button always works as the honest fallback.
- **Persona packet, built on-device:** companion name, traits, how they talk, story, what they call the user (Lee: "Big Daddy"), sober date and current streak, today's check-in mood if the user shared it, and the last few turns. Journal content is never included automatically.
- **Crisis check first, locally:** every user utterance, typed or transcribed, runs the existing local crisis keyword check before anything leaves the phone. A hit shows the 988 route immediately and the network is never involved.
- **Graceful step-down, invisible:** if the Worker returns quota-exhausted or times out, the app switches to the local rule-based coach with the same Kokoro voice and same persona name usage. No error banner about quotas, no paywall, no dead button. A small honest status line can say "offline mode" when there is no connection.

### Cloudflare Worker (new, small, free plan)

One Worker, three jobs:

1. `POST /coach/turn` — accepts transcript text and persona packet, calls Workers AI (Gemma 4 26B first choice for quality, Llama 3.1 8B fast as the cheaper overflow), streams the reply. Holds no user data at rest; logs counts only, never conversation text.
2. `POST /voice/session` — when the realtime pool has budget, mints a single-use Gemini ephemeral token locked to the Live model, the companion system instruction template, no tools, no search, no code execution. Returns the token and connection details. When the pool is empty, returns a clean "use standard voice" signal and the app stays on rung 1.
3. `GET /health` — quota and budget state for Michelle's monitoring, no user data.

Guardrails in the Worker:

- Per-install rate limits (anonymous install ID, no account required) so one person or one abuser cannot drain the shared free pool: for example a soft cap on turns per hour and realtime minutes per day, tuned in testing. Caps step the user down a rung, never lock them out of the app.
- A hard monthly budget ceiling for any paid pool, enforced in the Worker before minting tokens. When the ceiling hits, rung 2 turns off until next month. Lee can never wake up to a surprise bill.
- Abuse filtering on input before it reaches a model, and output length caps so replies stay conversational, not lectures.
- Secrets (Gemini key, any Groq key) live only as Worker secrets. Nothing in the APK, nothing in the public repo.

### Voice and persona design

- Default companion voice: warm natural female (Kokoro `af_heart` or `af_bella` class), because that is what Lee asked for, with male and other voices selectable in Design Your Person. Voice choice sticks to the designed person, so the person they built is the person who talks.
- Speaking style is part of the persona packet: short sentences, contractions, occasional humor where traits allow, uses the chosen name naturally and not in every sentence, asks one question at a time, remembers what was said earlier in the conversation. Sassy/direct traits must actually sound sassy and direct, the way Michelle talks with Lee, while staying a peer coach.
- Speech rate and pitch controls already in the app map onto Kokoro playback rate; keep them.
- For rung 2, pick the closest Gemini prebuilt voice to the chosen Kokoro voice so stepping between rungs does not feel like a different person showed up.

### Latency targets

- Rung 1: first spoken words within about 1.5 seconds of the user finishing, via streaming text plus sentence-chunked TTS. If a reply will take longer, the companion says a short natural filler in character ("Hmm, let me think on that a second") rather than leaving silence.
- Rung 2: Gemini Live native, sub-second turn-taking, true interruption.
- Never leave a dead Talk button. Every failure path lands on text chat plus local voice.

### Privacy rules

- Journal, mood history, and streak data stay on the phone. Only what the user says in the coach conversation, plus the compact persona packet, leaves the device, and only when they use the cloud brain.
- No conversation text in Worker logs, no analytics on content, no selling or sharing, ever. Counts and error codes only.
- Gemini realtime only on a billing-linked project so conversations are excluded from product-improvement use, and the app's privacy policy and Play data-safety form must say plainly that coach conversations are processed by Google/Cloudflare to generate replies, with an offline mode that sends nothing.
- An in-app toggle: "Keep my coach fully offline." When on, rung 3 only. Some people in recovery will want exactly that, and it costs us nothing to offer.

## Scaling and cost picture

- **Launch (tens of users):** $0/month. Workers AI free Neurons cover roughly 950 to 1,300 coach turns/day; Kokoro voice is unlimited on-device; Cloudflare Worker free plan covers the requests.
- **Growth (hundreds of daily users):** still $0 until the daily Neuron pool runs dry mid-day, at which point users step down to the local coach rather than hitting a wall. First paid step if Lee chooses: Workers Paid $5/month plus $0.011 per 1,000 Neurons overage, which is about $0.08 per 1,000 extra coach turns at Llama 8B rates. Cheap enough that a small donation pool or Lee's pocket keeps it free for users for a long time.
- **Realtime pool:** Gemini Live at about $0.12 per 10-minute conversation. A $25/month capped pool buys roughly 200 realtime conversations a month. Offer it first-come with per-user daily minute caps, or reserve it for craving/crisis-adjacent moments where a real conversation matters most, with 988 routing unchanged. Lee decides the cap; the Worker enforces it.
- **What never happens:** no user ever pays, no voice is locked behind money, and exhausting any pool degrades fluidity, never access.

## What Lee must approve or create

1. Approve this ladder approach, especially: default voice is on-device Kokoro plus Cloudflare brain; Gemini realtime is a capped bonus pool, not the default.
2. Create a Google AI Studio / Gemini API project under an account he controls, with billing linked if he wants the realtime pool live, and set a budget alert. The key goes into the Cloudflare Worker secret through a secure route, never in chat, never in the repo. Michelle walks him through it; Lee does the account and billing steps himself.
3. Decide the realtime monthly cap, including $0 for now. The app works fully with the pool off.
4. Approve the privacy wording for the Play listing and in-app toggle, since coach conversations leaving the phone is a trust decision that is his to make.
5. Optional: a Groq account for overflow brain/transcription. Only if testing shows the Cloudflare pool needs a second leg.

## What Michelle can build now, without waiting

1. Kokoro on-device voice in the Flutter app, female default plus selectable voices, replacing `flutter_tts` system voice as the primary. This alone fixes "robotic."
2. The Cloudflare Worker (coach turn proxy, health, rate limits, budget guard) on the existing Cloudflare account, Workers AI binding, no keys needed for rung 1.
3. Streaming sentence-chunked playback, barge-in, filler lines, persona packet with chosen-name usage, offline toggle, invisible step-down to local coach.
4. Gemini Live client behind a feature flag, token endpoint in the Worker, ready to light up the day Lee creates the project and sets a cap.
5. Tests: crisis routing stays local with network off; quota-exhausted step-down; interruption; voice/persona persistence; no secrets in APK or repo (scan before every release).

## Build order

1. Kokoro voice swap plus persona/name polish. Ship to Lee, he hears a person.
2. Worker plus Workers AI brain, streaming. Ship, real conversation at $0.
3. Barge-in, latency polish, offline toggle, step-down hardening.
4. Gemini Live behind flag; enable when Lee approves account, billing, and cap.
5. Play listing privacy and data-safety updates to match reality before public launch.

## Sources

- Gemini Live pricing, free limits, session limits: https://wideedition.com/guides/gemini-live-1-cost/ ; https://www.datastudios.org/post/google-gemini-live-duplex-1-api-pricing-0-09-per-minute-gemini-live-1 ; https://poixeai.github.io/blog/posts/en/gemini-api-free-tier-2026/ ; https://dvnc.dev/blog/gemini-4-live
- Gemini free vs paid data use: https://frameport.ai/blog/does-gemini-api-train-on-your-data ; https://flatkey.ai/blog/gemini-api-data-privacy ; https://biegao.ai/en/gemini-api-free-tier-data-use-vs-paid-tier/
- Gemini ephemeral tokens: https://maharana.dev/blog/gemini-live-voice-agent-browser-api-key ; https://wiztechnoz.com/blog/how-to-secure-gemini-live-apps-with-ephemeral-tokens
- OpenAI audio pricing, no free quota: https://developers.openai.com/api/docs/pricing?latest-pricing=flex ; https://www.forasoft.com/blog/article/openai-realtime-api-pricing ; https://micdrop.dev/blog/openai-realtime-api-pricing
- Cloudflare Workers AI pricing and audio models: https://developers.cloudflare.com/workers-ai/platform/pricing/
- Cloudflare Workers free limits: https://nodrix.live/guides/cloudflare-free-tier-limits ; https://blog.imfsoftware.com/sandbox/learn-cloudflare/lessons/0001-the-free-tier-map.html
- Groq free limits: https://blog.laozhang.ai/en/posts/groq-api-free-tier ; https://aiforgeguide.com/groq-api-free-tier/ ; https://freellm.today/provider/groq/
- Kokoro: https://aloudy.app/guides/kokoro-tts-iphone-android ; https://ttsusecases.com/guides/on-device-tts/
- Piper and voice licensing: https://testedintelligence.com/piper-free-review/ ; https://besttts.org/models/piper

All prices and quotas checked 2026-12-28 against the sources above. Free tiers change often (Groq cut its free limits in mid-December 2026), so re-verify quotas before public launch and keep the step-down ladder as the safety net.
