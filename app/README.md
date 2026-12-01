# app/: counter app (owner: Dhruv)

Flutter, Android first. LiveKit Flutter SDK (`livekit_client`) for the call: echo and noise removal on the
phone, joins the room with a short-lived token. Shows only what contract-1 events say
(`lib/contracts/agent_event.dart`), plus read-only screens from the Ledger API.

## Firebase config (not in git)

`android/app/google-services.json` is gitignored. Get it from Dhruv privately and put it there before running.
Google sign-in on your own laptop also needs your debug key's SHA-1 added in the Firebase console:

```bash
keytool -list -v -keystore ~/.android/debug.keystore -alias androiddebugkey -storepass android -keypass android | grep SHA1
```

## Run
```bash
cd app && flutter pub get && flutter run
```

## Test
```bash
make app-test     # parses contracts/fixtures/agent-events.sample.jsonl through the contract-1 model
```
