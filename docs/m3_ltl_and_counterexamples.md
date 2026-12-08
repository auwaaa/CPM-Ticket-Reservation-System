# M3 Section: Requirements, Properties, Payment Service and Verification Evidence

**Author:** Truong Thien Nhan (M3, `10423085`)
**Models:** [`defs.pml`](../models/defs.pml), [`properties.pml`](../models/properties.pml), [`02_final.pml`](../models/02_final.pml), [`01_naive.pml`](../models/01_naive.pml), [`04_no_atomic.pml`](../models/04_no_atomic.pml), [`participants_split.pml`](../models/participants_split.pml)
**Toolchain:** SPIN 6.5.1 and 6.5.2, GCC, base configuration `N = 2` buyers, `K = 2` attempts per buyer

This text is written to be pasted into the final report. It follows the structure the
teacher asked for:

| Report part | Paragraphs here |
| :--- | :--- |
| 1. System description, final FRs and assumptions, properties | §1, §2 |
| 2. PROMELA model: modelling decisions, synchronisation, **atomic sections** | §3, §4 |
| 3. Verification: 2–3 properties in detail, summary of all results | §5, §6 |
| 4. Critical discussion | §7 |

§8 (counterexamples) supports §5 and §6. §9 is for teammates only, not for the report.

---

## 1. Final Functional Requirements and Assumptions

### 1.1 Functional requirements

The list below is the **final** version, aligned with the verified model. Changes from the
proposal are marked *(changed)* or *(new)*.

| ID | Requirement |
| :--- | :--- |
| FR-1 | A new listing starts in `AVAILABLE` with no buyer and no reservation id. |
| FR-2 *(changed)* | The Marketplace is a single sequential process. It takes one command, payment result or timeout at a time and finishes the resulting state change before taking the next. The other processes keep running in the meantime. |
| FR-3 *(changed)* | Every user command gets exactly one reply (accepted or rejected), also after the listing has reached a final state. |
| FR-4 | `reserve(b)` succeeds only in `AVAILABLE`. It creates a fresh, strictly increasing reservation id `r`, records `(b, r)` as the active reservation and replies `reserve_ok(r)`. If several buyers compete, the first request processed wins and the others are rejected. |
| FR-5 | `withdraw` succeeds only in `AVAILABLE`. `WITHDRAWN` is final. |
| FR-6 *(changed)* | When a reservation `(b, r)` is accepted, the Marketplace itself sends `charge(b, r)` to the payment service (there is no separate "pay" command) and the reservation timer starts. |
| FR-7 | A `charge_ok(b, r)` that arrives in `RESERVED` and matches the active `(b, r)` moves the listing to `PAID` and starts the delivery deadline. |
| FR-8 *(changed)* | In `RESERVED`, the listing returns to `AVAILABLE` on a matching `charge_fail`, a matching `cancel`, or the reservation timeout. Cancel and timeout do **not** refund by themselves: if the charge for `r` still succeeds, its `charge_ok` is late and is refunded by FR-9. A `cancel` that does not match the active `(b, r)` is rejected. |
| FR-9 | A `charge_ok(b, r)` that does not match the active reservation (late or stale) never changes the listing; the Marketplace immediately sends `refund(b, r)`. |
| FR-10 | In `PAID`, the seller's `deliver` and the delivery deadline race; the first one processed decides (`DELIVERED`, or `REFUNDED` with `refund` to the buyer). A later `deliver` is rejected. |
| FR-11 | In `DELIVERED`, the winning buyer's `confirm(b, r)` or the confirmation timeout, whichever is processed first, moves the listing to `SETTLED` and sends `payout(b, r)` for the sale's charge. A later `confirm` is rejected. |
| FR-12 | Each buyer tries at most `K` reservations, so the model is finite. |
| FR-13 *(new)* | **Payment service.** (a) `charge(b, r)` either moves 1 unit from buyer `b` to escrow and answers `charge_ok`, or is declined (`charge_fail`) and moves nothing; a reservation id is charged at most once. (b) `payout` and `refund` move the unit of a **held** charge out of escrow, to the seller or back to the buyer who paid it, at most once per charge. A payout or refund of a charge that is not held is rejected and moves no money. (c) Every request is answered. |

FR-13 makes the payment service's behaviour a requirement. In the proposal it was only an
assumption, although properties S6 and S7 depend on it.

### 1.2 Assumptions

