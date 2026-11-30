<!-- Generated from the team's Claude artifact. The live page is the source of truth: https://claude.ai/artifact/AruZhxJHemi3FocwUkFaHz (version v8). Diagrams are in the .html copy next to this file. -->

Team Net-Workers · PS 02 · checked against Google and LiveKit documentation

# What actually happens when the shopkeeper speaks

Gemini Live does not turn the speech into text and then think about the text. It listens to the sound
itself and answers with sound. Everything that has to be exact, such as prices, totals and saving the sale, is done
by our own server when Gemini asks for it.

## Short answers

The questions people ask first, in plain words.

### Does Gemini turn the speech into text first?

No. The Live API's current models use native audio: they take the raw sound (16-bit, 16 kHz) and answer with sound (24 kHz). There is no speech-to-text, then text model, then text-to-speech chain. We switch on transcription so Gemini also sends the words as text, but only for the screen and the action log.

### Then where does the thinking happen?

Inside the Gemini model, directly on the audio. From “Sharma ji ka 2 water bottle, 10 rupees” it works out: a sale, customer Sharma ji, 2 × water bottle, ₹10 each, payment not said. Then it picks the next step: ask a question, call one of our tools, or reply.

### Who does the maths and the saving?

Our Ledger API. Gemini sends a tool call, a small JSON request such as calculate\_total. The agent worker runs it against our server and hands back the answer, which Gemini reads out. The model never calculates and never writes to the database.

### How does it know the shopkeeper has finished?

By default, Gemini's voice activity detection treats a short pause as the end of the turn. The pause length can be tuned. We rely on Gemini's built-in detection and tune the pause on day 1 with real counter noise (D18).

### What happens when the shopkeeper interrupts?

Gemini hears speech while it is talking, stops, throws away the rest of its reply and any tool call not yet answered, and sends “interrupted”. The worker stops playback on the phone at once. Only what was already sent stays in the conversation.

### What is LiveKit for, then?

It is the phone line. Its SDK inside the app removes echo and noise on the phone; its server carries the audio to our agent and back, smoothly on a weak network, plus small text messages for the screen. It does not understand speech.

### Which language does Gemini answer in?

It picks the language itself; native-audio models don't accept a language code. Hindi, Telugu and Tamil are in Google's supported list. We steer the language with the system instructions.

### How does it get “Sharma ji” or “Parle-G” right?

Our lookup tools match what Gemini heard against the shop's customer and product aliases. For the on-screen transcript, Google accepts a custom vocabulary of up to 1,000 terms.

## The five parts and the wires between them

Who runs where, and what each part does and does not do. This picture also works as a slide.

\*[Parts and wires diagram: see the .html copy next to this file, or the live page]\*

## What travels on each wire

1

### Phone ⇄ LiveKit

WebRTC, voice audio both ways, compressed with Opus. Echo cancellation and noise suppression run on the phone, inside the LiveKit SDK, before sending. The phone joins with a short-lived room token from our backend, so no secret keys sit on the phone.

2

### LiveKit ⇄ agent worker

The same audio. The worker is simply a second participant in the room, so it hears the shopkeeper and speaks back like a caller would.

3

### Agent worker ⇄ Gemini Live API

One WebSocket session per app user, kept open across customers (D19), to Gemini 3.8 Live (D14) on Gemini Enterprise Agent Platform, opened with the worker's Google Cloud service account (D15). In: raw 16-bit audio at 16 kHz, sent continuously. Out: Gemini's voice as 24 kHz audio, transcripts, tool calls, and the “interrupted” and “turn complete” signals. The worker converts the phone's audio to 16 kHz before sending.

4

### Agent worker ⇄ Ledger API

Each tool call becomes an HTTPS request with a JSON body. The answer goes back to Gemini as a tool response.

5

### Agent worker → phone screen

Text messages inside the LiveKit room: what was heard, what the agent said, each tool call with its result and time taken. This is the “workflow visibility” and “visible latency” PS 02 asks for.

## One sale, message by message

Example: “Sharma ji ka 2 water bottle, 10 rupees”, with a follow-up question, a read-back, a correction
and the save. Prices, bill number and balance are example values.

shopkeeper's voice
Gemini's voice
tool calls and answers
text for the screen
interruption signal
○ passes through without changing

\*[Message sequence diagram: see the .html copy next to this file, or the live page]\*

## Rules that follow from this

Each rule says where it comes from.

- **Tools wait for their answer** [From the docs; D16] 

  Gemini should not keep talking before the total arrives, so ledger tools run in blocking mode, even though Gemini 3.8 Live defaults to non-blocking. Test on day 1 that this works on Agent Platform.
