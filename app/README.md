# Second Chance Android app

Free sobriety app and sober community hub. One day at a time. Together.
Designed and built by Timothy Lee Alderman.

Totally free forever: no paywall, no ads, no monetization. Private data
(journal, coach, streak, mood) stays on the phone. The community layer is
local-first in this build behind a `CommunityBackend` interface, ready for a
free-tier hosted backend. No secrets or API keys in this repo.

## Features

- Live sober count-up timer, milestones, money kept, cravings beaten,
  multiple trackers, shame-free restart with archived streak history
- Daily motivational message and check-ins
- Peer sober coach you design like a person: name, human portrait (skin tone,
  hair style and color, shirt, glasses, beard), voice speed and pitch,
  personality, traits, how they talk, what they call you, and their story.
  Replies stay in that personality, portrait present in the conversation.
- Real voice conversation: tap Talk, Android asks for microphone permission,
  then it listens, transcribes, the coach answers out loud, and it listens
  again until you tap Stop. Typing always works as a fallback.
- Crisis language routes to 988. The coach is a peer companion, not a
  therapist, sponsor, or medical professional.
- Ten-minute verbal journal: talk, transcribe, structure, review, save
  privately on-device
- Exercise coach (walks, water, movement streaks), healthy cheap recipes,
  boredom ideas that turn into open invites
- Community hub: pseudonymous profile, city-level area, feed, need-support
  posts with quick replies, milestone posts, events and same-day open
  invites with RSVP, silent one-tap blocking, reporting, guidelines,
  selling/sourcing filter

## Build

Requires Flutter (stable) and the Android SDK.

```bash
flutter pub get
flutter analyze
flutter test
flutter build apk --release      # installable APK
flutter build appbundle --release # Google Play AAB
```

Package id: `com.timothyleealderman.secondchance`, app label "Second Chance",
version 1.0.0+1. Permissions: microphone (voice coach/journal) and internet.

## Signing for Google Play (TODO for Lee)

Release builds currently use the debug signing key, which Google Play will
not accept. Before uploading:

1. Create your own upload keystore and keep it, and its passwords, OUT of
   this repo and backed up somewhere safe. Losing it can lock you out of
   updating the app.
2. Create `android/key.properties` locally (gitignored) pointing at the
   keystore.
3. Wire `signingConfig` in `android/app/build.gradle.kts` to that keystore
   (marked with a TODO in the file).
4. Rebuild the AAB: `flutter build appbundle --release`.
5. Upload the signed AAB to Play Console, complete the store listing, data
   safety form (microphone use, on-device data), and content rating. A
   sobriety peer-support app should clearly state it is not medical advice
   and show crisis resources (988), which the app already does.

Never commit keystores, `key.properties`, or passwords.
## Voice ladder (1.1.0)

Lee asked for conversation like talking with a person, not a robot.
- Natural voice: Kokoro-82M on-device (Apache-2.0, sherpa-onnx), female
  af_heart default, other voices in Design Your Person. Model pack is a
  one-time opt-in download (about 132 MB), then free and offline forever.
  Until downloaded, the device voice speaks. Lexicon route, no GPL parts;
  rare unusual words may be skipped.
- Brain: Cloudflare Worker + Workers AI (worker/ folder), streamed
  sentence by sentence, persona packet with chosen name, tap Interrupt to
  cut in. Crisis check is local before anything leaves the phone; journal
  is never sent. Offline toggle keeps coach fully on-device.
- Step-down: quota/offline quietly uses the local rule coach, same voice.
  No paywall ever.
- Gemini Live realtime client is behind a flag, default off, Worker mints
  single-use ephemeral tokens with a hard monthly cap. Needs Lee's
  billing-linked Google project key as a Worker secret before enabling.
- Worker URL is a build-time define: --dart-define=COACH_WORKER_URL=...
  Empty means local coach only.