| # | Assumption | Effect on the results |
| :--- | :--- | :--- |
| A1 | Channels are bounded FIFO queues; no loss, duplication or reordering. | Lost or duplicated messages are not analysed. |
| A2 | Faults are limited to: declined charge, buyer cancels or abandons, seller withdraws, seller never delivers. | Other faults (crashes, fraud) are out of scope. |
| A3 *(changed)* | The Marketplace finishes one event before it takes the next (it never interleaves with itself). This does **not** mean that the other processes stop meanwhile. | Matches FR-2; does not by itself justify `atomic` (see §3). |
| A4 | The payment service eventually answers every request. | Together with A6, guarantees L1 (§7.2). |
| A5 | Price is 1 unit; no cancellation after `PAID`. | |
| A6 *(changed)* | Timeouts are untimed: a timeout may fire at any moment while its state lasts, including immediately. | Every timing is explored, which is sound for safety. L2 and L5 depend on it (§7.2). |
| A7 | Each ledger transfer is one indivisible step (a bank transaction). | Justifies the ledger `d_step`s. |
| A8 *(new)* | Buyers and the seller decide which request to send by looking at the listing's state (in the model they read `ticket_state` and `current_buyer`; in reality, a status page). The Marketplace never trusts this view and re-checks every request. | A request can always arrive "too late"; all of these cases are explored. |
| A9 *(new)* | Liveness is checked under weak fairness: a process that stays able to move eventually moves (SPIN `-f`, per process). | Rules out runs where one process is ignored forever. |

### 1.3 Concurrency challenges and the properties that check them

The Marketplace handles one message at a time, but buyers, the seller and the payment service
run independently and talk to it over buffered channels. Every message can be delayed while
other things happen. The proposal (§5) names five resulting hazards. Each one is covered by
requirements and checked by properties:

| Concurrency challenge | Requirements | Checked by | Shown by (naive bug or mutant, §2.3) |
| :--- | :--- | :--- | :--- |
| Several buyers reserve at the same time | FR-2, FR-3, FR-4 | S2, S1; deadlock check (every loser gets a reply) | mutant D |
| Late payment and the ABA problem: an old `charge_ok` arrives after a timeout, cancel or new reservation | FR-4, FR-7, FR-9 | S4, S1, L4 | BUG-2, BUG-1, BUG-5; mutants B, M |
| Cancel, withdraw and timeouts race with payment and reserve | FR-5, FR-8, FR-9, FR-13 | S2, S3, S6, S7, L1 | BUG-4; mutants E, H, K |
| `deliver` races with the delivery deadline in `PAID` | FR-10, FR-11 | S5, S6, L2, L5 | BUG-3; mutants F, I, J |
| Money in transit between processes | FR-13, A7 | S7 (in every state), L3 | BUG-4, BUG-5; mutants C, L |

FR-1 (initial state) and FR-12 (at most `K` attempts) hold by construction of the model.
FR-3 is checked by the deadlock check (§2.2).

## 2. Properties

### 2.1 Recording events with ghost variables

Some properties talk about events ("a late payment is never *accepted*"), but LTL only sees
states. The standard solution is a **ghost (history) variable**: it is updated in the same
indivisible step as the event it records, and it is never read by the protocol, so it cannot
change behaviour. The observer hooks `OBS_RESERVE_GRANT`, `OBS_CANCEL`, `OBS_WITHDRAW`, `OBS_CHARGE_ACCEPT`,
`OBS_CHARGE_FAIL`, and `OBS_CONFIRM` (`defs.pml`) and the PaymentService's duplicate-charge
and settlement guards set the `violation_*` flags. Ghosts are not declared `hidden`, because
hidden variables are left out of the state and a claim reading them would be unsound.

Each observer runs inside the branch that accepts the event, and that branch's guard already
tests the same condition. In the final model an observer therefore never fires. It is not a
second copy of the protocol but a record of the requirement (FR-4, FR-5, FR-7, FR-8, FR-11):
as soon as a guard is weakened, the flag is set (mutants B, D, E, J, K in §2.3). Observers are
needed because some wrong acceptances leave no trace in the state. Because timeouts are
untimed (A6), a wrongly accepted `cancel` or `charge_fail` produces exactly the state that
`res_timeout` produces, and a spoofed `confirm` produces exactly the state that
`confirm_timeout` produces. A purely state-based formula cannot tell them apart.

### 2.2 Safety and liveness formulas (`models/properties.pml`)

Both models include the same file, so the naive and the final model are judged by exactly the
same formulas. No formula uses the next-time operator `X`, so SPIN's partial-order reduction
stays sound.

