# DIFF.md (`v3`): LTL Property & Ledger Gap Hardening Report

**Branch:** `feat/payment-ltl-v3` (branched from `feat/payment-ltl-v2` at `605b3bc`)  
**Hardening Commit:** `1c15f7e` (`feat(models,docs): harden LTL properties, ledger guards, mutants, and docs (v3)`)  
**Date:** 2026-12-08  

---

## Summary

Following an audit of `models/properties.pml`, `models/defs.pml`, `models/02_final.pml`, `models/participants.pml`, and `models/03_two_listings.pml`, **4 specification holes** (bugs that could pass all 13 SPIN checks) and **3 instrumentation/coverage subtleties** were fixed across the PROMELA models, LTL claims, mutation test suite, and project documentation. Two structural environment boundaries remain documented as explicit limitations.

---

## 1. Holes & Subtleties Fixed (Before vs. After)

| ID | Severity | Before (`feat/payment-ltl-v2`) | After (`feat/payment-ltl-v3` / `1c15f7e`) |
| :--- | :---: | :--- | :--- |
| **Hole 1 (`L5` vs. `L2`/`S5`)** | **High** | `L5` checked only `ticket_state == SETTLED \|\| ticket_state == REFUNDED`; a `confirm`/`confirm_timeout` bug sending `refund` instead of `payout` passed all 13 checks. | `L5` requires `(ticket_state == SETTLED && seller_bal == 1 && charge_status[sale_res_id] == CHG_PAID_OUT) \|\| (ticket_state == REFUNDED && charge_status[sale_res_id] == CHG_REFUNDED)` (and per listing `l` in `03_two_listings.pml`). |
| **Hole 2 (Timeout masking of spoofing)** | **High** | Nondeterministic `res_timeout` / `confirm_timeout` hid spoofed `cancel`, stale `charge_fail`, and spoofed `confirm`; `PaymentService()` `payout` did not check `charge_payer[r] == b`. | Added pre-state observers `OBS_CANCEL`, `OBS_CONFIRM`, and `OBS_CHARGE_FAIL` (`violation_bad_cancel` checked in `S2`, `violation_bad_confirm` in `S5`, `violation_stale_accept` in `S4`); `PaymentService()` `payout` enforces `b < N && ... && charge_payer[r] == b`. |
| **Hole 3 (`S7` buyer ownership)** | **Medium** | `LEDGER_OK` checked only total conservation (`SUM_BUYER_BAL + escrow + seller_bal == B0`) and `>= 0`; a wrong-buyer refund (`[1, 3]` vs. `[2, 2]`) passed `S7`. | Added `ALL_BAL_LE_INIT` (`balance[i] <= INIT_BAL` for `N = 2, 3, 4`) to `LEDGER_OK` in `defs.pml` and `03_two_listings.pml`. |
| **Hole 4 (`L4` unread `pay_resp`)** | **Medium** | `L4` (`stale_refund_pending > 0 -> <> stale_refund_pending == 0`) missed `charge_ok` replies left unread in `pay_resp` if `end_mkt:` omitted draining `pay_resp`. | `L4` requires `(stale_refund_pending > 0 \|\| (is_terminal && escrow > 0)) -> <> (stale_refund_pending == 0 && escrow == 0)` (using `all_terminal` in `03_two_listings.pml`). |
| **Subtlety A (Ghost trust)** | Low | `S1` did not cross-check post-payment states against `ever_paid && sale_count == 1`; `OBS_RESERVE_GRANT` omitted `current_res_id != NO_RES`. | `S1` checks `(PAID \|\| DELIVERED \|\| SETTLED \|\| REFUNDED) -> (ever_paid && sale_count == 1)`; `OBS_RESERVE_GRANT` checks `current_res_id != NO_RES`. |
| **Subtlety B (Duplicate `charge`)** | Low | Duplicate `charge(b, r)` for an already-charged `r` silently returned `charge_fail` without setting a violation flag. | `PaymentService()` flags `charge_status[r] != CHG_NONE` with `violation_dup_settlement = true` (caught by `S6`) before replying `charge_fail`. |
| **Subtlety D (`S3` fields)** | Low | `S3` checked `!ever_paid && !ever_delivered && current_buyer == NO_BUYER` on `WITHDRAWN`, omitting `current_res_id` and `seller_bal`. | `S3` adds `current_res_id == NO_RES && seller_bal == 0` inside the `WITHDRAWN` invariant. |

---

## 2. File-by-File Changes (`1c15f7e`)