- **Save only after “haan”** [From the docs] 

  commit\_transaction is called only after the read-back is confirmed. If an interruption cancels a pending commit call, the worker must not run it.
- **Every number comes from a tool** [Dhruv's plan, 22 Nov notes] 

  Prices, totals and balances are read out from tool responses, never worked out by the model.
- **Keys stay on the server** [Dhruv's plan, 22 Nov notes; D15] 

  The worker signs in to Agent Platform with a Google Cloud service account, so there is no Gemini API key at all. The phone gets only a short-lived LiveKit token.
- **Sessions have time limits** [From the docs; D19] 

  Google documents 15 minutes for audio-only sessions without context compression, and about 10 minutes per connection, with a GoAway warning and session resumption. One session per app user runs longer than that, so the worker turns on context compression and resumes the session after each GoAway; the draft is cleared between customers.
- **The half-finished sale lives in the worker** [D17] 

  Gemini calls update\_draft whenever it learns a detail; the worker keeps the draft in memory (no Redis for the demo) and shows it filling up in the app.
- **Latency is measured at the worker** [Proposal] 

  From the end of the shopkeeper's speech to Gemini's first audio back, sent to the app for each turn.

## Voice-level decisions

Reading the Google and LiveKit docs raised these questions. All of them are now decided. The full
cards, with the other options and when to push back, are on the Net-Workers Architecture page.

| ID | Decision and what to test | Decided by |
| --- | --- | --- |
| D14 | **Gemini 3.8 Live**Generally available on Agent Platform, including Mumbai. 3.1 Flash Live Preview only if day-1 latency is too slow (check it is offered on Agent Platform first). Extended Thinking is Developer API only. | Decided by Dhruv |
| D15 | **Gemini Enterprise Agent Platform, not the Developer API**The worker signs in with a Google Cloud service account; same model, region can be pinned. | Decided by team |
| D16 | **Blocking tools: Gemini waits for every ledger tool's answer**Every number comes from a tool. LiveKit's plugin code warns that tool-response scheduling isn't supported on Vertex (Agent Platform): test on day 1. | Decided by Dhruv |
| D17 | **The half-finished sale lives in the worker's memory, through an update\_draft tool**Survives interruptions and reconnections, and the app can show the draft live. No Redis for the demo. | Decided by Dhruv |
| D18 | **Gemini's built-in voice activity detection decides the end of speech**Pause length tuned on day 1 with real counter noise. No LiveKit turn detector. | Decided by Dhruv |
| D19 | **One Gemini session per app user, kept open across customers**A new session for every customer is too much. Needs context compression and session resumption to run past the 15-minute and 10-minute limits, and the draft is cleared after each sale. Test both on day 1. | Decided by Dhruv |
| D3b | **LiveKit Cloud hosts the room; the worker runs on a Compute Engine VM**Also D3c. | Decided by Dhruv |

## Words used on this page

WebRTC
:   the standard browsers and phone apps use for live calls

Opus
:   the audio compression used on calls, so voice fits a weak connection

PCM, 16 kHz / 24 kHz
:   uncompressed audio samples; 16,000 or 24,000 samples a second

WebSocket
:   a connection that stays open so both sides can send at any time

Voice activity detection (VAD)
:   spotting when someone starts and stops speaking

Barge-in
:   the user talking over the agent, which makes it stop

Tool call
:   the model asking our code to do something, with the details as JSON

Transcription
:   the words as text, sent alongside the audio

Room / participant
:   a LiveKit call and the people or agents in it

Token
:   a short-lived pass that lets the phone join one room

Service account
:   a Google Cloud identity for a program, used instead of an API key

Agent Platform
:   Gemini Enterprise Agent Platform, Google Cloud's new name for Vertex AI

Checked on 25 Nov 2026 against the
[Gemini Live API overview](https://aistudio.google.com/docs/live-api),
its [capabilities](https://aistudio.google.com/docs/live-api/capabilities),
[tools](https://aistudio.google.com/docs/live-api/tools) and
[session management](https://aistudio.google.com/docs/live-api/session-management) pages,
the [Gemini 3.8 Live page on Agent Platform](https://docs.cloud.google.com/gemini-enterprise-agent-platform/models/gemini/3-8-live),
and LiveKit's [Gemini Live API guide](https://docs.livekit.io/agents/models/realtime/gemini/).
Overall system and decisions: [Net-Workers Architecture](https://claude.ai/artifact/183Jn4wuyrR55W6TAWPB5G).
Logos from Simple Icons.