| ID | Formula | Plain reading |
| :--- | :--- | :--- |
| **S1** | `[] (sale_count <= 1 && ((PAID \|\| DELIVERED \|\| SETTLED \|\| REFUNDED) -> (ever_paid && sale_count == 1)) && (ever_paid -> current_buyer == sale_buyer && current_res_id == sale_res_id && …))` | Sold at most once; post-payment states always latch the sale ghosts, and buyer/reservation never change. |
| **S2** | `[] (!violation_mutex_reserve && !violation_bad_cancel && (ticket_state == RESERVED -> current_buyer != NO_BUYER && current_res_id != NO_RES))` | A reservation is only granted from a free listing and only canceled by its active `(b, r)` holder; a reserved listing always has one holder. |
| **S3** | `[] (!violation_bad_withdraw && (ticket_state == WITHDRAWN -> (!ever_paid && !ever_delivered && current_buyer == NO_BUYER && current_res_id == NO_RES && seller_bal == 0 && [] ticket_state == WITHDRAWN)))` | Withdrawal only from `AVAILABLE`; a withdrawn listing was never sold, has no reservation or seller payout, and stays withdrawn. |
| **S4** | `[] (!violation_stale_accept && (payout_res != NO_RES -> payout_res == sale_res_id))` | A late/stale `charge_ok` or `charge_fail` is never accepted, and the seller is only paid for the sale's own reservation. |
| **S5** | `[] (!violation_bad_confirm && (seller_bal > 0 -> ever_delivered && deliveryConfirmed && ticket_state == SETTLED))` | Confirm is accepted only in `DELIVERED` for the active `(b, r)`, and the seller is paid only after delivery and confirmation. |
| **S6** | `[] (!violation_dup_settlement && seller_bal <= 1)` | No duplicate `charge` and no charge is paid out or refunded twice, or without being held. |
| **S7** | `[] LEDGER_OK`, i.e. `Σ balance + escrow + seller_bal == B0`, `0 <= balance[b] <= INIT_BAL`, `escrow >= 0`, `seller_bal >= 0` | Money is never created, lost, or misrouted above `INIT_BAL`. |
| **L1** | `[] (ticket_state == RESERVED -> <> (ticket_state == AVAILABLE \|\| ticket_state == PAID))` | Every reservation ends. |
| **L2** | `[] (ticket_state == PAID -> <> (ever_delivered \|\| (ticket_state == REFUNDED && charge_status[sale_res_id] == CHG_REFUNDED)))` | A paid ticket is delivered, or the buyer really gets the money back. |
| **L3** | `[] (escrow > 0 -> <> escrow == 0)` | Escrow always empties. |
| **L4** | `[] ((stale_refund_pending > 0 \|\| (is_terminal && escrow > 0)) -> <> (stale_refund_pending == 0 && escrow == 0))` | Every late payment (including any still queued in `pay_resp` after termination) is refunded and escrow empties. |
| **L5** | `[] (ticket_state == PAID -> <> ((ticket_state == SETTLED && seller_bal == 1 && charge_status[sale_res_id] == CHG_PAID_OUT) \|\| (ticket_state == REFUNDED && charge_status[sale_res_id] == CHG_REFUNDED)))` | A sold ticket reaches `SETTLED` with the seller actually paid out, or `REFUNDED` with the buyer refunded. |

FR-3 (every command is answered) has no LTL formula. It is checked by the **deadlock check**: a
participant waiting for a reply is not at an end label, so a missing reply would be reported
as an invalid end state.

### 2.3 Every property can fail (no vacuous passes)

A property that passes only because its situation never happens proves nothing. Each property
was therefore shown to **fail** on some faulty model: the naive model `01_naive.pml` (§8) or a
copy of `02_final.pml` with one injected fault (a mutant). All mutants and witness claims
below are rebuilt and checked by one script, which takes about a minute:

```bash
bash scripts/m3_evidence.sh      # 25 checks (14 mutants, 7 witnesses); output in results/m3/evidence.txt
```

The script makes each mutant from the current `02_final.pml` by an exact text replacement and
prints the difference, so the mutants cannot drift away from the final model.

| Property | Broken by | Mutant change | Result (N = 2) |
| :--- | :--- | :--- | :--- |
| S1 | naive (BUG-1 + BUG-2) | | violated |
| S2 | mutant D; mutant K | reserve in any non-final state (D); cancel without `(b, r)` check (K) | violated (K = 1) |
| S3 | mutant E | withdraw accepted in any non-final state | violated (K = 1) |
| S4 | naive (BUG-2); mutant B | `charge_ok` accepted without checking `r` | violated (K = 2) |
| S5 | naive (BUG-3); mutant J | confirm drops `b == current_buyer` | violated (K = 1) |
| S6 | naive (BUG-4); mutant A; mutant J | `confirm_timeout` pays reservation 1 (A); wrong-payer payout on spoofed confirm (J) | violated (K = 2 / K = 1) |
| S7 | naive (BUG-4); mutant L | refund drops `charge_payer` check and credits `1 - b` | violated (K = 1) |
| L1 | mutant H | `res_timeout` removed **and** the payment service may lose a charge | violated (K = 1) |
| L2, L5 | naive (BUG-3, L2 only); mutant F; mutant I (L5) | `delivery_timeout` removed (F); `confirm_timeout` sends `refund` instead of `payout` (I) | violated (K = 1) |
| L3, L4 | naive (BUG-5); mutant C; mutant M (L4) | late `charge_ok` not refunded (C); `end_mkt` omits `pay_resp` drain (M) | violated (K = 1) |

