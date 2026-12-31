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
- Peer sober coach you design like a person: name, a lifelike picture
  (five women and four men, each in four outfits, or Surprise me), voice speed and pitch, personality,
  traits, how they talk, what they call you, and their story. Replies stay in
  that personality. While you talk, the coach fills the top of the screen
  and moves: the lips follow the voice, the eyes blink, and the head nods
  while listening. It all happens on the phone, offline. The people do
  not exist: the pictures were made with AI and ship with the app, see
  `assets/people/ABOUT.txt`.
- What your coach remembers about you: why you are doing this, what sets you
  off, what helps. The conversation is kept on the phone until you clear it.
- Free-flowing voice conversation: open the Coach tab (or tap Talk to your
  coach on Home), allow the microphone, then just talk. When you pause, what
  you said is sent by itself. The coach answers out loud and listens again until you tap Stop, leave the app, or say nothing
  for five minutes. The screen stays on meanwhile. Start talking to cut in
  (needs a small one-time download, about 2 MB, fetched by itself), or tap
  Interrupt. Typing always works as a fallback.
- Crisis language routes to 988, and withdrawal or overdose signs to 911.
  The Help button on every screen calls or texts a real person. The coach is a peer companion, not a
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
flutter build apk --release --target-platform android-arm64 -P disable-abi-filtering=true  # installable APK, phones only
flutter build appbundle --release # Google Play AAB
```

To build on Google Cloud instead, run `gcloud builds submit --config
cloudbuild.yaml .` from the repo root, in a project with Cloud Build turned on.
The APK lands in the `second-chance` folder of the project's `_cloudbuild`
storage bucket.

Package id: `com.timothyleealderman.secondchance`, app label "Second Chance",
version 1.5.0+8. Permissions: microphone (voice coach/journal) and internet.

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
- Natural voice: Supertonic 3 by Supertone, on-device through sherpa-onnx
  (code MIT, model OpenRAIL-M, which forbids harmful uses). Voices are picked
  in Design Your Person. The model is a one-time download (about 129 MB), by
  itself on Wi-Fi or with a button on mobile data, then free and offline
  forever. Until downloaded, the device voice speaks.
- Brain: Cloudflare Worker + Workers AI (worker/ folder), streamed
  sentence by sentence, persona packet with chosen name, start talking or tap Interrupt to
  cut in. Crisis check is local before anything leaves the phone; journal
  is never sent. Offline toggle keeps coach fully on-device.
- Step-down: quota/offline quietly uses the local rule coach, same voice.
  No paywall ever.
- Gemini Live realtime client is behind a flag, default off, Worker mints
  single-use ephemeral tokens with a hard monthly cap. Needs Lee's
  billing-linked Google project key as a Worker secret before enabling.
- Worker URL is a build-time define: --dart-define=COACH_WORKER_URL=...
  Empty means local coach only.
