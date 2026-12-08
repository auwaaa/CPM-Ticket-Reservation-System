# DIFF.md: What M3 Changed on `feat/payment-ltl-v2`

**Author:** Truong Thien Nhan (M3) · **Date:** 6 December 2026
**Branch:** `feat/payment-ltl-v2` (starts from `main` at `9bf3717`) · **Change commit:** `e6e7b56`
**Status:** not merged. The leader reviews and decides.

---

## 1. Summary

* **Why:** the teacher's report feedback says atomic sections hide interleavings, so they must
  be **as small as possible and justified**, and she will **re-run our results herself**.
* **What I did:** justified every atomic block I own, tested by experiment whether our atomic
  blocks hide any error (they don't), and rewrote my report section (requirements, properties,
  verification evidence) so it can be pasted into the final report.
* **What did NOT change:** the protocol logic, the 12 LTL formulas and the default verified
  model. **All existing numbers stay valid:** `results/metrics_final.csv`, the trails in
  `trails/` and `results/`, and the scalability results. Nobody has to re-run anything unless
  M2 decides to switch the participants (§5).
* **Scope:** I only changed M3's own files and `[M3]`-tagged lines. Items for other members are
  listed in §6 as suggestions, not done.

## 2. The Problem in Plain Words

`atomic { ... }` lets one process run several steps while all other processes wait. That
removes interleavings, so SPIN checks fewer orderings. A second effect we confirmed on SPIN
6.5.1: **the LTL claims cannot see the states inside an atomic block.** A block
`atomic { x = 1; x = 0 }` passes `[] (x == 0)`, while the same two statements without `atomic`
fail it.

Each atomic block therefore needs a reason. The standard reason is **Lipton's reduction
theorem** (1975): a block may be made atomic if it is
"receive first → **at most one** action that other processes can see → sends last".

| Our atomic blocks | Shape | Covered by the theorem? |
| :--- | :--- | :--- |
| Marketplace handlers (`[M3]` lines) | receive from its own channel → one `d_step` → sends on its own channels | **yes** |
| PaymentService handler (M3) | receive `pay_req` → one ledger `d_step` → send `pay_resp` | **yes** |
| Buyer / Seller "check state → send → wait" (M2) | reads global `ticket_state` **and** sends on shared `mkt_req` (two visible actions) | **no**, so it was checked by experiment instead (§4) |

Before this change, our documents justified the handler blocks with "Assumption 3". That is not
enough: Assumption 3 only says the Marketplace does not interleave **with itself**. It does not
say the other processes may not run in the meantime.

## 3. File-by-File Changes

### 3.1 `models/02_final.pml` (+27 / −3): comments and one optional switch