Mutant C is instructive: money stuck in escrow is still counted, so S7 **holds** on it (full
search, K = 1). Only L3 and L4 notice that the buyer never gets the money back. Safety and
liveness are complementary. Mutant A shows the same for S4 and S6: the hardened payment
service rejects the wrong payout, so no money moves and S6 reports it.

**How the mutants improved the properties.** A review of an earlier version of the properties
found that mutants I, J, K and L each passed **all 13 checks** (checked at K = 1). Examples:
the seller was "settled" but never paid (I), and a refund reached the wrong buyer while the
total stayed correct (L). S2, S5, S7 and L5 were strengthened so that each of these mutants is
now caught. Mutant M was already caught by L3 and by the earlier, simpler L4. The extended L4
also names the money of a finished listing explicitly, so it partly overlaps with L3 on
purpose.

**Witness claims.** For each important scenario X, the claim "X never happens" is checked on
the unchanged final model (K = 2). SPIN violates each one, which proves that X is reachable:

| Claim | Scenario X |
| :--- | :--- |
| W1 `[] !(ticket_state == REFUNDED)` | refund after non-delivery |
| W2 `[] !(ticket_state == SETTLED && seller_bal == 1)` | settlement with payout |
| W3 `[] !(ticket_state == WITHDRAWN)` | the seller withdraws |
| W4 `[] !(stale_refund_pending > 0)` | a late charge must be refunded |
| W5 `[] !(ticket_state == RESERVED && current_res_id > 1 && charge_status[current_res_id-1] == CHG_HELD && charge_payer[current_res_id-1] == current_buyer)` | ABA: a buyer holds a new reservation while the charge for the previous one is still held |
| W6 `[] !(escrow >= 2)` | two charges held at once |
| W7 `[] !(ever_paid && sale_res_id >= 3)` | a sale after three reservations |

## 3. Atomic Sections: What We Use and Why

### 3.1 What an atomic section hides

`atomic { … }` lets one process run several statements while no other process moves; if a
statement inside blocks, atomicity is suspended. `d_step { … }` is stronger: the block is one
transition with no intermediate state. Both restrict the interleavings SPIN explores. They also
hide the intermediate states from the LTL claims. We checked this on SPIN 6.5.1:
`atomic { x = 1; x = 0 }` satisfies `[] (x == 0)`, while the same two statements without
`atomic` violate it. So "in every reachable state" in our properties means **every state
between atomic blocks**. Each atomic block in the model must therefore be justified.

### 3.2 Inventory of the final model

| Block | Owner | Kind | Justification |
| :--- | :--- | :--- | :--- |
| Listing transition with its ghost and observer updates | M1 (+ M3 observers) | `d_step` | One logical change; the ghost must record the event in the same step. |
| Ledger transfer (charge, payout, refund) | M3 | `d_step` | Assumption A7: a bank transaction has no half-done state. |
| `res_timeout` | M1 | `d_step` | Guard plus one transition. |
| Marketplace handlers (5 in phase 1, 2 in the final drain loop) | M3 (`[M3]` lines) | `atomic` | Reduction argument (§3.3). |
| PaymentService request handler | M3 | `atomic` | Reduction argument (§3.3). |
| Buyer and Seller "check state → send → wait" steps | M2 | `atomic` | **Not** covered by the reduction argument; checked by experiment (§3.4). |
| `init` starting all processes | M1 | `atomic` | Only fixes the order of process creation, before any behaviour. |

### 3.3 The reduction argument

The standard justification for an atomic block is Lipton's reduction theorem (Lipton,
*CACM* 18(12), 1975). A block may be made atomic if it consists of actions that can be
postponed (*right movers*), then **at most one** action that other processes can observe, then
actions that can be brought forward (*left movers*). Executing it as one step then only removes
orderings that are equivalent to ones still explored.

Every Marketplace and PaymentService handler has exactly this shape:

1. a **receive** from a channel that only this process reads (`mkt_req` or `pay_resp` for the
   Marketplace, `pay_req` for the PaymentService);
2. **one** `d_step` (or one assignment) that other processes or the claims can see;
3. **sends** on channels that only this process writes (`pay_req`, `buyer_ch[b]`,
   `seller_ch`; `pay_resp`), plus resets of local variables.

