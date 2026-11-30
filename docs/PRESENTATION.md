# Presentation: Slide Contents

**Group 2:** Formal Verification of a Ticket Reservation System Using PROMELA and LTL
**Presentation:** 1–2 December 2026 · slides uploaded by **1 December 2026, 08:00 ICT**
**Format (Organisation slide 11):** 40 minutes per group including individual Q&A; the talk itself lasts 15–18 minutes, and each student speaks about 4 minutes in one uninterrupted segment.

Diagrams: the proposal refers to `fig1_system_overview.png` and `fig2_listing_lifecycle.png`, but these images are not in the repository. Slides 3, 5 and 12 below describe exactly what each diagram must show, so they can be redrawn.

Numbers on slides 17–18 come from the report sections and [CODE.md](../CODE.md) §14 (re-verified on `main`), not from the current `scripts/run_checks.sh`.

---

## Suggested speaker split

| Speaker | Part | Slides |
| :--- | :--- | :--- |
| Pham Khac Uy (M2) | Topic introduction, functional requirements, assumptions | 1–8 |
| Truong Thien Nhan (M3) | Properties proposed for verification | 9–11 |
| Nguyen Quoc Khang (M1) | Model structure, consistency with requirements and properties | 12–16 |
| Vuong Gia Kiet (M4) | Verification approach, results, conclusion | 17–19 |

Swap names if the team agrees otherwise; the order of the topics stays the same.

---

## Part 1: Topic introduction

### Slide 1: Title

- **Formal Verification of a Ticket Reservation System Using PROMELA and LTL**
- Group 2: Vuong Gia Kiet (10423067), Truong Thien Nhan (10423085), Nguyen Quoc Khang (10423055), Pham Khac Uy (10423122)
- Verification of Concurrent Program Models, Winter Term 2026/27
- Prof. Dr.-Ing. Ruth Schorr · Vietnamese-German University

### Slide 2: Agenda

1. Topic and motivation
2. Functional requirements
3. Properties for verification
4. Model structure
5. Consistency: requirements → model → properties
6. Verification approach

### Slide 3: The system

- An online ticket resale platform (like Viagogo or StubHub).
- Four kinds of actors run concurrently:
  - **Seller:** lists one ticket and can withdraw it.
  - **N Buyers:** reserve, cancel, confirm delivery.
  - **Marketplace:** owns the listing state and processes one event at a time.
  - **Payment Service:** charges the buyer, holds the money in **escrow**, then pays the seller or refunds the buyer.
- The ticket price is fixed at 1 unit.

**Diagram:** four boxes (Buyers, Seller, Marketplace, Payment Service). Buyers and Seller send to the Marketplace, which talks to the Payment Service. Label the arrows with the main messages: `reserve`, `charge`, `charge_ok`, `payout`, `refund`.

### Slide 4: Why model checking?

The actors communicate **asynchronously** over message queues. Bugs appear only for rare orderings of events, which testing almost never hits.

| Hazard | What can go wrong |
| :--- | :--- |
| Competing buyers | The ticket is sold twice |
| Late payment (ABA) | An old payment is accepted for a new reservation |
| Cancel / withdraw / timeout races | Listing and money end up inconsistent |
| Delivery vs deadline | The ticket is both delivered and refunded |
| Money in transit | Money is created or lost |

**Key message:** SPIN explores *every* possible interleaving.

### Slide 5: Listing lifecycle

**Diagram:** the 7-state machine.

```text
AVAILABLE ─reserve→ RESERVED ─charge_ok→ PAID ─deliver→ DELIVERED ─confirm / confirm_timeout→ SETTLED
    │                  │ ↑                  │
    │ withdraw         └─┘ charge_fail /    └─delivery_timeout→ REFUNDED
    ▼                      cancel / res_timeout (back to AVAILABLE)
WITHDRAWN
```

- Terminal states: **SETTLED**, **WITHDRAWN**, **REFUNDED**.
- Once `PAID`, the listing must end in `SETTLED` or `REFUNDED`.

---

## Part 2: Functional requirements

### Slide 6: Functional requirements, 1/2 (reservation phase)

| FR | Requirement |
| :--- | :--- |
| FR-1 | Start in `AVAILABLE`, no buyer, no reservation |
| FR-2 | The Marketplace processes events **one at a time** |
| FR-3 | Every user command gets an explicit accept or reject reply |
| FR-4 | `reserve` succeeds only in `AVAILABLE`, with a **fresh, unique reservation ID r**; the first request processed wins |
| FR-5 | `withdraw` succeeds only in `AVAILABLE`; `WITHDRAWN` is final |
| FR-6 | Accepting a reservation sends `charge(b, r)` and starts the reservation timeout |

