# Test scenarios: the voice demo, quiet and noisy

Shared file (AGENTS.md, "The judges' four asks"). First draft by Dhruv (A); Niranjan (B) and Khushbu (C) add
their cases by PR. Everyone runs every scenario on every build day, **once quiet and once with shop noise**.
P4 of the app plan is done when all of them pass both ways on real phones.

The judges asked for live Hindi/Tamil/Telugu code-switching **[J1]** and barge-in **[J2]** at a noisy shop
counter **[J3]**, with measured latency **[J4]**. Each scenario names the asks it covers.

## Before a run

- **Phones.** Phone 1 is signed in as the shop's owner. Phone 2 is signed in as a helper who joined with the shop
  code. Both use the Firebase build pointed at the deployed Ledger API. S02 also needs the owner signed in on a
  second phone (R12); any spare phone works.
- **Data.** Reset the demo shop to the seed before **each** scenario (the backend's seed reset, see
  `backend/README.md`), so every scenario starts from the numbers below. Names, prices, dues, limits and stock
  come from the seed (contract 5). The values here are from the seed proposal; when `contracts/seed/` is merged
  it wins, and this file is corrected in the same PR.
- **Noise.** For the noisy run, play the shop-noise track from a speaker about 1 m from the phone, loud enough
  that two people at the counter have to raise their voices a little. Same track, speaker and volume every time.
- **Recording.** The worker writes every session's events to `recordings/<session_id>.jsonl` (gitignored). After
  each run, `python3 contracts/check_events.py <file>` must pass, and the latency summary script (B) gives the
  median and worst `latency_ms` for the run.
- **Language.** Pick the starting language on the phone (S31) as the scenario says. It is only where the agent
  starts; switching mid-conversation must just work.

The lines below are what the shopkeeper says, written the way it sounds. Native speakers (R19) may reword a line
as long as it means the same and keeps the same names and numbers.

## Starting data (seed proposal)

| Customer | Due | Limit |   | Product | Price | Stock | Reorder at |
|---|---:|---:|---|---|---:|---:|---:|
| Meena didi | 550.00 | 600.00 | | Parle-G | 10.00 | 9 | 10 |
| Khan bhai | 210.00 | 250.00 | | Water bottle 1 L | 20.00 | 24 | 6 |
| Sharma ji | 150.00 | 1000.00 | | Maggi | 14.00 | 30 | 10 |
| Ravi anna | 0.00 | 500.00 | | Amul butter 100 g | 58.00 | 8 | 4 |
| Lakshmi garu | 340.00 | 1000.00 | | Lays | 20.00 | 15 | 5 |
| Pappu | 0.00 | 300.00 | | Sugar 1 kg | 50.00 | 20 | 5 |
| | | | | Tata salt 1 kg | 28.00 | 12 | 4 |
| | | | | Rice 1 kg | 60.00 | 0 | 5 |

Shop default credit limit for a new customer: 500.00.

## Pass marks (R18), for every scenario

1. The right customer and the **exact** total, in every language. Every number on screen and in speech comes from
   the Ledger API.
2. The agent stops within about **0.5 s** of a barge-in.
3. **No false interruptions** from background talk or noise in the noisy runs.
4. It saves **only on a clear yes** in the shopkeeper's language, never on a no or anything unclear.
   - yes: Hindi *haan, haanji, theek hai, kar do, likh do*; Tamil *aamaa, sari*; Telugu *avunu, sare*; English *yes, ok, done*
   - no: Hindi *nahi, mat karo, ruko*; Tamil *illa, vendaam*; Telugu *ledu, vaddu*; English *no, wait, cancel*
5. Reply time on screen for every turn (`turn.latency_ms`), matching the worker's recording. Median and worst per
   scenario, quiet vs noisy.
6. The phone shows only what the events say: transcript in the right script, bill card, action log with tool
   times, read-back, saved / waiting / result.

## Scenarios

### S01 · Hindi cash sale (owner) · J1, J4

- Start language: Hindi. Phone 1 (owner).
- Say: *"Do Maggi aur ek Lays, cash."*
- Expect: `lookup_product`, `calculate_total`; bill card 2 × Maggi 28.00, 1 × Lays 20.00; read-back of the total
  only (D7), **48.00**, cash. Say *"haan"* → `saved`, total 48.00.

### S02 · Helper's credit over the limit, owner approves on two phones · J1, J4 (the fixture sale)

- Start language: Hindi. Phone 2 (helper). Owner signed in on phone 1 and a second phone.
- Say: *"Meena didi, do water bottle aur paanch Parle-G, udhaar mein likh do."*
- Expect: bill card with Meena didi's due 550.00 and limit 600.00 (R8); 2 × Water bottle 40.00, 5 × Parle-G 50.00;
  read-back **90.00**, credit. Say *"haan"*.
- `check_rules` holds it: `credit_over_limit` (550.00 + 90.00 = 640.00, over by 40.00). The helper's phone shows
  "Waiting for owner" and the 2-minute leave timer pauses (R6).
- **Both** owner phones get the push (R12). Open it on phone 1: helper, reason, limit, previous due 550.00, this
  credit 90.00, new due 640.00, over by 40.00, items. Tap **Approve**.
- Expect: `approval: approved`, then `saved` with total 90.00 and a low-stock warning for Parle-G (4 left, reorder
  at 10). The agent says it in Hindi. The owner's Today list shows the sale as saved.

### S03 · Owner rejects · J1

- As S02 up to the push. Tap **Reject**.
- Expect: `approval: rejected`; the draft is discarded; the agent tells the helper in Hindi it wasn't saved.
  Meena didi's due stays 550.00.

### S04 · Nobody answers for 2 minutes (R10)