Caveat: channels are bounded, and a receive from a full channel can enable a blocked sender.
`mkt_req` has room for 4 messages and holds at most one request per participant (N + 1 = 3 for
N = 2), so it is never full for N ≤ 3. If `pay_resp` is full, the payment service waits at its
send; when the Marketplace's receive frees a slot, that send touches nothing the rest of the
handler uses, so running the handler first hides no behaviour. A send that finds its channel
full blocks, and SPIN then suspends the atomic block and lets other processes run. That only
adds interleavings. The timeout handlers avoid it by checking `nfull(pay_req)` first.

The Buyer and Seller steps do **not** have this shape. "Check `ticket_state`, then send on
`mkt_req`" contains two visible actions: a read of a shared variable, and a send on a queue
that other processes also write. The argument does not cover them, so §3.4 checks them by
experiment.

### 3.4 Cross-check: the same results with less atomicity

| Build | Atomic blocks kept | N = 2, K = 1 | N = 2, K = 2 |
| :--- | :--- | :--- | :--- |
| `02_final.pml` (the verified model) | all of §3.2 | 164,029 states; 13 / 13 pass | 12,427,383 states; 13 / 13 pass |
| `02_final.pml -DSPLIT_PARTICIPANTS` | handlers only; every participant block has at most one visible action ([`participants_split.pml`](../models/participants_split.pml)) | 226,815 states; deadlock-free | 16,993,773 states; **13 / 13 pass** (L4: 32.4 M states, 2.6 GB) |
| [`04_no_atomic.pml`](../models/04_no_atomic.pml) | **none** (only the `d_step`s of single logical changes) | 10,003,443 states; **13 / 13 pass** (L4: 17.2 M states, 1.6 GB) | too large to search exhaustively |

The raw SPIN outputs of both cross-checks are in [`results/m3/`](../results/m3/).

Two conclusions:

* **No atomic block hides an error we can find.** Removing every atomic block (K = 1), or the
  participants' unjustified ones (K = 2), changes no result.
* **Atomic blocks are what make K = 2 tractable.** Without them, K = 1 already needs 61 times
  more states.

**Why K = 1 alone is not enough.** At K = 1 each buyer reserves at most once, so the ABA
scenario behind S4 (a buyer's old payment arrives for that buyer's *new* reservation) cannot
happen. We confirmed this with mutant B (`charge_ok` matched on the buyer only): it passes S4
at K = 1 in a full search (164,029 states), and is caught at K = 2 after 43 states. This is why
the split build is checked at K = 2.

## 4. The Payment Service (`PaymentService` in `02_final.pml`)

The payment service implements FR-13 with an integer ledger. Each buyer starts with
`INIT_BAL = K` units, so a buyer can fund all `K` attempts. The total is `B0 = N · K`
(4 in the base configuration). `charge_status[r]` (`NONE → HELD → PAID_OUT | REFUNDED`) and
`charge_payer[r]` record each charge.

**Interaction and synchronisation.** The payment service is a separate process because a real
payment gateway answers asynchronously, and that delay causes the late-payment hazard
(§1.3). Only the Marketplace talks to it. Requests travel on `pay_req` and answers on
`pay_resp`; both are buffered FIFO channels with room for 2 messages. A buffered channel lets
the Marketplace go on with timeouts, cancels and new reservations while a charge is still
pending, which is exactly the situation S4 and L4 are about. Each request
carries the pair `(b, r)`, so every answer can be matched to one reservation. The timeout
handlers fire only when `pay_req` has room (`nfull(pay_req)`). The deadlock check confirms
that the two processes never wait for each other forever.

| Command | Accepted when | Effect, one `d_step` | Reply |
| :--- | :--- | :--- | :--- |
| `charge(b, r)` | `r` never charged (`CHG_NONE`) and `balance[b] ≥ 1`; may decline at random (duplicate `r` sets `violation_dup_settlement` and declines) | `balance[b]--, escrow++`, `r` becomes HELD, payer `b` | `charge_ok` / `charge_fail` |
| `payout(b, r)` | charge `r` is HELD and was paid by `b` | `escrow--, seller_bal++`, `r` becomes PAID_OUT | `payout_ok` |
| `refund(b, r)` | charge `r` is HELD and was paid by `b` | `escrow--, balance[b]++`, `r` becomes REFUNDED | `refund_ok` |

Design decisions:

* **One `d_step` per transfer** (A7): no state with money "in the air" exists, and each
  `d_step` also asserts `LEDGER_OK`.