1. **File header, `[M3]` paragraph:** the old justification ("Assumption 3 / FR-2 made
   explicit") is replaced by the reduction argument, the bounded-channel caveat, and a
   pointer to the cross-check model.
2. **PaymentService comment:** explains its two levels of atomicity:
   * `d_step` per ledger transfer = Assumption 7 (a bank transaction has no half-done state);
   * `atomic` per request = reduction argument (receive → one `d_step` → send).
3. **Optional switch in the M2 include line** (flagged `[M3]`):

   ```c
   #ifdef SPLIT_PARTICIPANTS
   #include "participants_split.pml"
   #else
   #include "participants.pml"     /* default: exactly as before */
   #endif
   ```

   Without `-DSPLIT_PARTICIPANTS` the model is **identical to before**. I checked this: K = 1
   still gives 164,029 states.

No protocol line was changed.

### 3.2 `models/01_naive.pml` (+6)

* The same optional switch as in `02_final.pml`, so the naive model can follow if M2 switches.
* One header sentence: the naive model's atomic handlers are justified like the final model's.

The default build is unchanged. All four trails in `trails/` still replay, ending at
54 / 44 / 44 / 38 steps as before.

### 3.3 `models/properties.pml` (+10 / −2): comments only, formulas unchanged

* Header: "every reachable state" means **every state between atomic blocks**, and every
  property has been shown to fail on some faulty model (so none passes vacuously).
* S2 comment: the model has only one `current_buyer`, so "two holders at once" cannot be
  represented. S2 checks that no grant ever overwrites a holder.

### 3.4 `models/participants_split.pml` (new, 79 lines): a proposal for M2

Same Seller and Buyer as `participants.pml` (same choices, flags, bounds and spoofing). The
only difference is where atomic blocks end, so that **each block contains at most one action
other processes can see**:

```c
:: atomic { (attempts < K && ticket_state == AVAILABLE) -> attempts++ };  /* read the state      */
   mkt_req ! reserve(id, NO_RES);                                          /* send: its own step  */
   atomic { buyer_ch[id] ? reply, tmp_r; ...decide, maybe send cancel... } /* receive own reply   */
```

It is **not used** unless you build with `spin -a -DSPLIT_PARTICIPANTS`. M2 decides (§5).

### 3.5 `models/04_no_atomic.pml` (new, 247 lines): the atomicity cross-check

A copy of the final model with **no atomic at all**, except in `init`, where it only starts the
processes. `d_step` is kept only where one logical change happens at once: a listing
transition together with its ghost update, and a ledger transfer. Same `defs.pml`, same
`properties.pml`, same protocol logic.

* If `02_final.pml`'s protocol logic ever changes, this file must be updated to match.
* Run it with the normal script at K = 1 (K = 2 does not fit in memory):
  `K=1 bash scripts/run_checks_final.sh models/04_no_atomic.pml`

### 3.6 `CODE.md` (3 lines)

* Marketplace handler notes: the `atomic` bullet now gives the reduction argument instead of
  "Assumption 3".
* **Q-B11** ("Do the atomic blocks hide bugs?"): the old answer said the blocks are "purely
  local". That was wrong for the participant blocks. The new answer gives the evidence of §4.
* **Q-I2** table: the `atomic` / `d_step` row is updated to match.

### 3.7 `docs/m3_ltl_and_counterexamples.md` (rewritten, report-ready)

It now follows the teacher's four report parts and can be pasted into the final report:

| § | Content | Report part |
| :--- | :--- | :--- |
| 1 | **Final FR-1 … FR-13** and **assumptions A1 … A9** (changes marked) | 1 |
| 2 | Ghost variables, the 12 formulas, which faulty model breaks each property | 1, 3 |
| 3 | **Atomic sections:** inventory of every block in the model, the reduction argument, cross-check results | 2 |
| 4 | PaymentService design decisions | 2 |
| 5 | **S4, S7, L3 in detail** (requirement, formula, how verified, result) | 3 |
| 6 | Summary of all results, commands to reproduce | 3 |
| 7 | Discussion: findings, impact of assumptions, limitations | 4 |
| 8 | Naive model and counterexamples | 3 |
| 9 | Notes for teammates (**not** for the report) | none |

**Changes to the requirements** (§1 of that doc), relative to the proposal:

| ID | Change |
| :--- | :--- |
| FR-2 | "single sequential Marketplace process; the other processes keep running meanwhile" (no longer worded as atomicity) |
| FR-3 | replies are also sent after the listing is final; checked by the **deadlock check** |
| FR-6 | the Marketplace sends `charge` itself; there is no "pay" command |
| FR-8 | cancel/timeout do **not** refund; a late successful charge is refunded by FR-9 |
| FR-11 | payout names the sale's `(b, r)` |
| **FR-13 (new)** | the payment service's rules (charge or decline; settle only a held charge, once, refund to the payer; always answer). S6 and S7 rely on it; before, it was only an assumption |
| A3 | reworded like FR-2 |
| A6 | timeouts are untimed (may fire at any moment) |
| **A8 (new)** | participants read the listing state directly (abstraction of a status page) |
| **A9 (new)** | weak fairness for liveness (SPIN `-f`, per process) |

## 4. Evidence (all runs on SPIN 6.5.1, `-DCOLLAPSE`)

### 4.1 Do the atomic blocks hide an error?

| Build | Atomic kept | N = 2, K = 1 | N = 2, K = 2 |
| :--- | :--- | :--- | :--- |
| `02_final.pml` (default, unchanged) | all | 164,029 states, 13 / 13 pass | 12,427,383 states, 13 / 13 pass |
| `02_final.pml -DSPLIT_PARTICIPANTS` | handlers only | 226,815 states, deadlock-free | 16,993,773 states, **13 / 13 pass** |
| `04_no_atomic.pml` | none | 9,648,423 states, **13 / 13 pass** | too large |

**Answer: no.** Removing all atomic blocks (K = 1) or the participants' unjustified ones
(K = 2) changes no result. The atomic blocks only make K = 2 affordable: without them, K = 1
already needs 59 times more states.

Split build at K = 2, liveness details: L1 22.5 M states, L2 20.4 M, L3 31.0 M (2.5 GB,
19 min), L4 31.7 M (2.6 GB, 14 min), L5 19.4 M. All 0 errors.

**K = 1 alone is not enough.** With one attempt per buyer, the ABA scenario behind S4 cannot
happen. A copy with BUG-2 injected passes S4 at K = 1, with exactly the same state count. At
K = 2 the same bug is found after 49 states (split build) and 245 states (no-atomic).

### 4.2 Can every property actually fail?

Mutants are copies of `02_final.pml` with one injected fault. Since the update of 7 December
(§8) they are rebuilt and checked by `scripts/m3_evidence.sh`, described in the M3 doc §2.3.

| Property | Broken by |
| :--- | :--- |
| S1, S4, S5, S6, S7, L2, L3, L4 | naive model (BUG-1 … BUG-5) |
| S2 | mutant D: reserve accepted without checking `AVAILABLE` (fails after 9 states) |
| S3 | mutant E: withdraw accepted in any non-final state (fails after 12 states) |
| L1 | mutant H: no `res_timeout` **and** payment may lose a charge (fails after 201 states) |
| L5 (and L2) | mutant F: no `delivery_timeout` |

### 4.3 How the assumptions shape the results (for report part 4)

* No `delivery_timeout` → L2 and L5 **fail**: they depend on the timeout assumption (A6).
* No `res_timeout` → L1 still **holds**, because the payment service always answers (A4).
* Payment may lose a charge, but the timeout is kept → L1 **holds** (the timeout rescues it).
* Lost charge **and** no timeout → L1 **fails**. So L1 needs A4 **or** the timeout.

## 5. Decision for M2 (Uy): participant atomic blocks

Your participant blocks are the only atomic blocks the theorem does not cover. Two options:

| | (a) Make the split version the default | (b) Keep `participants.pml` |
| :--- | :--- | :--- |
| What changes | copy `participants_split.pml` over `participants.pml`, or make the switch the default | nothing |
| Report argument | every atomic block is covered by the theorem | participant blocks are justified by experiment (§4.1) |
| Cost | M4 re-runs the 13 checks and the scalability sweep (state counts change); M3 regenerates the naive trails; numbers in docs and slides change | none |

Both are defensible; (a) matches the teacher's wording ("as small as possible") more closely.
Either way, please explain the participant blocks in your report section with the reduction
argument and the evidence in §4.1, not with "atomicity is suspended at the receive".

## 6. Suggestions for Other Members (not done by me)

* **M1 (Khang):** your §3.2 justifies the handler `atomic` blocks with Assumption 3. Please
  point to the reduction argument instead (M3 doc §3.3). FR-1 says "ticker" instead of "ticket".
* **M4 (Kiet):**
  * your report names `run_checks_simple.sh`, but the committed script is
    `run_checks_final.sh` (default CSV `metrics_simple.csv`);
  * `results/metrics_final.csv` has 5 empty rows;
  * the report should cite one trail set: `trails/` (shortest, BFS) or `results/` (DFS);
  * optional: add the K = 1 run of `04_no_atomic.pml` to the metrics.
* **Leader:** the final FR list is in M3 doc §1.1. If the report keeps the proposal's FR-1 …
  FR-12, it still needs at least the FR-8 money sentence and FR-13, because S6 and S7 depend on
  them.

## 7. How to Check My Changes Yourself

From the repository root (WSL or Git Bash with `spin` and `gcc`):

```bash
git fetch && git checkout feat/payment-ltl-v2
git diff 9bf3717 e6e7b56 --stat                       # the 7 files of this change

# 1. Default model unchanged (K=1 is fast: expect 164029 states, errors=0)
K=1 bash scripts/run_checks_final.sh models/02_final.pml deadlock

# 2. Cross-check model (expect 9648423 states, errors=0; about 40 s, 0.6 GB)
K=1 bash scripts/run_checks_final.sh models/04_no_atomic.pml deadlock

# 3. Split build (expect 226815 states at K=1)
spin -a -DK=1 -DSPLIT_PARTICIPANTS models/02_final.pml
gcc -O2 -DSAFETY -DNOCLAIM -DCOLLAPSE -o pan pan.c && ./pan

# 4. Trails still replay (expect: trail ends after 54 / 44 / 44 / 38 steps)
for p in S1 S4 S5 S7; do spin -t -k trails/01_naive_$p.trail models/01_naive.pml | grep "trail ends"; done

# 5. Mutants and witness claims (about 1 minute; expect "19 OK, 0 UNEXPECTED")
bash scripts/m3_evidence.sh
```

The script writes logs to `results/`. Delete the new `*.log` files afterwards if you don't
want to commit them.

## 8. Update of 7 December: second check against the teacher's list

I went through the teacher's email point by point again for my part (requirements, properties,
payment service, verification evidence). Four gaps were found and fixed. Protocol, formulas and
the default model are still unchanged, so all earlier numbers stay valid.