### Slide 7: Functional requirements, 2/2 (payment and delivery phase)

| FR | Requirement |
| :--- | :--- |
| FR-7 | A matching `charge_ok(b, r)` in `RESERVED` moves the listing to `PAID` |
| FR-8 | `RESERVED` goes back to `AVAILABLE` on a charge failure, a matching cancel, or a timeout |
| FR-9 | A **late or non-matching payment** is ignored and refunded immediately |
| FR-10 | Delivery vs delivery deadline: whichever is processed first decides (`DELIVERED` or `REFUNDED`) |
| FR-11 | Buyer confirmation or the confirmation timeout moves the listing to `SETTLED` and pays the seller |
| FR-12 | At most **K** reservation attempts per buyer, so the model is finite |

**Callout box:** "Why reservation IDs? Buyer A's late payment from attempt 1 has the same buyer ID as attempt 2. Only `(b, r)` tells them apart."

### Slide 8: Assumptions

1. Channels are bounded FIFO: no message is lost, duplicated or reordered.
2. Only these faults occur: payment declined, buyer cancels or abandons, seller withdraws, seller does not deliver.
3. The Marketplace handles one message completely before the next.
4. Every charge is eventually answered.
5. Price is 1 unit; no cancellation after `PAID`.
6. Every timed state has a finite timeout.
7. **Integer escrow ledger:** total money is B₀, and every transfer of 1 unit is atomic.

---

## Part 3: Properties proposed for verification

### Slide 9: Safety: "nothing bad ever happens" (`[] P`)

| Group | ID | Property |
| :--- | :--- | :--- |
| Ticket integrity | S1 | At-most-once sale |
| | S2 | Only one buyer can hold a reservation |
| | S3 | A withdrawn ticket is never sold |
| Payment correctness | S4 | No late (stale) payment is accepted |
| | S5 | The seller is paid only after confirmed delivery |
| | S6 | Each charge is settled at most once |
| Money | S7 | **Strict money conservation in every state** |

**Formula example:**

```promela
ltl S7 { [] (balance[0] + balance[1] + escrow + seller_bal == B0 && all >= 0) }
```

### Slide 10: Liveness: "something good eventually happens" (`[] (P -> <> Q)`)

| ID | Property |
| :--- | :--- |
| L1 | Every reservation eventually ends |
| L2 | If the ticket is not delivered, the buyer is eventually refunded |
| L3 | Escrow always empties eventually |
| L4 | Every late payment is eventually refunded |
| L5 | Every sale eventually reaches `SETTLED` or `REFUNDED` |

**Formula example:**

```promela
ltl L3 { [] (escrow > 0 -> <> (escrow == 0)) }
```

Checked under **weak fairness**: a process that stays ready eventually gets a turn.

### Slide 11: Turning requirements into checkable formulas

- LTL sees **states**, but some requirements are about **events** ("a stale payment is never *accepted*").
- **Ghost variables** record these events in the same atomic step as the event.
  - Example: `violation_stale_accept` is set if an accepted payment does not match the active `(b, r)`, so S4 contains `[] !violation_stale_accept`.
- **No `X` (next) operator**, which keeps SPIN's partial-order reduction sound.
- All 12 formulas live in one file, `properties.pml`, shared by the naive and the final model.

---

## Part 4: Model structure

### Slide 12: Processes and channels

**Diagram:** 6 processes, 5 bounded FIFO channels.

```text
Buyer(0), Buyer(1), Seller ──mkt_req [4] {msg, sender, r}──► Marketplace
Marketplace ──pay_req [2] {cmd, b, r}──► PaymentService
PaymentService ──pay_resp [2] {reply, b, r}──► Marketplace
Marketplace ──buyer_ch[i] [2]──► Buyer(i)        Marketplace ──seller_ch [2]──► Seller
```

- `init` starts all processes atomically.
- Base configuration: 1 seller, **N = 2 buyers**, **K = 2 attempts**, 1 listing.

### Slide 13: Data structures

| Kind | Variables |
| :--- | :--- |
| Listing state | `ticket_state` (7 states), `current_buyer`, `current_res_id`, `next_res_id` (only increases) |
| Escrow ledger | `balance[N]` (2 each), `escrow`, `seller_bal`; total **B₀ = 4** |
| Per reservation | `charge_status[r]`: NONE → HELD → PAID_OUT or REFUNDED; `charge_payer[r]` |
| Ghost (verification only) | `sale_count`, `ever_paid`, `ever_delivered`, `stale_refund_pending`, `violation_*` flags |

Money is stored as `short` (signed), so a negative balance is detectable.