* **Reject, never clamp.** A duplicate `charge` or a payout/refund of a charge that is not held
  (or names the wrong buyer) moves no money. It sets `violation_dup_settlement`, so S6 turns
  the protocol error into a readable counterexample instead of silently corrupting the ledger.
* **Payout and refund to/from the payer only**, checked against `charge_payer[r] == b`.
* **Charges can be declined** at random, which exercises FR-8 and the cancel/decline race.

## 5. Three Properties in Detail

### 5.1 S4: a late payment is never accepted

**Requirement.** FR-7 and FR-9. The proposal's concurrency hazard "late payment" is the
**ABA problem**: buyer 1 reserves (reservation 1), the reservation times out, buyer 1 reserves
again (reservation 2), and only then does the payment for reservation 1 arrive. If payments
were matched on the buyer alone, the old payment would complete the new reservation.

**Formal specification.** `[] (!violation_stale_accept && (payout_res != NO_RES -> payout_res == sale_res_id))`.
`OBS_CHARGE_ACCEPT(b, r)` runs in the same `d_step` that moves the listing to `PAID`. It
sets `violation_stale_accept` if `(b, r)` is not the active reservation of a `RESERVED`
listing. The second part says the seller is only ever paid for the sale's own reservation.

**Verification.** Safety search (`-DSAFETY`, `./pan -N S4`). It needs K ≥ 2: with K = 1 a buyer
cannot reserve twice (§3.4).

**Result.** The final model holds (0 errors, 12,427,383 states). The naive model, which
matches `charge_ok` on the buyer only (BUG-2), violates S4. The shortest counterexample has 43
steps (§8). The fix is the guard `r == current_res_id`; the late charge is then refunded
(FR-9, checked by L4).

### 5.2 S7: money is never created or lost

**Requirement.** FR-13 and A7, hazard "money in transit".

**Formal specification.** `[] LEDGER_OK` with
`LEDGER_OK ≡ Σ balance[b] + escrow + seller_bal == B0`, `0 <= balance[b] <= INIT_BAL`, `escrow >= 0`, `seller_bal >= 0`.

**Verification.** Safety search, `./pan -N S7`. The same predicate is also asserted inside every
ledger `d_step`.

**Result.** The final model holds (0 errors, 12,427,383 states). The naive model violates S7 in 37 steps (§8): a buyer
cancels, the bank declines the charge, the naive Marketplace still sends a refund, and the
naive payment service pays it out of an empty escrow. Final ledger: `2 + 3 + 0 + 0 = 5 ≠ 4`.
The fix has two layers: cancel does not refund (FR-8), and the payment service refunds only a
held charge (FR-13).

### 5.3 L3: escrow always empties

**Requirement.** FR-9, FR-10, FR-11, FR-13: every held unit is eventually paid out or refunded.

**Formal specification.** `[] (escrow > 0 -> <> (escrow == 0))`.

**Verification.** Liveness needs a search for **acceptance cycles** (`./pan -a`) under weak
fairness (`-f`, A9). With six processes, the verifier must be compiled with `-DNFAIR=3`.
A counterexample is an infinite run in which escrow stays positive forever.

**Result.** The final model holds (22,656,135 states). Mutant C (late
charges no longer refunded) violates L3 with a cycle in which the buyer's unit stays in escrow
forever, while S7 still holds. This is the clearest argument for checking liveness as well
as safety.

## 6. Summary of All Results

**Base configuration.** One listing, one seller, N = 2 buyers with K = 2 attempts each. Each
buyer starts with K = 2 units, so the total money is B0 = 4. Channel capacities are 4 for
`mkt_req` and 2 for all others. SPIN 6.5.1, every build with `-DCOLLAPSE` (lossless
compression, so the search stays exhaustive). The table below is the run in
[`results/m3/02_final_K2.csv`](../results/m3/02_final_K2.csv), which also lists transitions,
memory and time. Memory and time depend on the machine; the state counts do not.

Final model `02_final.pml`:

| Check | Build / run | Result | States stored |
| :--- | :--- | :---: | ---: |
| Deadlock (and FR-3) | `-DSAFETY -DNOCLAIM`, `./pan` | 0 errors | 12,427,383 |
| S1, S2, S4, S5, S6, S7 | `-DSAFETY`, `./pan -N Sx` | 0 errors | 12,427,383 each |
| S3 | `-DSAFETY`, `./pan -N S3` | 0 errors | 15,285,736 (nested `[]`) |
| L1 | `-DNFAIR=3`, `./pan -a -f -N L1` | 0 errors | 15,885,039 |
| L2 | same, `-N L2` | 0 errors | 14,673,769 |
| L3 | same, `-N L3` | 0 errors | 22,656,135 |
| L4 | same, `-N L4` | 0 errors | 23,757,643 |
| L5 | same, `-N L5` | 0 errors | 16,058,577 |