| Teacher's point | Gap | Fix |
| :--- | :--- | :--- |
| Part 1: "main concurrency challenges" | The M3 doc did not say which property checks which hazard. | New M3 doc §1.3: the proposal's five hazards → FRs → properties → the bug or mutant that shows each one. |
| Part 2: "interaction between processes, synchronisation mechanisms" | The payment service section did not explain its channels. | M3 doc §4: why it is a separate process, `pay_req` / `pay_resp` (buffered, capacity 2), matching on `(b, r)`, `nfull` in the timeout handlers. §3.3 also said `pay_req` is always guarded with `nfull`; only the timeout handlers are, and the sentence now says so. |
| Part 3: "I will independently check these results" | The mutants and witness claims existed only on my laptop, so the teacher could not re-run them. | New `scripts/m3_evidence.sh` rebuilds 9 mutants and 7 witness claims from the current `02_final.pml` and checks them (19 / 19 as expected). The output is in `results/m3/evidence.txt`. |
| Part 3: same | The cross-check numbers had no saved SPIN output. | `results/m3/` now holds the raw logs: `04_no_atomic.pml` at K = 1 (re-run from the committed file) and the split build at K = 2. See `results/m3/README.md`. |
| Part 3: "model configurations" | Not stated in one place. | M3 doc §6 now opens with the base configuration (N, K, balances, channel sizes, SPIN flags). |

