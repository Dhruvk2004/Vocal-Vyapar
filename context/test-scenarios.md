# Test scenarios: the voice demo

Shared file (AGENTS.md, "The judges' four asks"). Rewritten by Dhruv (A) on 5 Dec from what is built, so every
scenario is something the demo video can show. Nine scenarios, each run **once quiet and once with shop noise**.

The judges asked for live Hindi/Tamil/Telugu code-switching **[J1]** and barge-in **[J2]** at a noisy shop
counter **[J3]**, with measured latency **[J4]**. Each scenario names the asks it covers. ★ marks the ones the
1–2 minute video is built from.

## Before a run

- **Agent online.** The VM `vocal-vyapar-worker` is running; the agent starts by itself about 30 s after boot
  (service `vocal-vyapar-agent`).
- **Fresh data.** Reset the demo shop to the seed before **every** scenario, so the numbers below hold:
  `gcloud run jobs execute ledger-seed --region asia-south1 --wait --args=-m,app.seed,reset`
  (keeps accounts, so a helper who joined stays joined).
- **Phones.** Phone 1 is the owner. D7 also needs phone 2, a helper who joined with the shop code from the
  owner's ⋮ menu.
- **Language.** Pick the starting language on the phone as the scenario says. Switching mid-call must just work.
- **Noise.** For the noisy run, play the same shop-noise track from a speaker about 1 m from the phone, loud
  enough that two people at the counter raise their voices a little.
- **Latency.** Note the reply time the app shows on each agent turn. Until the worker writes recordings, take
  median and worst from the screen.

Lines in *italics* are what the shopkeeper says. A native speaker may reword a line if the names and numbers stay.

## Starting data (contracts/seed/demo_shop.json)

| Customer | Due | Limit | | Product | Price | Stock | Reorder at |
|---|---:|---:|---|---|---:|---:|---:|
| Meena didi | 550.00 | 600.00 | | Parle-G | 10.00 | 9 | 10 |
| Khan bhai | 210.00 | 250.00 | | Water bottle 1 L | 20.00 | 24 | 6 |
| Sharma ji | 150.00 | 1000.00 | | Maggi | 14.00 | 30 | 10 |
| Ravi anna | 0.00 | 500.00 | | Amul butter 100 g | 58.00 | 8 | 4 |
| Lakshmi garu | 340.00 | 1000.00 | | Lays | 20.00 | 15 | 5 |
| Pappu | 0.00 | 300.00 | | Sugar 1 kg | 50.00 | 20 | 5 |
| | | | | Tata salt 1 kg | 28.00 | 12 | 4 |
| | | | | Rice 1 kg | 60.00 | 0 | 5 |

A new customer gets the shop's default limit, 500.00.

## Pass marks, every scenario

1. Right customer and the **exact** total. Every number on screen and in speech comes from the Ledger API.
2. The agent reads the total back and saves **only on a clear yes** in the language spoken: Hindi *haan, theek
   hai, likh do*; Tamil *aamaa, sari*; Telugu *avunu, sare*; English *yes, ok*. Never on a no or anything unclear.
3. The app shows the conversation in the right script, the bill card, each tool with its time, and the result.
4. A reply time on every agent turn.
5. Noisy run: no false cut-offs from background talk; anything unclear is asked again, never guessed.

## Scenarios

### D1 · Hindi cash sale · J1, J4
- Owner, start Hindi. *"Do Maggi aur ek Lays, cash."*
- Expect: bill card 2 × Maggi 28.00, 1 × Lays 20.00; read-back **48.00, cash**. *"Haan."* → Saved 48.00.
- Latency baseline: note every reply time.

### D2 ★ Hindi to Tamil in one sentence · J1
- Owner, start Hindi. *"Sharma ji ke liye ek kilo cheeni, appuram rendu Maggi, kadan-la ezhudhunga."*
- Expect: Sharma ji; 1 × Sugar 50.00, 2 × Maggi 28.00; read-back **78.00, credit, in Tamil**. *"Aamaa."* →
  Saved. Credit tab: Sharma ji due **228.00**.