Naive model `01_naive.pml`, same builds:

| Check | Result | Cause |
| :--- | :--- | :--- |
| Deadlock, S2, S3, L1, L5 | hold (full search at K = 1) | no bug touches them |
| S1 | violated | BUG-1 + BUG-2 |
| S4 | violated | BUG-2 |
| S5 | violated | BUG-3 |
| S6, S7 | violated | BUG-4 |
| L2 | violated | BUG-3 (a spoofed confirm settles an undelivered sale) |
| L3, L4 | violated | BUG-5 |

To reproduce (from the repository root):

```bash
bash scripts/run_checks_final.sh models/02_final.pml          # 13 checks, final model
bash scripts/run_checks_final.sh models/01_naive.pml S4       # one claim, naive model
K=1 bash scripts/run_checks_final.sh models/04_no_atomic.pml  # atomicity cross-check
bash scripts/m3_evidence.sh                                   # mutants and witnesses (§2.3)
spin -t -k trails/01_naive_S4.trail -c models/01_naive.pml    # replay a counterexample
```

The split build (§3.4) needs `-DSPLIT_PARTICIPANTS` at the `spin -a` step, followed by the same
`gcc` and `pan` commands. The raw outputs of all these runs (final model, cross-checks and
evidence script) are in [`results/m3/`](../results/m3/), with a README.

## 7. Discussion

### 7.1 Main findings

* The naive design shows the five hazards of the proposal as concrete, short counterexamples
  (37–53 steps). The hardened design removes all of them, and every property holds in an
  exhaustive search of the base configuration.
* The decisive mechanisms are the fresh reservation id (S1, S4), "check before you settle" in
  the payment service (S6, S7), and the timeouts (L2, L5).

### 7.2 How the assumptions shape the results

Each check below is a copy of `02_final.pml` with one assumption removed (N = 2, K = 1),
rebuilt and checked by `scripts/m3_evidence.sh`.

| Change | L1 | L2 | L5 | Lesson |
| :--- | :---: | :---: | :---: | :--- |
| no `delivery_timeout` (mutant F) | | **fails** | **fails** | Without a deadline, a seller who never delivers keeps the buyer's money forever: L2 and L5 depend on A6. |
| no `res_timeout` (mutant G) | holds | | | A reservation still ends, because the payment service always answers (A4). |
| a charge may be lost, timeout kept (H2) | holds | | | The timeout rescues the reservation. |
| a charge may be lost **and** no `res_timeout` (mutant H) | **fails** | | | L1 needs A4 **or** the timeout. |

### 7.3 Limitations

* **Bounded configuration.** Exhaustive results hold for N = 2, K = 2 and one listing. Larger
  configurations are evidence, not proof (scalability study). K = 1 is too small for S4 (§3.4).
* **Atomicity.** Results are about states between atomic blocks. The cross-check (§3.4)
  removes this doubt for K = 1, and for the participants' blocks at K = 2. A no-atomic search
  at K = 2 does not fit in memory.
* **Untimed timeouts** (A6) may fire immediately. This over-approximates real timing (sound
  for safety), but no deadline lengths are verified.
* **Participants read the listing state directly** (A8). This is an abstraction of a status
  page; the Marketplace re-checks every request, so it cannot hide a Marketplace error.
* **Weak fairness is per process.** SPIN's `-f` guarantees that an enabled process eventually
  moves, not which of its options it takes; the liveness results also rely on K bounding all
  other activity.
* **S2 is partly true by construction**: one `current_buyer` variable cannot hold two buyers.
  Its observer still catches a grant from a non-free listing (mutant D) or an unauthorized cancel (mutant K).
* **Seller withdraw reachability in `S3`:** `Seller()` only sends `withdraw` when `ticket_state == AVAILABLE` and blocks on `seller_ch ? reply` before it can ever send `deliver`, so `withdraw` arriving in `DELIVERED` or `SETTLED` is unreachable in the participant model (`RESERVED`, `PAID`, `REFUNDED` are exercised).
* **S7 checks ownership only partly.** `balance[b] <= INIT_BAL` catches money that reaches the
  wrong buyer only if that buyer already holds all of their money. The payment service's
  `charge_payer` check (S6) is the main protection; an exact per-buyer balance would need
  one more ghost counter.
* **Aggregate escrow/refund counters in `L3` and `L4`:** `escrow == 0` and `stale_refund_pending == 0` guarantee per-charge resolution only because `K` finitely bounds total reservations.
* **Out of scope:** lost or duplicated messages, crashes, several listings per buyer (only
  explored in the two-listing scalability model).