**Small things.** S7 in §5.2 now gives its state count. §8 explains why the replay prints one
step more than the trail length (for S7, `pan` says depth 37 and `spin -t` says 38). Re-running
the breadth-first search reproduces `trails/01_naive_S7.trail` byte for byte.

**For M4 (Kiet):** `results/m3/` is a new folder. Nothing else under `results/` changed.

## 9. Update of 8 December: Property & Ledger Gap Hardening

An audit of `models/properties.pml` (`local_report/LTL_Properties_Gaps_and_Holes_Report.md`) identified four gaps where a faulty handler or ledger transfer could still pass all 13 checks, plus three ghost-instrumentation subtleties. All were closed across `defs.pml`, `properties.pml`, `02_final.pml`, `01_naive.pml`, `04_no_atomic.pml`, `03_two_listings.pml`, and `scripts/m3_evidence.sh`:

| Hole / Subtlety | Fix applied |
| :--- | :--- |
| **Hole 1 (`L5` vs. `L2`):** `SETTLED` did not require seller payout | `L5` now requires `ticket_state == SETTLED && seller_bal == 1 && charge_status[sale_res_id] == CHG_PAID_OUT` (and `CHG_REFUNDED` on `REFUNDED`). |
| **Hole 2 (Timeout masking of spoofing):** unauthorized `cancel`, `confirm`, or stale `charge_fail` mimicked `res_timeout`/`confirm_timeout`; `payout` did not check `charge_payer[r] == b` | Added `OBS_CANCEL`, `OBS_CONFIRM`, `OBS_CHARGE_FAIL` + `violation_bad_cancel` (`S2`) and `violation_bad_confirm` (`S5`); added `b < N && ... && charge_payer[r] == b` to `PaymentService()` `payout`. |
| **Hole 3 (`S7` sum vs. ownership):** `LEDGER_OK` allowed one buyer's refund to enrich another buyer | Added `ALL_BAL_LE_INIT` (`balance[i] <= INIT_BAL`) to `LEDGER_OK`. |
| **Hole 4 (`L4` unread `pay_resp`):** omitting `end_mkt:`'s `pay_resp` drain left `stale_refund_pending == 0` | `L4` now requires `(stale_refund_pending > 0 \|\| (is_terminal && escrow > 0)) -> <> (stale_refund_pending == 0 && escrow == 0)`. |
| **Subtleties (`S1`, `S3`, `S6`, `OBS_RESERVE_GRANT`):** ghost cross-checks & duplicate `charge` | `S1` cross-checks post-payment states against `ever_paid && sale_count == 1`; `S3` checks `current_res_id == NO_RES && seller_bal == 0`; `OBS_RESERVE_GRANT` checks `current_res_id != NO_RES`; `PaymentService()` flags duplicate `charge(b, r)` via `violation_dup_settlement` (`S6`). |
| **Mutation tests:** proof that Holes 1–4 fail when broken | Added Mutants I–M to `scripts/m3_evidence.sh` (now 25 checks total). |

### Verification Status & Teammate Handoff