### Slide 14: Inside the processes

- **Marketplace.**
  - Phase 1 handles commands, payment replies and timeouts, one at a time (`atomic`).
  - Phase 2, once the listing is finished, rejects late commands and refunds late payments.
- **PaymentService.** Every money transfer is one indivisible step (`d_step`). It refuses to settle a charge that is not held, and refunds only the buyer who paid.
- **Seller and Buyers.** They make non-deterministic choices, once each:
  - reserve, then cancel or stay silent;
  - deliver or not;
  - confirm or stay silent;
  - send one spoofed request.
- **Timeouts.** Each is a transition that is always possible while in its state, so SPIN tries it at every moment.
- **Files:**
  - `defs.pml`: shared definitions;
  - `participants.pml`: Seller and Buyer;
  - `properties.pml`: the LTL properties;
  - `02_final.pml`: the correct model;
  - `01_naive.pml`: the buggy model;
  - `03_two_listings.pml`: the two-listing extension.

---

## Part 5: Consistency of the model with requirements and properties

### Slide 15: Traceability (requirements → code → properties)

| Requirement | Implemented by | Checked by |
| :--- | :--- | :--- |
| FR-2, Assumption 3 | One Marketplace process, `atomic` handlers | All S properties |
| FR-3 | A reply on every branch, plus phase-2 rejection | Deadlock freedom |
| FR-4, FR-12 | Fresh `next_res_id`, `attempts < K` | S1, S2 |
| FR-5 | Withdraw only from `AVAILABLE` | S3 |
| FR-7, FR-9 | Four-part payment check; refund of stale payments | S1, S4, L4 |
| FR-8, FR-10, FR-11, Assumption 6 | Abstract timeouts; races explored | L1, L2, L5, S5 |
| Assumption 7 | Atomic ledger; settle only HELD charges | S6, S7, L3 |

### Slide 16: Design decisions that make the properties hold

- **Four-part payment check** (`RESERVED ∧ b = current_buyer ∧ r = current_res_id ∧ r ≠ 0`): solves ABA and the double sale (S1, S4).
- **Cancel does not refund directly.** A late payment is refunded under FR-9 instead, so no money is created (S7).
- **Reject, never clamp,** in the payment service (S6, S7).
- **Back-pressure on the payment queue:** new work is taken only when there is room (`nfull(pay_req)`), which avoids a circular deadlock.
- **Two-phase Marketplace:** late payments are still refunded after the listing ends (L3, L4).

---

## Part 6: Verification approach

### Slide 17: How we verify

Pipeline: `spin -a model.pml` → compile `pan.c` → run `pan`.

| Check | Build / run |
| :--- | :--- |
| Deadlock freedom | `-DSAFETY -DNOCLAIM` |
| Safety S1–S7 | `-DSAFETY`, `./pan -N S1 …` |
| Liveness L1–L5 | `-DNFAIR=3`, `./pan -a -f -N L1 …` (weak fairness) |
| Shortest counterexamples | `-DBFS`, saved as `.trail` files |

- **Two models:**
  - a **naive model** with 5 realistic bugs, which should fail S1, S4, S5 and S7;
  - a **final model**, which should pass everything.
- **Trusting the results:**
  - non-vacuity checks show the risky scenarios really happen;
  - mutation tests show the properties catch injected bugs.
- **State-space control:** `atomic`/`d_step`, partial-order reduction, `-DCOLLAPSE` compression.

### Slide 18: Results snapshot (optional, keep it brief)

- **Final model:** passes 13/13 checks (deadlock, S1–S7, L1–L5); 12.4–23 M states, up to about 2 GB.
- **Naive model:** fails exactly S1, S4, S5, S7 (plus side effects); shortest counterexamples are 37–53 steps.
  - Example (S7): a declined payment is still refunded, so the total becomes 5 ≠ 4 and money is created.
- **Scalability study (in progress):** N = 2, 3, 4 buyers, varying K, two listings.

### Slide 19: Conclusion

- 12 functional requirements → 12 LTL properties → one PROMELA model, verified exhaustively for N = 2, K = 2.
- Model checking found realistic concurrency bugs that testing would likely miss: double sale, stale payment, money creation.
- **Key lesson:** safety and liveness are both needed. Counting the money is not enough; it must also come back.
- Thank you. Questions?

---

## Notes for the speakers

- Keep slides 18–19 for a strong ending (the course asks for one); drop slide 18 if the talk runs over 18 minutes.
- Slide text should stay short; the speaker explains. Rehearse with a timer: about 4 minutes per person.
- For the individual Q&A (20 % of the grade), study [CODE.md](../CODE.md) §15: the questions are tagged by member.