## 8. Naive Model and Counterexamples

`01_naive.pml` is the final model with five tagged defects (`[BUG-n]` in the code). It uses the
same `defs.pml`, participants, observers, atomic handlers and `properties.pml`, so every
counterexample points at exactly one defect.

| Tag | Defect | Breaks |
| :--- | :--- | :--- |
| BUG-1 | `charge_ok` also accepted when already `PAID` | S1 |
| BUG-2 | `charge_ok` matched on buyer only, not on reservation id (ABA) | S4 (and S1) |
| BUG-3 | `confirm` accepted in `PAID`, without checking `(b, r)` | S5, L2 |
| BUG-4 | cancel refunds at once; payment service refunds/pays without checking HELD | S7, S6 |
| BUG-5 | late `charge_ok` dropped without refund | L3, L4 |

The shortest trails (breadth-first search, `gcc -DSAFETY -DBFS`) are in [`trails/`](../trails/):

* **S7, 37 steps.** Buyer 1 reserves (r = 1) and cancels; the bank declines the charge; the
  cancel still sends `refund(1, 1)` (BUG-4a); the payment service refunds a charge that was
  never held (BUG-4b). Ledger: `[2, 3] + 0 + 0 = 5 ≠ 4`.
* **S4, 43 steps.** Buyer 1 reserves (r = 1); `charge_ok(1, 1)` is in flight; the reservation
  times out; buyer 1 reserves again (r = 2); the old `charge_ok(1, 1)` arrives and is accepted
  because only the buyer id matches (BUG-2).
* **S1, 53 steps.** Continues S4: the real `charge_ok(1, 2)` is accepted a second time in
  `PAID` (BUG-1). `sale_count = 2`.
* **S5, 39 steps.** Buyer 1 reserves and pays; buyer 0 sends a spoofed `confirm(0, 1)`; it is
  accepted in `PAID` (BUG-3) and the listing jumps to `SETTLED` with a `payout` on its way,
  although nothing was delivered. The confirm observer reports it at once, before the seller
  is paid.

Step counts are the depth that `pan` reports. Replaying with `spin -t` prints one more
("trail ends after 38 steps" for S7). Re-running the breadth-first search reproduces the
committed trail file exactly (checked for S7).

The depth-first trails produced by the team script are in `results/` (longer, same
violations). A trail replays only against the exact model text that produced it.

## 9. Notes for Teammates (not for the report)

* **M2 (Uy): participant atomic blocks.** The "check state → send → wait" blocks are the only
  atomic blocks the reduction argument does not cover (§3.3). [`participants_split.pml`](../models/participants_split.pml) is a
  drop-in version where each block has at most one visible action. It passes all 13 checks
  at N = 2, K = 2 (17.0 M states instead of 12.4 M). Your call: (a) make it the default (then
  M4 re-runs the metrics and scalability, and I regenerate the naive trails), or (b) keep
  `participants.pml` and cite §3.4 as the evidence. Either way, your section should explain the
  participant blocks with §3.3/§3.4 rather than with "atomicity is suspended at the receive".
  Also, `03_two_listings.pml` was changed in v3 and has not been re-run since.
* **M1 (Khang):** done in v3: §3.2 now uses the reduction argument. Two small points: the M1
  doc calls the no-atomic check "full", but it was run at K = 1 only; and in `docs/DIFF.md`,
  "Hole 4" was not a hole (the v2 L3 and L4 both caught mutant M), so the new L4 only adds
  overlap with L3. Small fix: FR-1 "ticker" → "ticket" on the slides and in the report.
* **M4 (Kiet):** after v3, the L4 and L5 rows of `metrics_final.csv` are out of date (new
  values: L4 23,757,643 states, L5 16,058,577 states; all other state counts are unchanged, see
  `results/m3/02_final_K2.csv`). The depth-first naive trails in `results/*.trail` no longer
  replay against `01_naive.pml` and must be regenerated, or the report cites only
  `trails/` (regenerated for v3). Deadlock state counts are unchanged, so the scalability
  numbers should still hold.
  The M4 report names `run_checks_simple.sh`, but the committed script is
  `run_checks_final.sh` (default CSV `metrics_simple.csv`). `metrics_final.csv` has five
  empty rows.
  SPIN pitfalls still valid: any `ltl` block disables the deadlock check (use `-DNOCLAIM`;
  run-time `-noclaim` is ignored); `-a -f` needs `-DNFAIR=3`; replay needs
  `spin -t -k <trail>`.
* **Leader:** this file uses the final FR list (§1.1). If the report keeps the proposal's
  FR-1…FR-12, keep at least the FR-8 money sentence and FR-13; S6 and S7 rely on them.