| File | Summary of Changes |
| :--- | :--- |
| [`models/defs.pml`](../models/defs.pml) | Added `ALL_BAL_LE_INIT` to `LEDGER_OK`; added `violation_bad_cancel`, `violation_bad_confirm`, `OBS_CANCEL`, `OBS_CONFIRM`, `OBS_CHARGE_FAIL`; tightened `OBS_RESERVE_GRANT()`. |
| [`models/properties.pml`](../models/properties.pml) | Tightened `S1`, `S2`, `S3`, `S4` (comments), `S5`, `S6` (comments), `S7` (comments), `L4`, and `L5`. |
| [`models/02_final.pml`](../models/02_final.pml) | Wired `OBS_CANCEL`, `OBS_CONFIRM`, `OBS_CHARGE_FAIL` in `Marketplace()`; added duplicate-`charge` violation check and `b < N && ... && charge_payer[r] == b` in `PaymentService()` `payout`. |
| [`models/04_no_atomic.pml`](../models/04_no_atomic.pml) | Mirrored all `02_final.pml` observer and `PaymentService()` fixes so the atomicity cross-check stays in lockstep. |
| [`models/01_naive.pml`](../models/01_naive.pml) | Wired `OBS_CANCEL`, `OBS_CONFIRM`, and `OBS_CHARGE_FAIL` in `Marketplace()` while leaving all `[BUG-1]`–`[BUG-5]` defects intact. |
| [`models/03_two_listings.pml`](../models/03_two_listings.pml) | Mirrored `ALL_BAL_LE_INIT`, `OBS_*`, duplicate-`charge` check, `payout` `charge_payer[r] == b`, and tightened `S1`, `S2`, `S3`, `S5`, `L4`, `L5` across listings `0` and `1`. |
| [`scripts/m3_evidence.sh`](../scripts/m3_evidence.sh) | Added Mutants **I–M** (expanding the suite from 19 to 25 checks). |
| [`scripts/run_checks.sh`](../scripts/run_checks.sh) | Added `pan.exe` to `cleanup()` for Windows MinGW builds. |
| [`docs/m1_architecture_and_marketplace.md`](m1_architecture_and_marketplace.md) | Added new `OBS_*` hooks to §1.1/§2.1; replaced Assumption 3 `atomic` justification in §3.2 with Lipton's reduction argument and `04_no_atomic.pml`. |
| [`docs/m3_ltl_and_counterexamples.md`](m3_ltl_and_counterexamples.md) | Updated §2.1–2.3 (formulas, observers, Mutants I–M), §4 (`PaymentService`), §5.2 (`S7`), §6 (SPIN status), and §7.3 (documented boundaries). |
| [`CODE.md`](../CODE.md) | Synced §4.4–4.6 (`ALL_BAL_LE_INIT`, observers), §6.1–6.2 (`charge`, `payout`), and §9.2–9.4 (formulas, Mutants I–M). |
| [`DIFF.md`](../DIFF.md) | Added Section 9 summarizing the Dec 8 gap-hardening pass and teammate handoff commands. |

---

## 3. New Mutation Tests (`scripts/m3_evidence.sh`)

| Mutant | Fault Injected into `02_final.pml` | Expected Catch |
| :--- | :--- | :--- |
| **I** (Hole 1) | `confirm_timeout` sends `pay_req ! refund(current_buyer, current_res_id)` instead of `payout` | `L5` violated (`K = 1`) |
| **J** (Hole 2) | `confirm` drops `b == current_buyer` check | `S5` violated and `S6` violated (`K = 1`) |
| **K** (Hole 2) | `cancel` drops `b == current_buyer && r == current_res_id` check | `S2` violated (`K = 1`) |
| **L** (Hole 3) | `refund` drops `charge_payer[r] == b` and credits `balance[1 - b]++` | `S7` violated (`K = 1`) |
| **M** (Hole 4) | `end_mkt:` omits the `pay_resp` drain handler | `L4` violated (`K = 1`) |

Together with Mutants **A–H, H2** and Witnesses **W1–W7**, `scripts/m3_evidence.sh` runs **25 checks**.

---

## 4. SPIN Verification Status & Teammate Handoff

### Already Verified After Hardening (SPIN 6.5.1, `-DCOLLAPSE`, `N = 2`)
* **`models/02_final.pml` (`K = 1`):** **13 / 13 pass** (`0 errors`; `deadlock` & `S1,S2,S4,S5,S6,S7`: `164,029` states; `S3`: `195,452`; `L1`: `194,933`; `L2`: `203,795`; `L3`: `279,127`; `L4`: `280,353`; `L5`: `229,795`).
* **`models/02_final.pml` (`K = 2`, spot checks):** `deadlock`, `S1`, `S2`, `S5`, `S7` pass at `12,427,383` states (`0 errors`), and `L5` passes at `16,058,577` states (`0 errors`).
* **`models/04_no_atomic.pml` (`K = 1`, partial):** `deadlock`, `S1`, `S2`, `S5`, `S7` pass at `10,003,443` states (`0 errors`), and `L4` passes at `17,170,685` states (`0 errors`).

### Remaining Verification Handed Off to Teammate
Because `results/metrics_final.csv`, `results/m3/`, and `trails/01_naive_*.trail` predate commit `1c15f7e`, run the following from the repository root to refresh all artifacts:

```bash
# 1. Full K=2 suite on 02_final.pml, plus K=1 cross-checks on 04_no_atomic.pml and 03_two_listings.pml
bash scripts/run_checks_final.sh models/02_final.pml
K=1 bash scripts/run_checks_final.sh models/04_no_atomic.pml
K=1 bash scripts/run_checks_final.sh models/03_two_listings.pml deadlock

# 2. Mutants A-M and witnesses W1-W7 (expect 25 OK, 0 UNEXPECTED)
bash scripts/m3_evidence.sh

# 3. Regenerate BFS shortest counterexample trails on updated 01_naive.pml
for p in S1 S4 S5 S7; do
  spin -a models/01_naive.pml && gcc -O2 -DSAFETY -DBFS -o pan pan.c && ./pan -N $p
  mv 01_naive.pml.trail trails/01_naive_${p}.trail
done
```

---

## 5. Remaining Documented Limitations

* **Seller `withdraw` reachability in `S3`:** `Seller()` only sends `withdraw` when `ticket_state == AVAILABLE` and blocks on `seller_ch ? reply` before it can ever send `deliver`. Thus `withdraw` arriving in `RESERVED`, `PAID`, or `REFUNDED` is exercised, while `withdraw` arriving in `DELIVERED` or `SETTLED` is unreachable in the participant model (`docs/m3_ltl_and_counterexamples.md` §7.3).
* **Aggregate escrow/refund counters (`L3`, `L4`):** `escrow == 0` and `stale_refund_pending == 0` prove per-charge completion only because `K` finitely bounds total reservations (`K = 2`).