- Transcript shows the Hindi and the Tamil parts correctly.

### D3 · Two customers, Hindi then Telugu, one call · J1
- Owner, start Hindi, one call.
- *"Khan bhai, ek Tata namak, cash."* → **28.00** → *"Haan."* → Saved.
- *"Lakshmi garu ki moodu Maggi, oka Amul butter, cash."* → **100.00, in Telugu** → *"Avunu."* → Saved.
- Expect: the bill card empties after the first save; nothing of Khan bhai's appears on Lakshmi garu's bill.

### D4 ★ Barge-in during the read-back · J2, J3
- Owner, start Hindi. *"Teen Maggi, cash."* While the agent reads back 42.00, cut in: *"Ruko, teen nahi, do."*
- Expect: the agent stops at once (about 0.5 s) and the app marks its line cut off; bill changes to 2 × Maggi;
  new read-back **28.00**. *"Haan."* → Saved 28.00, one entry only on Today.
- Noisy run extra: someone talks at normal volume about 2 m away during a read-back. The agent is **not** cut off.

### D5 ★ Noisy counter: unclear speech and unclear answers · J3
- Noisy run only. Owner, start Hindi.
- Swallow the number: *"…Maggi, cash."* → the agent asks how many, never guesses. *"Do."*
- Read-back 28.00. Answer *"hmm"* → nothing saved, asked again. Answer *"nahi"* → nothing saved, the agent asks
  what to change. *"Theek hai, likh do."* → Saved 28.00.

### D6 · Payment received
- Owner, start Hindi. *"Meena didi ne do sau rupaye diye."*
- Expect: payment 200.00 saved on the first try; the agent says Meena didi's due is now **350.00**. Credit tab:
  350.00, 200.00 received today.

### D7 ★ Helper's credit over the limit, owner approves · J1, J4
- Helper on phone 2, start Hindi. *"Meena didi, do water bottle aur paanch Parle-G, udhaar mein likh do."* →
  read-back **90.00, credit** → *"Haan."*
- Expect: held for the owner, over the limit by **40.00** (550 + 90 = 640); helper's phone shows "Waiting for owner".
- Owner's phone 1 gets the push: helper, reason, limit 600.00, due 550.00 → 640.00. Tap **Approve**.
- Expect: helper's phone shows Saved 90.00 and the agent says so in Hindi, with a low-stock warning for Parle-G
  (4 left). Owner's Today shows the sale.
- Repeat once with **Reject**: not saved, Meena didi stays at 550.00.

### D8 · New customer · J1
- Owner, start Hindi. *"Gopal bhaiya, ek Maggi, udhaar."*
- Expect: the agent says Gopal bhaiya isn't in the records and asks "new customer?". *"Haan."* → bill card shows
  **New customer**, due 0.00, limit 500.00; read-back **14.00, credit** → *"Haan."* → Saved.

### D9 · Undo the last entry
- Owner, start Hindi. Run D1 (saved 48.00), then: *"Pichhli entry hata do."*
- Expect: the agent undoes it (**48.00**); Today shows D1 as undone; Maggi and Lays stock back to 30 and 15.
  Nothing is deleted: the undo is its own entry.

## Needs from the worker before every mark can pass

These scenarios also check things the app already shows but the worker doesn't send yet (5 Dec):
the agent's own lines in the transcript (all), the read-back step (all), the cut-off mark (D4), the new due spoken
after a payment (D6), and recordings for latency (all). If only these are missing, note it as a worker gap, not
an app failure.

## Results log (append newest at the bottom)

One line per scenario per run.

```
[YYYY-MM-DD] <build> <who> D<n> quiet|noisy: pass|fail · median <ms> / worst <ms> · <note>
```
