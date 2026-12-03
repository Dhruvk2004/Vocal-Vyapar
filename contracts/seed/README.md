# contracts/seed/: the demo shop (contract 5, owner: Khushbu)

`demo_shop.json` is the one source for the demo shop's names and numbers. Prompts, fixtures, test scenarios
and the demo script use exactly these names (contract 5). Shared file: change it by PR, approved by every
role it affects (AGENTS.md rule 1).

- **Shop:** Sharma Kirana Store, id `shop-demo`, join code `K7M2QX`, default credit limit 500.00 for a new
  customer, days counted in `Asia/Kolkata`.
- **Owner:** linked by Firebase uid only (R21), never by email. No name here: everyone's name, the owner's
  included, is asked once in the app at first sign-in and stored in the database (`GET /me`, `PUT /me`).
  Helpers aren't in the seed: they sign up and join with the code.
- **Customers:** opening due and credit limit. **Products:** list price, opening stock and reorder level.
  Money is a 2-place decimal string, stock a whole number.
- **Aliases:** what people may say, in four groups: `latin` (English, Hinglish and romanised Tamil/Telugu),
  `hi` (Devanagari), `ta` (Tamil script) and `te` (Telugu script). The lookups compare them after Unicode
  NFKC, case folding and space folding; no alias may point to two customers or two products. The display
  `name` also counts as an alias.
- **Ids** are fixed: `c-meena`, `p-parleg` and `p-water-1l` are used by the contract 1 fixture and the
  agent's tests.

Why these numbers: Meena didi at 550.00 of 600.00 makes the fixture's 90.00 credit go over her limit (the
approval scene). Khan bhai at 210.00 of 250.00 matches the app's approval sample. Parle-G at 9 leaves 4 after
the fixture's 5, below its reorder level of 10 (the low-stock warning). Rice at 0 shows "out" on Stock.

Loading it into the database (`python -m app.seed load|reset`) comes with backend PR 3. `reset` puts the
shop back to exactly this before every scenario and every take.

`backend/tests/test_seed_file.py` checks the file: unique ids, the fixture's ids, money and code formats,
all four alias groups in the right script, no alias shared by two customers or two products, and the demo
story above.