Already verified in SPIN 6.5.1 (`-DCOLLAPSE`, `N = 2`) after the edits:
* `models/02_final.pml` at **K = 1**: **13 / 13 pass** (`0 errors`; safety `164,029` states, `S3` `195,452`, `L1` `194,933`, `L2` `203,795`, `L3` `279,127`, `L4` `280,353`, `L5` `229,795`).
* `models/02_final.pml` at **K = 2** (spot checks): `deadlock`, `S1`, `S2`, `S5`, `S7` pass at `12,427,383` states (`0 errors`), and `L5` passes at `16,058,577` states (`0 errors`).
* `models/04_no_atomic.pml` at **K = 1** (partial): `deadlock`, `S1`, `S2`, `S5`, `S7` pass at `10,003,443` states (`0 errors`), and `L4` passes at `17,170,685` states (`0 errors`).

**Remaining runs handed off to teammate** (since `results/metrics_final.csv`, `results/m3/`, and `trails/01_naive_*.trail` predate this Dec 8 update):

```bash
# 1. Full K=2 verification + metrics on 02_final.pml (and K=1 on 04_no_atomic.pml / 03_two_listings.pml)
bash scripts/run_checks_final.sh models/02_final.pml
K=1 bash scripts/run_checks_final.sh models/04_no_atomic.pml
K=1 bash scripts/run_checks_final.sh models/03_two_listings.pml deadlock

# 2. Mutants A-M and witnesses W1-W7 (expect 25 OK, 0 UNEXPECTED)
bash scripts/m3_evidence.sh

# 3. Regenerate BFS shortest trails on updated 01_naive.pml
for p in S1 S4 S5 S7; do
  spin -a models/01_naive.pml && gcc -O2 -DSAFETY -DBFS -o pan pan.c && ./pan -N $p
  mv 01_naive.pml.trail trails/01_naive_${p}.trail
done
```

## 10. Update of 8 December (M3): follow-up on v3

Written by Nhan (M3) after reviewing the v3 changes. I changed no model or property; I re-ran
everything on v3 and brought the M3 outputs and the M3 doc up to date.

**Review of the v3 holes.** I applied mutants I–M to the v2 model (`605b3bc`) and ran all 13
checks at K = 1:

| Mutant | Hole | On v2 | Verdict |
| :--- | :--- | :--- | :--- |
| I: `confirm_timeout` refunds instead of paying out | 1 | passes all 13 | real hole, fixed by the new L5 |
| J: confirm without `b == current_buyer` | 2 | passes all 13 | real hole, fixed by the new S5 / S6 |
| K: cancel without the `(b, r)` check | 2 | passes all 13 | real hole, fixed by the new S2 |
| L: refund credits the wrong buyer | 3 | passes all 13 | real hole, fixed by the new S7 (partly, see M3 doc §7.3) |
| M: no `pay_resp` drain at the end | 4 | **L3 and L4 already violated** | not a hole; the new L4 only overlaps with L3 |

**Re-runs on v3 (all pass, all saved in `results/m3/`):**

| Run | Result |
| :--- | :--- |
| `02_final.pml`, K = 2, 13 checks | 13 / 13; same state counts as before except L4 (23,757,643) and L5 (16,058,577) |
| `scripts/m3_evidence.sh` | 25 / 25 as expected |
| `04_no_atomic.pml`, K = 1, 13 checks | 13 / 13 (deadlock 10,003,443 states) |
| split build, K = 2, 13 checks | 13 / 13 (deadlock 16,993,773 states; largest L4: 32,413,817, 2.6 GB) |
| naive model, K = 1, 13 checks | same verdicts as v2 |

**Changed files:**
* `trails/01_naive_S*.trail`: regenerated (the old ones no longer replay on the v3 naive
  model). S1, S4, S7 have the same length as before. S5 is now 39 steps instead of 43,
  because the new confirm observer reports the spoofed confirm before the payout happens.
* `results/m3/`: all outputs replaced by v3 runs, plus `02_final_K2.csv`, and a new README.
* `docs/m3_ltl_and_counterexamples.md`:
  - §2.1 says plainly why observers can never fire in the final model.
  - §2.3 explains how mutants I–L improved the properties, and corrects the Hole 4 story.
  - §1.3, §3.4, §6 and §8 have v3 numbers.
  - The "left to a teammate" sentence is removed.
  - §7.3 has a new limitation on S7.
  - §9 has updated notes for teammates.

**Still open (not M3):** `results/metrics_final.csv` L4 and L5 rows, and the DFS trails in
`results/*.trail` (M4); `03_two_listings.pml` not re-run since v3 (M2); `docs/DIFF.md` still
calls Hole 4 a hole (leader).