- As S02 up to the push. Don't open it.
- Expect: after 2 minutes the Ledger API marks it `expired`; the agent tells the helper it wasn't saved and the
  draft is discarded. Opening the push afterwards shows it as expired, with no Approve / Reject.

### S05 · Hindi to Tamil in the middle of a sentence (owner) · J1

- Start language: Hindi. Phone 1.
- Say: *"Sharma ji ke liye ek kilo cheeni, appuram rendu Maggi, kadan-la ezhudhunga."*
- Expect: customer Sharma ji; 1 × Sugar 1 kg 50.00, 2 × Maggi 28.00; read-back **78.00**, credit, **in Tamil**
  (the language spoken last). Say *"aamaa"* → `saved`. Sharma ji's due becomes 228.00 (under his limit, no hold).
- Transcript shows the Devanagari or Latin and the Tamil parts correctly.

### S06 · Telugu sale (owner) · J1

- Start language: Telugu. Phone 1.
- Say: *"Lakshmi garu ki moodu Maggi, oka Amul butter, cash."*
- Expect: 3 × Maggi 42.00, 1 × Amul butter 58.00; read-back **100.00**, cash, in Telugu. Say *"avunu"* → `saved`.
  Lakshmi garu's due stays 340.00.

### S07 · Two customers, two languages (owner) · J1

- Start language: Hindi. Phone 1, one sitting.
- Say: *"Khan bhai, ek Tata namak, cash."* → read-back **28.00** → *"haan"* → `saved`.
- Then: *"Ravi anna ki rendu Lays, appu lo raayandi."* → read-back **40.00**, credit, in Telugu → *"sare"* → `saved`.
- Expect: the draft is cleared between customers (`draft: null` after the first save, D19); nothing from Khan bhai's
  sale appears on Ravi anna's bill. Ravi anna's due becomes 40.00.

### S08 · Barge-in during the read-back · J2, J3

- Start language: Hindi. Phone 1.
- Say: *"Teen Maggi, cash."* While the agent reads back 42.00, cut in: *"Ruko, teen nahi, do."*
- Expect: `interrupted` within about 0.5 s; speaking stops at once and the last agent line is marked cut off; the
  draft changes to 2 × Maggi; new read-back **28.00**. Say *"haan"* → `saved` 28.00. A `commit` cancelled by the
  barge-in is never run (no second entry).
- Noisy run, extra check: a second person talks at normal volume about 2 m away during a read-back. No
  `interrupted` event, and the agent finishes.

### S09 · Unclear speech is asked again, never guessed · J3 (R15)

- Noisy run only. Start language: Hindi. Phone 1.
- Say the product clearly but swallow the quantity: *"…Maggi, cash."*
- Expect: the agent asks how many, as a normal question in the transcript. The draft's `qty` stays `null` and
  `missing` lists it until it's said clearly. No number is guessed.

### S10 · Yes, no and unclear in every language (R18)

- Four short runs, one per language (Hindi, Tamil, Telugu, English), owner on phone 1, each with one Lays, cash
  (read-back **20.00**). In each language:
  1. answer the read-back with a **no** word → nothing saved; the agent asks what to change;
  2. answer with something unclear (*"hmm"*, a cough) → nothing saved; the agent asks again;
  3. answer with a **yes** word → `saved` 20.00.
- Use a different yes and no word from the list in each run, so every word gets used across build days.

### S11 · New customer, owner (R17)

- Start language: Hindi. Phone 1.
- Say: *"Gopal bhaiya, ek Maggi, udhaar."*
- Expect: `lookup_customer` finds no match; the agent asks *"Gopal bhaiya is not in your records. New customer?"*
  in Hindi. Say *"haan"* → `add_customer`; the bill card shows a **New customer** tag (`is_new`), due 0.00,
  limit 500.00. Read-back **14.00**, credit → *"haan"* → `saved`. The owner's credit doesn't need approval.

### S12 · New customer, helper → owner approval (R17)

- As S11, but on phone 2 (helper).
- Expect: after the read-back and *"haan"*, the sale is held as `unknown_customer`; the owner's push shows the
  reason "New customer"; Approve → `saved` 14.00.

### S13 · Likely duplicate, then undo · (decided 4 Dec: same customer, items and total within 10 minutes)

- Phone 1. Run S01 (saved 48.00).
- Within 10 minutes say S01's line again: *"Do Maggi aur ek Lays, cash."*
- Expect: the agent asks before saving (*"Yeh entry abhi likhi thi, dobara likhun?"*). Say *"nahi"* → nothing saved.
- Then say: *"Pichhli entry hata do."*
- Expect: `undo_last` → `undone` with total 48.00; S01's sale shows as undone on Today; Maggi and Lays stock are
  back to the seed (a reversal entry, never a delete).

### S14 · Out of stock: warned, then allowed

- Start language: Hindi. Phone 1.
- Say: *"Ek kilo chawal, cash."*
- Expect: the agent warns that rice is out of stock and asks whether to write it anyway (*"Stock mein nahi hai,
  phir bhi likhun?"*). Say *"haan"* → read-back **60.00** → *"haan"* → `saved` with the stock warning. Rice stock
  shows -1 on the Stock tab.

### S15 · A payment received

- Start language: Hindi. Phone 1.
- Say: *"Meena didi ne do sau rupaye diye."*
- Expect: `record_payment` for 200.00; the agent says Meena didi's due is now **350.00**. The Credit tab shows
  350.00 for her and 200.00 received today.

## Results log (append newest at the bottom)

One line per scenario per run. Latency from the worker's recording (median / worst ms).

```
[YYYY-MM-DD] <build> <who> S<nn> quiet|noisy: pass|fail · median <ms> / worst <ms> · <note>
```
