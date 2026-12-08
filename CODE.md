# CODE.md: Team Study Guide to the Model, the Code and the Requirements

**Project:** Formal Verification of a Ticket Reservation System (CPM Group 2, VGU, Winter 2026/27)
**Team:** Nguyen Quoc Khang (M1) · Pham Khac Uy (M2) · Truong Thien Nhan (M3) · Vuong Gia Kiet (M4)
**Code version:** `main` @ `f9fdff0` (29 Nov 2026)

**Purpose.** One place where every team member can learn the whole project, not only their own part:

* what the system must do (the specification: FR-1 to FR-12, Assumptions 1 to 7, properties S1–S7 and L1–L5);
* how every PROMELA file implements it, line by line;
* how the model is verified and what the results are;
* the questions the examiner is likely to ask, tagged by the member most likely to be asked.

In the individual Q&A (20 % of the grade) anyone can be asked about any part, so everyone should read the whole guide at least once.

**Suggested reading order**

| You are | Read first | Then |
| :--- | :--- | :--- |
| Everyone | §1 (big picture and specification), §3 (PROMELA crash course), §12 (traceability), §15 A + G, §17 (glossary) | everything else |
| M1 Khang | §4 `defs.pml`, §5 Marketplace, §8 `init` | §15 B (tag M1) |
| M2 Uy | §7 participants, §11 two listings, Assumptions in §1.1 | §15 B, J (tag M2) |
| M3 Nhan | §6 PaymentService, §9 properties, §10 naive model | §15 C, D, E (tag M3) |
| M4 Kiet | §14 verification, §16 limitations | §15 A, F, I (tag M4) |

Line references are clickable in VS Code and on GitHub (for example [02_final.pml:39](models/02_final.pml#L39)).

---

## Contents

1. [The big picture](#1-the-big-picture) (including [1.1 the specification in one place](#11-the-specification-in-one-place))
2. [Repository map and ownership](#2-repository-map-and-ownership)
3. [PROMELA crash course (only what this project uses)](#3-promela-crash-course-only-what-this-project-uses)
4. [`defs.pml`: the shared contract](#4-defspml-the-shared-contract)
5. [`02_final.pml`: the Marketplace](#5-02_finalpml-the-marketplace)
6. [`02_final.pml`: the PaymentService](#6-02_finalpml-the-paymentservice)
7. [`participants.pml`: Seller and Buyer](#7-participantspml-seller-and-buyer)
8. [`init`: starting the system](#8-init-starting-the-system)
9. [`properties.pml`: the 12 LTL properties](#9-propertiespml-the-12-ltl-properties)
10. [`01_naive.pml`: the buggy model](#10-01_naivepml-the-buggy-model)
11. [`03_two_listings.pml`: two listings](#11-03_two_listingspml-two-listings)
12. [Requirements traceability (FR-1 to FR-12, Assumptions 1 to 7)](#12-requirements-traceability)
13. [Walking through complete runs](#13-walking-through-complete-runs)
14. [How the model is verified (commands and results)](#14-how-the-model-is-verified)
15. [Expected questions and answers](#15-expected-questions-and-answers)
16. [Known limitations (say them before they are asked)](#16-known-limitations)
17. [Glossary](#17-glossary)

---

## 1. The big picture

An online ticket resale platform: a **seller** lists one ticket, **N buyers** compete for it, a **marketplace** coordinates everything, and a **payment service** holds the buyer's money in **escrow** until the ticket is delivered.

Six PROMELA processes run concurrently and talk only through bounded FIFO channels:

```text
                    mkt_req [4]  {msg, sender_id, res_id}
   Buyer(0) ──────┐
   Buyer(1) ──────┼──────────────►  Marketplace  ── pay_req [2] {cmd, b, r} ──►  PaymentService
   Seller   ──────┘                 (owns the      ◄── pay_resp [2] {reply, b, r} ──
                                     listing state)
   Buyer(i) ◄── buyer_ch[i] [2] {reply, res_id} ──┘
   Seller   ◄── seller_ch  [2] {reply}          ──┘
```

Processes: `init`, `Marketplace`, `PaymentService`, `Seller`, `Buyer(0)`, `Buyer(1)`. That makes 6 processes, which is why weak fairness needs `-DNFAIR=3`.

The listing follows this state machine (FR-1, FR-4 to FR-11):

```text
                 reserve(b)                charge_ok(b,r) matching            deliver
   AVAILABLE ───────────────► RESERVED ───────────────────────► PAID ───────────────► DELIVERED
      │   ▲                      │                               │                       │
      │   └── charge_fail / ─────┘                               │ delivery_timeout      │ confirm(b,r) or
      │       cancel / res_timeout                               ▼                       │ confirm_timeout
      │ withdraw                                              REFUNDED (terminal)        ▼
      ▼                                                                               SETTLED (terminal)
   WITHDRAWN (terminal)
```

Three files describe the system and two files describe the checks:

| File | Role |
| :--- | :--- |
| `models/defs.pml` | Shared constants, message types, channels, global state, ghost variables, helper macros |
| `models/participants.pml` | `Seller()` and `Buyer(id)`, shared by both models |
| `models/02_final.pml` | Hardened model: `Marketplace`, `PaymentService`, `init` (passes everything) |
| `models/01_naive.pml` | Buggy model: same structure with 5 tagged bugs (fails S1, S4, S5, S7) |
| `models/properties.pml` | The 12 LTL formulas S1–S7 and L1–L5, included by both models |
| `models/03_two_listings.pml` | Self-contained 2-listing extension for the scalability study |

### 1.1 The specification in one place

Source: [docs/revised_project_proposal.md](docs/revised_project_proposal.md). This is what the model must satisfy; everything in the code traces back to it (§12).

**Why model checking (proposal §5).** The Marketplace handles one message at a time, but buyers, seller and payment service run independently and talk through buffered channels. The dangerous bugs only appear in particular interleavings, which ordinary testing rarely hits:

| Hazard | Example |
| :--- | :--- |
| Competing buyers | Two buyers send `reserve` at the same time; exactly one may win, the other must get a rejection |
| Stale payment (ABA) | A late `charge_ok` from an expired reservation arrives after the same buyer has made a new reservation |
| Racing cancel / withdraw / timeout | `cancel` in flight together with `charge_ok` or `res_timeout`; `withdraw` racing with `reserve` |
| Delivery vs deadline | In `PAID`, the seller's `deliver` and `delivery_timeout` happen at the same time |
| Money in transit | Money has left the buyer but the Marketplace has not yet seen `charge_ok`; money must still be conserved |

**Functional requirements (proposal §6, condensed).**

| FR | Requirement |
| :--- | :--- |
| FR-1 | A new listing starts in `AVAILABLE`, `current_buyer = NONE`, `current_res_id = 0` |
| FR-2 | The Marketplace processes commands, payment results and timeouts **one at a time**, finishing each transition before the next |
| FR-3 | Every user command (`reserve`, `withdraw`, `cancel`, `deliver`, `confirm`) gets an explicit accepted/rejected reply, so no sender blocks forever |
| FR-4 | `reserve(b)` in `AVAILABLE` succeeds: go to `RESERVED`, create a fresh, increasing reservation id `r`, record `(b, r)`, reply `accepted(r)`. In any other state: rejected. Competing requests: the first processed wins |
| FR-5 | `withdraw` in `AVAILABLE`: go to `WITHDRAWN` (terminal), reply accepted. Otherwise rejected |
| FR-6 | On accepting `reserve(b)` with id `r`: send `charge(b, r)` to the payment service and enable `res_timeout` |
| FR-7 | `charge_ok(b, r)` in `RESERVED` matching the active `(b, r)`: go to `PAID`, money committed to escrow, delivery deadline enabled |
| FR-8 | In `RESERVED`, return to `AVAILABLE` on (a) matching `charge_fail`, (b) matching `cancel`, (c) `res_timeout`. A non-matching or out-of-state `cancel` is rejected |
| FR-9 | A `charge_ok` that does not match the active reservation (or arrives outside `RESERVED`) does not change the listing; the Marketplace immediately sends `refund(b, r)` |
| FR-10 | In `PAID`, `deliver` and `delivery_timeout` race; the first processed wins: (a) `deliver` → `DELIVERED`, later timeout ignored; (b) timeout → `REFUNDED` + `refund(current_buyer, current_res_id)`, later `deliver` rejected |
| FR-11 | In `DELIVERED`, settlement on (a) matching `confirm(b, r)` from the active buyer or (b) `confirm_timeout` (implicit confirmation): go to `SETTLED`, send `payout`; later confirms rejected |
| FR-12 | Each buyer makes at most `K` reservation attempts (finite state space) |

**Assumptions (proposal §7).**

| # | Assumption |
| :---: | :--- |
| 1 | Channels are bounded FIFO queues; they do not lose, duplicate or reorder messages |
| 2 | Only these faults occur: failed charge, buyer cancellation/abandonment, seller withdrawal, seller non-delivery |
| 3 | The Marketplace handles one message or timeout to completion before reading the next |
| 4 | Every `charge(b, r)` is eventually answered with `charge_ok` or `charge_fail` |
| 5 | Price is fixed at 1 unit; no fees, search, accounts or security; no buyer cancellation or dispute after `PAID` |
| 6 | Each timed state has a finite timeout (`res_timeout` in `RESERVED`, `delivery_timeout` in `PAID`, `confirm_timeout` in `DELIVERED`) |
| 7 | The payment service keeps an integer ledger: buyers' balances, `escrow`, `seller_bal`; total `B0`; charge, refund and payout each move 1 unit atomically; a stale charge stays counted in escrow until refunded |

**Properties (proposal §8).** Safety must hold in every reachable state; liveness must hold under weak fairness.

| ID | Name | In one sentence |
| :--- | :--- | :--- |
| S1 | At-most-once sale | `PAID` is entered at most once, and afterwards `(current_buyer, current_res_id)` never changes |
| S2 | Mutual exclusion of reservations | While `RESERVED`, no other buyer can reserve |
| S3 | Withdrawal integrity | Withdraw only from `AVAILABLE`; a withdrawn listing is never reserved or sold |
| S4 | No stale charge acceptance | A non-matching `charge_ok` never leads to `PAID` and is never paid out to the seller |
| S5 | Confirmed delivery before payout | The seller is paid only after `DELIVERED` and confirmation (explicit or by timeout) |
| S6 | Single settlement per charge | At most one payout or refund per held charge, only on the Marketplace's command |
| S7 | Strict money conservation | Σ balances + escrow + seller_bal = `B0`, all non-negative, in every state |
| L1 | Reservation termination | Every reservation eventually ends (`AVAILABLE` or `PAID`) |
| L2 | Non-delivery refund | If the seller does not deliver, the listing eventually reaches `REFUNDED` and the buyer is refunded |
| L3 | Escrow resolution | Every held charge is eventually paid out or refunded; escrow returns to 0 |
| L4 | Late-payment refund | Every stale successful charge is eventually refunded |
| L5 | Post-sale termination | Once `PAID`, the listing eventually reaches `SETTLED` or `REFUNDED` |

**Configurations.** Base: 1 seller, N = 2 buyers, 1 listing, K = 2. Scalability study: N ∈ {2, 3, 4}, varying K, and 2 listings (`03_two_listings.pml`), recording states, transitions, memory and time.

---

## 2. Repository map and ownership

The course grades individually, so every section of code and report must show who is responsible.

| Path | Owner | Content |
| :--- | :--- | :--- |
| `models/defs.pml` | M1 Khang (v2 contract) + M3 Nhan (additions) | M3 added `charge_payer[]`, `LEDGER_OK`, `payout_res`, `violation_bad_withdraw`, the three `OBS_*` hooks |
| `models/02_final.pml` Marketplace, `init` | M1 Khang | Lines tagged `[M3]` (atomic wrappers, observer calls, local resets, `end_active`) were added by M3 |
| `models/02_final.pml` PaymentService | M3 Nhan | Atomic escrow ledger |
| `models/participants.pml` | M2 Uy | Seller and Buyer (originally written by M3 as a reference, signed off by M2) |
| `models/properties.pml` | M3 Nhan | All 12 LTL properties |
| `models/01_naive.pml` | M3 Nhan | Naive model with BUG-1 to BUG-5 |
| `models/03_two_listings.pml` | M2 Uy | M = 2 listings |
| `trails/01_naive_{S1,S4,S5,S7}.trail` | M3 (regenerated by M1 after the refactor) | Shortest counterexamples |
| `scripts/run_checks.sh`, `results/` | M4 Kiet | Verification runner and `metrics.csv` (still the skeleton, see §16) |
| Scalability study, final report, slides | M4 Kiet | N = 2, 3, 4, varying K, 2 listings; compiles all sections |
| `docs/m1_…`, `docs/m2_…`, `docs/m3_…` | M1, M2, M3 | Report sections (M4's verification/scalability section still to come) |

---

## 3. PROMELA crash course (only what this project uses)

| Construct | Meaning | Where we use it |
| :--- | :--- | :--- |
| `proctype P() { … }` | A process type (like a thread's code) | `Marketplace`, `PaymentService`, `Seller`, `Buyer` |
| `run P()` | Start a process instance | `init` |
| `init { … }` | The first process, starts the others | end of `02_final.pml` |
| `byte` / `short` / `bool` | 0..255 unsigned / signed 16-bit / true-false | `short` for money so a negative balance is visible (a `byte` would wrap 0 − 1 to 255) |
| `mtype:state = {…}` | Named enumeration (SPIN ≥ 6.3 allows several named sets) | `mtype:state` for listing states, `mtype:msg` for messages |
| `chan c = [2] of {mtype:msg, byte, byte}` | Buffered FIFO channel with 2 slots, each message has 3 fields | all channels |
| `c ! a, b, c` or `c ! a(b, c)` | Send (blocks if the channel is full) | `pay_req ! charge(b, r)` |
| `c ? x, y, z` | Receive (blocks if empty) | `mkt_req ? msg, b, r` |
| `nfull(c)`, `nempty(c)` | "not full", "not empty" (the negated forms `!full`, `!empty` are not allowed because they would break partial-order reduction) | Marketplace guards |
| `if :: g1 -> … :: g2 -> … fi` | Choice: any branch whose guard is true may be taken; if several are true SPIN explores **all** of them (non-determinism) | everywhere |
| `do :: … od` | Loop with the same choice rule; `break` leaves it | main loops |
| `else` | Taken only if no other guard is true | rejection branches |
| `skip` | Do nothing (always executable) | "stay silent" choices |
| `atomic { … }` | Run the block without other **processes** interleaving. If a statement inside blocks, atomicity is lost there and resumes later | message handlers |
| `d_step { … }` | One single deterministic, indivisible transition. No intermediate states are stored or seen by the never claim. It must not block in the middle | every state/ledger update |
| `inline f(x) { … }` | Macro-like inline code (textual substitution, not a function call) | `OBS_*`, `REPLY_BUYER`, `HANDLE_REFUND_OK` |
| `#define`, `#if`, `#include` | C preprocessor (SPIN runs `cpp` first) | constants, `N`-specific sums, file includes |
| `assert(e)` | Error if `e` is false | `assert(LEDGER_OK)` in the PaymentService |
| `end…:` label | Marks a valid place for a process to stop (not a deadlock) | `end_active`, `end_mkt`, `end_payment`, `end_seller`, `end_buyer` |
| `ltl name { formula }` | An LTL property; SPIN converts its negation to a never claim (Büchi automaton) | `properties.pml` |

LTL operators: `[]` = always, `<>` = eventually, `->` = implies, `&&`, `||`, `!`. We never use `X` (next).

---

## 4. `defs.pml`: the shared contract

[models/defs.pml](models/defs.pml) is included by both `01_naive.pml` and `02_final.pml`, so both models use exactly the same types, channels and variables.

### 4.1 Configuration constants ([defs.pml:11-29](models/defs.pml#L11-L29))

```promela
#ifndef N
#define N 2         /* Number of concurrent Buyers (N >= 2) */
#endif
#ifndef K
#define K 2         /* Bounded reservation attempts per Buyer (FR-12) */
#endif
#define INIT_BAL   K
#define B0         (N * INIT_BAL)
#define NO_BUYER   255
#define NO_RES     0
#define MAX_RES_ID ((N * K) + 2)
```

* `#ifndef` lets the scalability study override `N` and `K` from the command line (`spin -a -DN=3 …`).
* `INIT_BAL = K`: each buyer starts with enough money for all `K` attempts. Otherwise a buyer could run out of money while an old charge is still waiting for its refund, which would add irrelevant `charge_fail` paths. (Assumption 7, M2 doc §3.)
* `B0 = N · K = 4`: total money in the system. S7 checks that this never changes.
* `NO_BUYER = 255`: "nobody" (a `byte` can't be −1). `NO_RES = 0`: "no reservation"; real reservation ids start at 1.
* `MAX_RES_ID = N·K + 2 = 6`: size of the per-reservation arrays. Index 0 is `NO_RES`, ids 1..N·K are the most that can be issued (each buyer makes at most `K` attempts), and the extra slot is headroom. It is also a guard: no reservation is granted if `next_res_id` would leave the array.

Charge status codes ([defs.pml:26-29](models/defs.pml#L26-L29)): every reservation `r` has a settlement status `CHG_NONE → CHG_HELD → CHG_PAID_OUT | CHG_REFUNDED`. This is how S6 ("settled at most once") is enforced and observed.

### 4.2 States and messages ([defs.pml:34-61](models/defs.pml#L34-L61))

* `mtype:state` has the 7 listing states of the proposal (§4).
* `mtype:msg` has every message. Each user command has an `_ok`/`_fail` reply (FR-3). `charge` has `charge_ok`/`charge_fail`; `payout` and `refund` have only `_ok` because the hardened PaymentService never "fails" a valid settlement, it just rejects an invalid one.
* There is **no `pay` command**: the Marketplace sends `charge(b, r)` automatically when it grants a reservation (FR-6).

### 4.3 Channels ([defs.pml:66-71](models/defs.pml#L66-L71))

```promela
chan mkt_req     = [4] of { mtype:msg, byte, byte }; /* { msg_type, sender_id, res_id } */
chan buyer_ch[N] = [2] of { mtype:msg, byte };       /* { reply_msg, res_id } */
chan seller_ch   = [2] of { mtype:msg };             /* { reply_msg } */
chan pay_req     = [2] of { mtype:msg, byte, byte }; /* { cmd, buyer_id, res_id } */
chan pay_resp    = [2] of { mtype:msg, byte, byte }; /* { reply_msg, buyer_id, res_id } */
```

* Bounded, buffered, FIFO, lossless: exactly Assumption 1. SPIN channels never lose or reorder messages, so we get this for free.
* `mkt_req` has 4 slots. Each participant waits for its reply before sending again, so at most 3 requests (2 buyers + seller) are ever in flight and the queue never fills.
* Every message to the PaymentService carries `(b, r)`, so every money movement is bound to one reservation instance (the proposal's "why `res_id` is required").
* Capacities are small on purpose: each extra slot multiplies the state space.

### 4.4 Global listing state and ledger ([defs.pml:76-104](models/defs.pml#L76-L104))

```promela
mtype:state ticket_state = AVAILABLE;      /* FR-1 */
byte current_buyer  = NO_BUYER;            /* FR-1 */
byte current_res_id = NO_RES;              /* FR-1 */
byte next_res_id    = 1;                   /* FR-4: monotonic counter */
bool deliveryConfirmed = false;            /* FR-11 */

short balance[N] = INIT_BAL;               /* Assumption 7 */
short escrow     = 0;
short seller_bal = 0;
byte charge_status[MAX_RES_ID];            /* S6 */
byte charge_payer[MAX_RES_ID];             /* who paid for r */
```

* The three initial values are FR-1 word for word.
* `next_res_id` only ever increases, so ids are unique across all attempts (FR-4).
* Money is `short` (signed), so a bug that makes a balance negative is detectable.
* `charge_payer[r]` (M3) records who was charged for `r`, so a refund can only go back to that buyer.

`SUM_BUYER_BAL` and `ALL_BAL_NONNEG` ([defs.pml:89-100](models/defs.pml#L89-L100)) are written out for `N = 2, 3, 4` because PROMELA has no loops inside expressions. LTL formulas must be pure expressions. Any other `N` stops compilation with `#error`.

`LEDGER_OK` ([defs.pml:105](models/defs.pml#L105)) is the money-conservation and buyer-cap predicate (S7):

```promela
#define LEDGER_OK ((SUM_BUYER_BAL + escrow + seller_bal == B0) && ALL_BAL_NONNEG && ALL_BAL_LE_INIT && escrow >= 0 && seller_bal >= 0)
```

It is used twice: by `ltl S7 { [] LEDGER_OK }` and by `assert(LEDGER_OK)` inside every ledger `d_step`. `ALL_BAL_LE_INIT` guarantees no buyer can ever profit above `INIT_BAL` from a misdirected refund.

### 4.5 Ghost (history) variables ([defs.pml:115-128](models/defs.pml#L115-L128))

LTL can only talk about the **current state**. Some properties talk about **history** ("PAID was entered at most once") or **events** ("a stale payment was accepted"). Ghost variables record that history so a state formula can check it.

| Ghost | Set where | Used by |
| :--- | :--- | :--- |
| `sale_count`, `sale_buyer`, `sale_res_id`, `ever_paid` | `charge_ok` → `PAID` d_step | S1, S3, L2 |
| `ever_delivered` | `deliver` → `DELIVERED` d_step | S3, S5, L2 |
| `stale_refund_pending` | +1 on stale `charge_ok`, −1 on its `refund_ok` | L4 |
| `payout_res` | PaymentService payout d_step | S4 |
| `violation_mutex_reserve` | `OBS_RESERVE_GRANT()` | S2 |
| `violation_bad_cancel` | `OBS_CANCEL(b, r)` | S2 |
| `violation_bad_withdraw` | `OBS_WITHDRAW()` | S3 |
| `violation_stale_accept` | `OBS_CHARGE_ACCEPT(b, r)`, `OBS_CHARGE_FAIL(b, r)` | S4 |
| `violation_bad_confirm` | `OBS_CONFIRM(b, r)` | S5 |
| `violation_dup_settlement` | PaymentService duplicate-charge & settlement guards | S6 |

Two rules make ghosts safe:

1. **They are never read in a protocol guard**, so they cannot change behaviour. They only record.
2. **They are updated in the same `d_step` as the event they observe**, so a property never sees a state where the event happened but the ghost was not yet updated.

They are deliberately **not declared `hidden`**: hidden variables are left out of the state vector, so two states that differ only in a ghost would be merged and the claim could miss a violation.

### 4.6 Observer hooks ([defs.pml:139-150](models/defs.pml#L139-L150))

```promela
inline OBS_RESERVE_GRANT() {
    violation_mutex_reserve = (violation_mutex_reserve || ticket_state != AVAILABLE ||
                               current_buyer != NO_BUYER || current_res_id != NO_RES)
}
inline OBS_CANCEL(ob, ores) {
    violation_bad_cancel = (violation_bad_cancel || ticket_state != RESERVED ||
                            ob != current_buyer || ores != current_res_id || ores == NO_RES)
}
inline OBS_WITHDRAW() {
    violation_bad_withdraw = (violation_bad_withdraw || ticket_state != AVAILABLE)
}
inline OBS_CHARGE_ACCEPT(ob, ores) {
    violation_stale_accept = (violation_stale_accept || ticket_state != RESERVED ||
                              ob != current_buyer || ores != current_res_id || ores == NO_RES)
}
inline OBS_CHARGE_FAIL(ob, ores) {
    violation_stale_accept = (violation_stale_accept || ticket_state != RESERVED ||
                              ob != current_buyer || ores != current_res_id || ores == NO_RES)
}
inline OBS_CONFIRM(ob, ores) {
    violation_bad_confirm = (violation_bad_confirm || ticket_state != DELIVERED ||
                             ob != current_buyer || ores != current_res_id || ores == NO_RES)
}
```

Each hook is called as the **first statement** of the `d_step` that performs the transition, so it judges the transition against the **pre-state** ("was the listing really AVAILABLE when the reservation was granted?"). The flag is sticky (`old || new`): once set it stays set, so `[] !flag` catches it. Both models call the same hooks in the same places, so they are measured with the same yardstick.

In the hardened model these flags can never become true, because the hook sits behind the correct guard. That's why we also run mutation tests (§9.4) to show the properties do detect faults.

### 4.7 Helpers ([defs.pml:130](models/defs.pml#L130), [defs.pml:155-173](models/defs.pml#L155-L173))

* `is_terminal`: the listing is `SETTLED`, `WITHDRAWN` or `REFUNDED`.
* `REPLY_BUYER(b, msg, r)`: send a reply only if `b` is a real buyer id (`b < N`). This protects the array index `buyer_ch[b]` from bad ids.
* `HANDLE_REFUND_OK(r)`: when a `refund_ok` arrives for a reservation that is **not** the sale's own (`r != sale_res_id`), it was a stale-payment refund, so `stale_refund_pending` is decremented (L4). A refund for the sale itself (after `delivery_timeout`) is not a stale refund and must not decrement.

---

## 5. `02_final.pml`: the Marketplace

[models/02_final.pml:23-205](models/02_final.pml#L23-L205), owner M1 Khang. The Marketplace is the **only** process that changes the listing state. It serializes everything (FR-2): one message or timeout at a time, each handled to completion.

### 5.1 Structure: two phases

```text
end_active:  do                                   ← Phase 1: listing is alive
             :: is_terminal -> break
             :: atomic { handle one user command  (from mkt_req) }
             :: atomic { handle one payment reply (from pay_resp) }
             :: res_timeout / delivery_timeout / confirm_timeout
             od;
end_mkt:     do                                   ← Phase 2: listing is finished
             :: atomic { reject any late user command }
             :: atomic { refund any late charge_ok }
             od
```

Why two phases ([M1 doc §3.4](docs/m1_architecture_and_marketplace.md)): after the listing reaches a terminal state, messages can still be in flight. A late command must still get its `_fail` reply (FR-3, so no participant blocks), and a late `charge_ok` must still be refunded (FR-9, L3, L4). Without Phase 2 that money would sit in escrow forever.

The `end_active:` and `end_mkt:` labels mark both loops as valid places to stop. An unsold listing where every buyer has used its `K` attempts is a legitimate quiet end, not a deadlock.

Inside each `do`, **every enabled branch is a possibility SPIN explores**. If a user command is waiting *and* a payment reply is waiting *and* the timeout is enabled, SPIN tries all three orders. That's how the races of proposal §5 are covered.

### 5.2 The user-command handler ([02_final.pml:36-109](models/02_final.pml#L36-L109))

```promela
:: atomic { (nfull(pay_req) && nempty(mkt_req)) ->
    mkt_req ? msg, b, r;
    if
    :: msg == reserve  -> …
    :: msg == withdraw -> …
    :: msg == cancel   -> …
    :: msg == deliver  -> …
    :: msg == confirm  -> …
    :: else -> skip
    fi;
    msg = 0; b = 0; r = 0; assigned_r = 0
   }
```

* **Guard `nfull(pay_req) && nempty(mkt_req)`:** take a command only if one is waiting **and** there is room to send to the PaymentService. Handling a command may send `charge` or `payout`. Without `nfull(pay_req)` there is a circular wait: the Marketplace blocks sending to a full `pay_req`, while the PaymentService blocks sending to a full `pay_resp` that only the Marketplace reads. That would be a deadlock ([M1 doc §3.3](docs/m1_architecture_and_marketplace.md)).
* **`atomic`:** the handler is "receive on a channel only the Marketplace reads → one `d_step` other processes can see → sends on channels only the Marketplace writes". Lipton's reduction argument says such a block can be made atomic without hiding behaviour: moving the receive later or the sends earlier changes nothing another process can observe. Assumption 3 alone would **not** justify it (Assumption 3 only says the Marketplace does not interleave with itself). Checked: `models/04_no_atomic.pml` (no atomic anywhere) gives the same 13 results at K = 1 ([M3 doc §3](docs/m3_ltl_and_counterexamples.md)).
* **`msg = 0; b = 0; r = 0; assigned_r = 0`:** these locals are dead after the handler. Resetting them inside the atomic means two states that differ only in "which message was handled last" become identical and are stored once. Measured: K = 1 went from 1,478,263 to 298,241 states.

**reserve** (FR-4, FR-6), [02_final.pml:39-54](models/02_final.pml#L39-L54):

```promela
:: msg == reserve ->
    if
    :: (ticket_state == AVAILABLE && b < N && next_res_id < MAX_RES_ID) ->
        d_step {
            OBS_RESERVE_GRANT();            /* S2 observer, pre-state */
            assigned_r = next_res_id;
            current_res_id = assigned_r;
            next_res_id++;                  /* fresh, monotonic id */
            current_buyer = b;
            ticket_state = RESERVED
        };
        buyer_ch[b] ! reserve_ok(assigned_r);   /* FR-3/FR-4: accepted(r) */
        pay_req ! charge(b, assigned_r)         /* FR-6: auto-charge */
    :: else ->
        REPLY_BUYER(b, reserve_fail, NO_RES)    /* FR-4: rejected in any other state */
    fi
```

"First processed wins" (FR-4) comes from the FIFO channel plus serialized handling: the first `reserve` read moves the listing to `RESERVED`, so every later one fails the guard.

**withdraw** (FR-5), [02_final.pml:56-66](models/02_final.pml#L56-L66): only from `AVAILABLE`, goes to `WITHDRAWN` (terminal), replies `withdraw_ok`; otherwise `withdraw_fail`. `OBS_WITHDRAW()` checks the pre-state for S3.

**cancel** (FR-8(b)), [02_final.pml:68-79](models/02_final.pml#L68-L79):

```promela
:: (ticket_state == RESERVED && b == current_buyer && r == current_res_id && r != NO_RES && b < N) ->
    d_step { current_buyer = NO_BUYER; current_res_id = NO_RES; ticket_state = AVAILABLE };
    buyer_ch[b] ! cancel_ok(r)
:: else -> REPLY_BUYER(b, cancel_fail, r)
```

* Only the active `(b, r)` in `RESERVED` may cancel. A spoofed cancel, a stale cancel, or a cancel after `PAID` is rejected (FR-8, Assumption 5: no post-PAID cancellation).
* **Important: cancel does not send a refund.** At this moment the charge may still be pending or may be declined. If it later succeeds, the `charge_ok` arrives for a reservation that is no longer active, so it is stale and gets refunded by FR-9. This is exactly what BUG-4a gets wrong in the naive model.

**deliver** (FR-10(a)), [02_final.pml:81-91](models/02_final.pml#L81-L91): only in `PAID`, goes to `DELIVERED`, sets the ghost `ever_delivered`, replies `deliver_ok`. If `delivery_timeout` was processed first, the listing is `REFUNDED` and `deliver` is rejected with `deliver_fail` (FR-10(b)).

**confirm** (FR-11(a)), [02_final.pml:93-104](models/02_final.pml#L93-L104):

```promela
:: (ticket_state == DELIVERED && b == current_buyer && r == current_res_id && r != NO_RES && b < N) ->
    d_step { deliveryConfirmed = true; ticket_state = SETTLED };
    pay_req ! payout(b, r);
    buyer_ch[b] ! confirm_ok(r)
```

Only the winning buyer, with the winning reservation, only in `DELIVERED`. `deliveryConfirmed` and `SETTLED` are set **before** the payout is sent, so whenever `seller_bal > 0`, S5's condition is already true.

### 5.3 The payment-reply handler ([02_final.pml:112-152](models/02_final.pml#L112-L152))

No `nfull(pay_req)` guard here, on purpose. Reading from `pay_resp` frees a slot that the PaymentService may be waiting for, so it can always make progress. This asymmetry is what prevents the circular deadlock.

**charge_ok** (FR-7, FR-9), [02_final.pml:114-129](models/02_final.pml#L114-L129):

```promela
:: msg == charge_ok ->
    if
    :: (ticket_state == RESERVED && b == current_buyer && r == current_res_id && r != NO_RES) ->
        d_step {
            OBS_CHARGE_ACCEPT(b, r);         /* S4 observer */
            ever_paid = true; sale_count++;  /* S1 ghosts */
            sale_buyer = b; sale_res_id = r;
            ticket_state = PAID              /* FR-7 */
        }
    :: else ->
        d_step { stale_refund_pending++ };   /* L4 ghost: a refund is owed */
        pay_req ! refund(b, r)               /* FR-9: refund the stale payment immediately */
    fi
```

The four-part guard is the heart of the protocol:

* `ticket_state == RESERVED`: no re-entry into `PAID` (prevents BUG-1, protects S1);
* `b == current_buyer`: payment from the right buyer;
* `r == current_res_id`: **for the right reservation, which solves ABA** (prevents BUG-2, protects S4);
* `r != NO_RES`: never match the "no reservation" value.

**charge_fail** (FR-8(a)), [02_final.pml:131-141](models/02_final.pml#L131-L141): if it matches the active `(b, r)` in `RESERVED`, release to `AVAILABLE`. Otherwise ignore it: no money was taken, so nothing has to be undone.

**refund_ok**: `HANDLE_REFUND_OK(r)` (L4 bookkeeping). **payout_ok**: nothing to do.

### 5.4 Abstract timeouts ([02_final.pml:155-175](models/02_final.pml#L155-L175))

PROMELA has no clock. Each timeout is modelled as a transition that is **always enabled while its state lasts**, so SPIN tries it at every possible moment: before, between and after every other event. That covers every real timing.

```promela
:: d_step { (ticket_state == RESERVED) ->                       /* FR-8(c) res_timeout */
       current_buyer = NO_BUYER; current_res_id = NO_RES; ticket_state = AVAILABLE }

:: atomic { (ticket_state == PAID && nfull(pay_req)) ->         /* FR-10(b) delivery_timeout */
       ticket_state = REFUNDED;
       pay_req ! refund(current_buyer, current_res_id) }

:: atomic { (ticket_state == DELIVERED && nfull(pay_req)) ->    /* FR-11(b) confirm_timeout */
       d_step { deliveryConfirmed = true; ticket_state = SETTLED };
       pay_req ! payout(current_buyer, current_res_id) }
```

* SPIN's built-in `timeout` keyword was **not** used. It fires only when the whole system is blocked, so it would never race with an in-flight message, and these races are what we want to verify ([M1 doc §3.5](docs/m1_architecture_and_marketplace.md)).
* `delivery_timeout` and `confirm_timeout` send to `pay_req`, so they also need `nfull(pay_req)`.
* `res_timeout` sends no refund. If the charge already succeeded or later succeeds, its `charge_ok` is stale and FR-9 refunds it.
* After `PAID`, `current_buyer` and `current_res_id` are never cleared, so the refund or payout goes to the sale's own `(b, r)`.

### 5.5 Phase 2: terminal drain ([02_final.pml:179-204](models/02_final.pml#L179-L204))

* A late user command gets its `_fail` reply (FR-3).
* A late `charge_ok` is refunded (FR-9).
* A `refund_ok` is bookkept (L4).
* The listing state never changes again (S3's "stays WITHDRAWN").

---

## 6. `02_final.pml`: the PaymentService

[models/02_final.pml:229-286](models/02_final.pml#L229-L286), owner M3 Nhan. It implements Assumption 7: an atomic integer escrow ledger.

```promela
proctype PaymentService() {
    mtype:msg cmd; byte b, r;
end_payment:
    do
    :: atomic { pay_req ? cmd, b, r ->
        if
        :: cmd == charge -> …
        :: cmd == payout -> …
        :: cmd == refund -> …
        :: else -> assert(false)        /* only these three travel on pay_req */
        fi;
        cmd = 0; b = 0; r = 0
       }
    od
}
```

### 6.1 charge ([02_final.pml:237-249](models/02_final.pml#L237-L249))

```promela
:: cmd == charge ->
    if
    :: (r > NO_RES && r < MAX_RES_ID && charge_status[r] != CHG_NONE) ->
        violation_dup_settlement = true;    /* rejected: duplicate charge for same r */
        pay_resp ! charge_fail(b, r)
    :: else ->
        if
        :: (b < N && r > NO_RES && r < MAX_RES_ID && charge_status[r] == CHG_NONE && balance[b] >= 1) ->
            d_step {
                balance[b]--; escrow++;                     /* 1 unit buyer → escrow */
                charge_status[r] = CHG_HELD; charge_payer[r] = b;
                assert(LEDGER_OK)
            };
            pay_resp ! charge_ok(b, r)
        :: pay_resp ! charge_fail(b, r)                     /* the gateway may always decline */
        fi
    fi
```

* **Non-deterministic gateway:** the second inner branch has no guard, so even when the buyer has money, SPIN explores both "approved" and "declined". This exercises FR-8(a) and the cancel-vs-decline race.
* **Always answers (Assumption 4):** every `charge` produces exactly one `charge_ok` or `charge_fail`.
* `charge_status[r] == CHG_NONE`: a reservation can be charged only once; a duplicate `charge(b, r)` sets `violation_dup_settlement` (caught by S6) and replies `charge_fail(b, r)`.
* Bounds checks (`b < N`, `0 < r < MAX_RES_ID`) protect array indexes.

### 6.2 payout ([02_final.pml:274-287](models/02_final.pml#L274-L287))

```promela
:: cmd == payout ->
    if
    :: (b < N && r > NO_RES && r < MAX_RES_ID && charge_status[r] == CHG_HELD && charge_payer[r] == b) ->
        d_step { escrow--; seller_bal++; charge_status[r] = CHG_PAID_OUT; payout_res = r; assert(LEDGER_OK) };
        pay_resp ! payout_ok(b, r)
    :: else -> violation_dup_settlement = true      /* rejected: unbacked, duplicate, or wrong-payer payout */
    fi
```

### 6.3 refund ([02_final.pml:266-278](models/02_final.pml#L266-L278))

```promela
:: cmd == refund ->
    if
    :: (b < N && r > NO_RES && r < MAX_RES_ID && charge_status[r] == CHG_HELD && charge_payer[r] == b) ->
        d_step { escrow--; balance[b]++; charge_status[r] = CHG_REFUNDED; assert(LEDGER_OK) };
        pay_resp ! refund_ok(b, r)
    :: else -> violation_dup_settlement = true
    fi
```

### 6.4 The design rules (key points to explain)

1. **One `d_step` per ledger mutation.** Taking from one account and adding to another is a single indivisible transition. No process and no never claim can observe "money in the air", so S7 holds in **every** state, including all intermediate states the proposal mentions.
2. **Reject, never clamp.** A payout or refund for a charge that is not `HELD` (never charged, declined, already settled) moves **no** money. The attempt is recorded in `violation_dup_settlement`, so S6 turns a protocol error into a readable counterexample. The naive model does the opposite (BUG-4b) and creates money.
3. **Refunds go to the payer.** `charge_payer[r] == b` means a Marketplace bug can never redirect a refund to someone else.
4. **Defence in depth.** `assert(LEDGER_OK)` after every mutation checks S7 even in runs without the LTL claim (for example the deadlock run).
5. **Single settlement (S6)** comes from the status machine `NONE → HELD → PAID_OUT | REFUNDED`: only a `HELD` charge can be settled, and settling it moves it out of `HELD`.

A rejected payout or refund sends no reply. That's fine: the Marketplace never waits for `payout_ok`/`refund_ok`; it consumes them asynchronously.

---

## 7. `participants.pml`: Seller and Buyer

[models/participants.pml](models/participants.pml), owner M2 Uy. Included by both models, so the naive and the final model differ **only** in Marketplace and PaymentService.

Design rules (header of the file, M2 doc §4):

* every command is followed immediately by reading its reply (FR-3);
* each "decide → send → wait for reply" is one `atomic` block. When the reply is not there yet, the receive blocks, atomicity is suspended, and the Marketplace and PaymentService run;
* every non-deterministic choice is made **once** (flags `withdraw_tried`, `deliver_decided`, `confirm_decided`, `spoofed`, counter `attempts`). There are no busy loops of `skip`, which would create fake infinite runs and hide or fake liveness results;
* when nothing is left to do, the process blocks at its `end_` label, which is a valid end state.

### 7.1 Seller ([participants.pml:28-54](models/participants.pml#L28-L54))

```promela
end_seller:
do
:: atomic { (ticket_state == AVAILABLE && !withdraw_tried) ->        /* FR-5 */
     withdraw_tried = true;
     mkt_req ! withdraw(SELLER_ID, NO_RES);
     seller_ch ? reply; reply = 0 }
:: atomic { (ticket_state == PAID && !deliver_decided) ->            /* FR-10 */
     deliver_decided = true;
     if
     :: mkt_req ! deliver(SELLER_ID, NO_RES); seller_ch ? reply; reply = 0
     :: skip              /* non-delivery (Assumption 2): delivery_timeout must refund (L2) */
     fi }
od
```

* The seller may try to withdraw once while it sees `AVAILABLE`. This races with buyers' `reserve` (proposal §5).
* In `PAID`, the seller either delivers (racing with `delivery_timeout`) or never delivers (the seller-non-delivery fault).

### 7.2 Buyer ([participants.pml:56-105](models/participants.pml#L56-L105))

Three possible actions:

**Reserve** (FR-4, FR-8(b), FR-12), [participants.pml:67-82](models/participants.pml#L67-L82):

```promela
:: atomic { (attempts < K && ticket_state == AVAILABLE) ->
     attempts++;
     mkt_req ! reserve(id, NO_RES);
     buyer_ch[id] ? reply, tmp_r;
     if
     :: reply == reserve_ok ->
          my_res = tmp_r;
          if
          :: mkt_req ! cancel(id, my_res); buyer_ch[id] ? reply, tmp_r   /* cancel */
          :: skip                                                         /* wait or abandon */
          fi
     :: else -> skip                                                      /* lost the race */
     fi;
     reply = 0; tmp_r = 0 }
```

* `attempts < K` is FR-12 (bounded attempts, so the state space is finite).
* The buyer only tries when it **sees** `AVAILABLE`. Both buyers (and the seller) can still see `AVAILABLE` at the same time and queue competing requests, so the race is kept. Only hopeless requests are pruned.
* After winning, the buyer either cancels (racing with `charge_ok`, `charge_fail` and `res_timeout`) or stays silent (abandonment). Both are Assumption 2 faults.

**Confirm** (FR-11(a)), [participants.pml:85-93](models/participants.pml#L85-L93): only the winning buyer, only in `DELIVERED`, once. It either confirms explicitly or stays silent, and then `confirm_timeout` settles.

**Spoof** (robustness), [participants.pml:96-103](models/participants.pml#L96-L103):

```promela
:: atomic { (!spoofed && current_buyer != id && current_buyer != NO_BUYER && !is_terminal) ->
     spoofed = true;
     if
     :: mkt_req ! cancel(id, 1);  buyer_ch[id] ? reply, tmp_r
     :: mkt_req ! confirm(id, 1); buyer_ch[id] ? reply, tmp_r
     fi; … }
```

Once per buyer, while **another** buyer holds the listing, it sends a cancel or confirm with a reservation it doesn't own. The final model must reject it with no effect. In the naive model this is exactly how BUG-3 is exposed (the S5 counterexample).

### 7.3 Why no `:: is_terminal -> break` in participants?

Every guard becomes false once the listing is terminal, so the participants stop anyway at their `end_` label. An explicit `break` would make SPIN explore every order in which the N+1 participants exit, which is pure waste. Removing it cut N = 2, K = 2 from 19,976,231 to 12,427,383 states.

---

## 8. `init`: starting the system

[02_final.pml:290-303](models/02_final.pml#L290-L303):

```promela
init {
    byte i = 0;
    atomic {
        run Marketplace(); run PaymentService(); run Seller();
        do :: i < N -> run Buyer(i); i++ :: else -> break od;
    }
}
```

All processes are created inside one `atomic`, so SPIN doesn't explore orderings in which some processes start before others are created. That would be irrelevant behaviour.

---

## 9. `properties.pml`: the 12 LTL properties

[models/properties.pml](models/properties.pml), owner M3 Nhan. Both models include the same file, so neither can be judged by a weaker version.

### 9.1 How SPIN checks a property

1. SPIN negates the formula and turns it into a **never claim** (a Büchi automaton) that runs in lockstep with the system.
2. **Safety (`[] P`)**: a violation is a *finite* path to a state where `P` is false. Built with `-DSAFETY`, SPIN reduces the claim to an assertion check and does a plain search.
3. **Liveness (`[] (P -> <> Q)`)**: a violation is an *infinite* path where `P` happened and `Q` never comes. SPIN looks for an **acceptance cycle** (`-a`) under **weak fairness** (`-f`).
4. **No `X` operator**: formulas without "next" are stutter-invariant (they don't care about steps that change nothing they observe). That is the condition for SPIN's **partial-order reduction** to stay correct.

### 9.2 Safety properties

| ID | Formula ([properties.pml](models/properties.pml)) | What it says | How it is observed |
| :--- | :--- | :--- | :--- |
| **S1** | `[] ((sale_count <= 1) && ((PAID \|\| DELIVERED \|\| SETTLED \|\| REFUNDED) -> (ever_paid && sale_count == 1)) && (ever_paid -> (current_buyer == sale_buyer && current_res_id == sale_res_id && sale_buyer != NO_BUYER && sale_res_id != NO_RES)))` | `PAID` entered at most once; post-payment states always latch ghosts; `(buyer, reservation)` never changes | `sale_count` counts entries into `PAID`; `sale_*` latch the first sale |
| **S2** | `[] (!violation_mutex_reserve && !violation_bad_cancel && (ticket_state == RESERVED -> (current_buyer != NO_BUYER && current_res_id != NO_RES)))` | Reservations granted only from `AVAILABLE` and canceled only by active `(b, r)`; `RESERVED` always has one holder | `OBS_RESERVE_GRANT`, `OBS_CANCEL` (pre-state checks) |
| **S3** | `[] (!violation_bad_withdraw && (ticket_state == WITHDRAWN -> (!ever_paid && !ever_delivered && current_buyer == NO_BUYER && current_res_id == NO_RES && seller_bal == 0 && [] (ticket_state == WITHDRAWN))))` | Withdraw only from `AVAILABLE`; withdrawn listing was never sold, has no active `r` or payout, stays withdrawn forever | `OBS_WITHDRAW`; the nested `[]` = "forever" |
| **S4** | `[] (!violation_stale_accept && (payout_res != NO_RES -> payout_res == sale_res_id))` | No stale `charge_ok` or `charge_fail` accepted; seller paid only for the sale's own reservation | `OBS_CHARGE_ACCEPT`, `OBS_CHARGE_FAIL`; `payout_res` set by PaymentService |
| **S5** | `[] (!violation_bad_confirm && (seller_bal > 0 -> (ever_delivered && deliveryConfirmed && ticket_state == SETTLED)))` | Confirm accepted only in `DELIVERED` for active `(b, r)`; seller paid only after delivery **and** confirmation | `OBS_CONFIRM`, real variables plus `ever_delivered` |
| **S6** | `[] (!violation_dup_settlement && seller_bal <= 1)` | No duplicate `charge` and no payout/refund of a non-`HELD` or wrong-payer charge; seller paid at most once | PaymentService duplicate-charge & settlement guards |
| **S7** | `[] LEDGER_OK` | Σ balances + escrow + seller = `B0`, `0 <= balance[b] <= INIT_BAL`, `escrow >= 0`, `seller_bal >= 0` in **every** state | pure state predicate |

S4 note: a stale payment may sit in escrow until it is refunded. That is not an S4 violation (the proposal says so explicitly); it is what L4 is about.

### 9.3 Liveness properties (checked with `-a -f`)

| ID | Formula | What it says |
| :--- | :--- | :--- |
| **L1** | `[] (ticket_state == RESERVED -> <> (ticket_state == AVAILABLE \|\| ticket_state == PAID))` | Every reservation ends |
| **L2** | `[] (ticket_state == PAID -> <> (ever_delivered \|\| (ticket_state == REFUNDED && charge_status[sale_res_id] == CHG_REFUNDED)))` | A paid ticket is delivered, or the buyer **actually** gets the money back (not just a state label) |
| **L3** | `[] (escrow > 0 -> <> (escrow == 0))` | Escrow always drains |
| **L4** | `[] ((stale_refund_pending > 0 \|\| (is_terminal && escrow > 0)) -> <> (stale_refund_pending == 0 && escrow == 0))` | Every late payment (including any still in `pay_resp` after termination) is refunded and escrow empties |
| **L5** | `[] (ticket_state == PAID -> <> ((ticket_state == SETTLED && seller_bal == 1 && charge_status[sale_res_id] == CHG_PAID_OUT) \|\| (ticket_state == REFUNDED && charge_status[sale_res_id] == CHG_REFUNDED)))` | Every sale reaches `SETTLED` with the seller paid out, or `REFUNDED` with the buyer refunded |

L2 note: a first draft used `(ticket_state == PAID && delivery_timed_out)` as the trigger. That is **vacuous**: the flag was set in the same step that left `PAID`, so the trigger could never be true and the property would pass for a silly reason. We replaced it, and the flag was later removed.

### 9.4 Why the properties are trustworthy

* **Non-vacuity (witness claims):** for each key scenario X we checked a claim "X never happens" on the final model. SPIN **violated** each one, which proves X is reachable: refund after non-delivery, settlement with payout, withdrawal, pending stale refund, the ABA situation, two charges held at once, a sale after three reservations.
* **Mutation tests** (14 single-fault mutants `A`–`M` rebuilt from `02_final.pml` by `scripts/m3_evidence.sh`):

| Mutant | Change | Caught by | Not caught by |
| :--- | :--- | :--- | :--- |
| A | `confirm_timeout` pays reservation 1 instead of `current_res_id` | S6 | S1, S4, S5, S7 |
| B | `charge_ok` guard drops `r == current_res_id` | S4, S1 | S7 |
| C | stale `charge_ok` not refunded | L3, L4 | S7, L1, L5 |
| I | `confirm_timeout` sends `refund` instead of `payout` | L5 | S4, S5, S6, S7, L2, L3, L4 |
| J | `confirm` drops `b == current_buyer` | S5, S6 | — |
| K | `cancel` drops `(b, r)` ownership check | S2 | — |
| L | `refund` drops `charge_payer[r] == b` and credits `balance[1 - b]` | S7 | — |
| M | `end_mkt` omits `pay_resp` drain | L4, L3 | — |

Mutant C is the key insight: stuck money is still **counted**, so S7 passes. Only liveness notices that it never comes back. Hence both safety and liveness are needed.

---

## 10. `01_naive.pml`: the buggy model

[models/01_naive.pml](models/01_naive.pml), owner M3 Nhan. It is identical to the final model (same `defs.pml`, `participants.pml`, `properties.pml`, same observer calls, same atomic handling) except for five tagged defects. So each counterexample points at a real bug, not at a modelling difference.

| Tag | Code | Plausible developer reasoning | Breaks |
| :--- | :--- | :--- | :--- |
| **BUG-1** | [01_naive.pml:136](models/01_naive.pml#L136): `(ticket_state == RESERVED \|\| ticket_state == PAID) && b == current_buyer` | "A duplicate payment confirmation is harmless" | S1: second `charge_ok` sells again, `sale_count = 2` |
| **BUG-2** | same line: no `r == current_res_id` | "Matching the buyer is enough" (the ABA mistake) | S4 (and S1) |
| **BUG-3** | [01_naive.pml:115](models/01_naive.pml#L115): confirm accepted in `PAID` or `DELIVERED`, no `(b, r)` check | "Confirming early is fine" | S5: seller paid without delivery; also L2 |
| **BUG-4a** | [01_naive.pml:95](models/01_naive.pml#L95): cancel sends `refund(b, r)` immediately | "The charge surely succeeded already" | S7 (with 4b) |
| **BUG-4b** | [01_naive.pml:260-283](models/01_naive.pml#L260-L283): payout/refund without `HELD` check, escrow clamped at 0 | "Trust the caller; never let escrow go negative" | S7 (money created), S6 |
| **BUG-5** | [01_naive.pml:148-150](models/01_naive.pml#L148-L150) and [L216](models/01_naive.pml#L216): stale `charge_ok` only counted, no refund sent | "Ignore payments we don't recognise" | L3, L4 |

**Why "missing atomicity" was not used as a bug:** the Marketplace is the only reader of its channels, so breaking a handler into pieces would only let the never claim see half-updated states. That is a modelling artefact, not a real protocol bug.

**Results** (N = 2, K = 2): fails S1, S4, S5, S6, S7, L2, L3, L4. Still holds deadlock freedom, S2, S3, L1, L5, everything the bugs don't touch. Its state space (38.5 M) is about 3× the final one, because the bugs enable extra behaviour.

**Trails** ([trails/](trails/)), produced with BFS so they are the **shortest**:

| Trail | Steps (BFS depth) | Story |
| :--- | :---: | :--- |
| `01_naive_S7.trail` | 37 | Buyer 1 reserves, cancels; gateway **declines**; cancel already sent a refund (BUG-4a); PaymentService refunds a charge that was never held (BUG-4b). Balances `[2, 3]`, total 5 ≠ 4 |
| `01_naive_S4.trail` | 43 | Buyer 1 reserves r = 1; `charge_ok(1,1)` in flight; `res_timeout`; buyer 1 reserves r = 2; stale `charge_ok(1,1)` accepted for r = 2 (BUG-2) |
| `01_naive_S5.trail` | 43 | Buyer 1 pays, listing `PAID`; buyer 0 spoofs `confirm(0, 1)`; accepted in `PAID` (BUG-3); seller paid, nothing delivered |
| `01_naive_S1.trail` | 53 | S4 prefix, then the real `charge_ok(1,2)` arrives in `PAID` and is accepted again (BUG-1); `sale_count = 2` |

Replay (from the repository root):

```bash
spin -t -k trails/01_naive_S7.trail -c models/01_naive.pml          # message sequence chart
spin -t -k trails/01_naive_S7.trail -p -g -l models/01_naive.pml    # every step, globals and locals
```

The first line of a trail file records which claim was violated, so no `-N` is needed (for `spin`, `-N` means "read a never claim from a file").

---

## 11. `03_two_listings.pml`: two listings

[models/03_two_listings.pml](models/03_two_listings.pml), owner M2 Uy. A **self-contained** copy of the hardened protocol for `M = 2` listings, used for the scalability study. What changes compared with `02_final.pml`:

* every per-listing variable becomes an array indexed by `l` (`ticket_state[M]`, `current_buyer[M]`, `seller_bal[M]`, the ghosts);
* every message carries an extra field `l` (which listing);
* one Marketplace, one PaymentService and **one shared escrow** serve both listings; `next_res_id` is global, so ids are unique across listings;
* `charge_listing[r]` records which listing a charge belongs to. Payout/refund must match it, or `violation_cross_listing` is set (included in S6). This is **cross-listing isolation**;
* `Seller(l)` per listing (7 processes in total); a Buyer can reserve either listing, `K` attempts in total;
* timeouts are written once as inline helpers (`RES_TIMEOUT`, `DELIVERY_TIMEOUT`, `CONFIRM_TIMEOUT`) and instantiated per listing;
* all LTL properties are restated per listing (conjunction over `l = 0, 1`).

Reported results (M2 doc §5, `M = 2, N = 2, K = 1`): deadlock and S1/S6/S7 pass with 11.58 M states (795 MB). L3 passes under `-DBITSTATE` (32.7 M states, 77 MB). Bitstate hashing is a **partial** search, so that L3 result is strong evidence, not an exhaustive proof.

---

## 12. Requirements traceability

### 12.1 Functional requirements

| FR | Requirement (short) | Implemented in `02_final.pml` / `participants.pml` | Verified by |
| :--- | :--- | :--- | :--- |
| FR-1 | Start `AVAILABLE`, no buyer, no reservation | [defs.pml:76-79](models/defs.pml#L76-L79) initial values | S2, S3 (initial state); every run starts here |
| FR-2 | Marketplace processes one event at a time | single `Marketplace` process; every handler in `atomic`, every update in `d_step` | all S-properties (no torn states) |
| FR-3 | Every user command gets an explicit reply | `_ok`/`_fail` in every branch, `REPLY_BUYER`, Phase 2 drain; participants read the reply right after sending | deadlock freedom (a missing reply would block a participant outside its end label) |
| FR-4 | `reserve` in `AVAILABLE` succeeds with a fresh id; otherwise rejected; first processed wins | reserve branch [02_final.pml:39-54](models/02_final.pml#L39-L54), `next_res_id++` | S2, S1 |
| FR-5 | `withdraw` only from `AVAILABLE`; `WITHDRAWN` terminal | [02_final.pml:56-66](models/02_final.pml#L56-L66); Seller [participants.pml:36-41](models/participants.pml#L36-L41) | S3 |
| FR-6 | On reserve: send `charge(b, r)`, enable `res_timeout` | [02_final.pml:51](models/02_final.pml#L51); `res_timeout` enabled whenever `RESERVED` ([L155](models/02_final.pml#L155)) | L1 |
| FR-7 | Matching `charge_ok` in `RESERVED` → `PAID` | four-part guard [02_final.pml:116](models/02_final.pml#L116) | S1, S4, L5 |
| FR-8 | Release to `AVAILABLE` on matching `charge_fail` (a), matching `cancel` (b), `res_timeout` (c); non-matching cancel rejected | (a) [L131-141](models/02_final.pml#L131-L141), (b) [L68-79](models/02_final.pml#L68-L79), (c) [L155-160](models/02_final.pml#L155-L160) | L1, S2 |
| FR-9 | Stale `charge_ok` ignored for state, refund sent immediately | else branch [L125-129](models/02_final.pml#L125-L129) and Phase 2 [L195-197](models/02_final.pml#L195-L197) | S4, L3, L4 |
| FR-10 | `deliver` vs `delivery_timeout` race in `PAID`; first wins, loser rejected/ignored | deliver [L81-91](models/02_final.pml#L81-L91), timeout [L163-166](models/02_final.pml#L163-L166); Seller deliver-or-skip | S5, L2, L5 |
| FR-11 | Settlement by matching `confirm` or `confirm_timeout`; payout; later confirms rejected | confirm [L93-104](models/02_final.pml#L93-L104), timeout [L169-175](models/02_final.pml#L169-L175) | S5, S6, L3, L5 |
| FR-12 | At most `K` attempts per buyer | `attempts < K` [participants.pml:67](models/participants.pml#L67); `next_res_id < MAX_RES_ID` | finite state space (the search terminates) |

FR-11 says `payout(current_res_id)`; the model sends `payout(b, r)` with the same `r`. The extra `b` is just carried along.

### 12.2 Assumptions

| # | Assumption | How the model realises it |
| :---: | :--- | :--- |
| 1 | Bounded lossless FIFO channels | PROMELA buffered channels are FIFO and never lose or duplicate; capacities in [defs.pml:66-71](models/defs.pml#L66-L71) |
| 2 | Only the modelled faults | gateway decline (PaymentService), cancel/abandon (Buyer), withdraw and non-delivery (Seller); spoofing as robustness test |
| 3 | Marketplace atomicity | `atomic` handlers plus `d_step` updates |
| 4 | Every charge eventually answered | PaymentService always replies `charge_ok` or `charge_fail` |
| 5 | Price 1, no post-PAID cancel | every transfer is 1 unit; cancel guard requires `RESERVED` |
| 6 | Finite timeouts | abstract always-enabled timeout transitions |
| 7 | Atomic integer ledger, `B0` | PaymentService `d_step`s, `LEDGER_OK`, `INIT_BAL = K` |

---

## 13. Walking through complete runs

### 13.1 Happy path (sale and settlement)

| # | Who | Action | State afterwards |
| :---: | :--- | :--- | :--- |
| 1 | Buyer 0 | sees `AVAILABLE`, sends `reserve(0)`, waits | — |
| 2 | Marketplace | grants: `current = (0, r=1)`, `RESERVED`; replies `reserve_ok(1)`; sends `charge(0,1)` | `RESERVED` |
| 3 | Buyer 0 | reads `reserve_ok(1)`, chooses to wait | — |
| 4 | PaymentService | approves: `balance[0] 2→1`, `escrow 0→1`, `charge_status[1] = HELD`; replies `charge_ok(0,1)` | total still 4 |
| 5 | Marketplace | `charge_ok(0,1)` matches → `PAID`, `sale_count = 1` | `PAID` |
| 6 | Seller | sees `PAID`, sends `deliver`; Marketplace → `DELIVERED`, `deliver_ok` | `DELIVERED` |
| 7 | Buyer 0 | sends `confirm(0,1)`; Marketplace → `SETTLED`, sends `payout(0,1)`, replies `confirm_ok` | `SETTLED` |
| 8 | PaymentService | `escrow 1→0`, `seller_bal 0→1`, `charge_status[1] = PAID_OUT` | total still 4 |
| 9 | everyone | Marketplace moves to Phase 2, others block at `end_` labels | valid end state |

### 13.2 Stale payment (ABA) in the final model

1. Buyer 1 reserves (r = 1); `charge(1,1)` is sent.
2. `res_timeout` fires first: back to `AVAILABLE`, current cleared.
3. Buyer 1 reserves again (r = 2); `charge(1,2)` is sent.
4. `charge_ok(1,1)` arrives. `b` matches but `r = 1 ≠ 2`, so it is stale: state unchanged, `stale_refund_pending = 1`, `refund(1,1)` sent.
5. PaymentService refunds r = 1 (`HELD` → `REFUNDED`); `refund_ok(1,1)` → `stale_refund_pending = 0` (L4 satisfied).
6. `charge_ok(1,2)` matches → `PAID`. Exactly one sale (S1), and money is conserved throughout (S7).

### 13.3 Non-delivery

`PAID` → seller chooses `skip` → `delivery_timeout`: `REFUNDED`, `refund(b, r)` → PaymentService returns the unit → `charge_status[r] = REFUNDED` (L2 satisfied) → escrow 0 (L3).

---

## 14. How the model is verified

Run from inside `models/` so that `#include "defs.pml"` etc. resolve. SPIN 6.5.1, GCC.

| Check | Build | Run |
| :--- | :--- | :--- |
| Deadlock freedom (+ the inline asserts) | `spin -a 02_final.pml` then `gcc -O2 -DSAFETY -DNOCLAIM -DCOLLAPSE -o pan pan.c` | `./pan -m1000000` |
| Safety S1–S7 | `gcc -O2 -DSAFETY -DCOLLAPSE -o pan pan.c` | `./pan -m1000000 -N S1` (… `S7`) |
| Liveness L1–L5 | `gcc -O2 -DNFAIR=3 -DCOLLAPSE -o pan pan.c` | `./pan -m1000000 -a -f -N L1` (… `L5`) |
| Shortest counterexample | `gcc -O2 -DSAFETY -DBFS -o pan pan.c` | `./pan -N S7` → `01_naive.pml.trail` |

Flag meanings:

* `-DSAFETY`: safety-only verifier (no cycle detection), faster and smaller.
* `-DNOCLAIM`: ignore the LTL claims. **Needed for the deadlock check** because any `ltl` block disables pan's invalid-end-state check ("invalid end states - (disabled by never claim)"), and the runtime flag `-noclaim` is silently ignored on SPIN 6.5.1.
* `-DCOLLAPSE`: compress stored states (lossless), which keeps every N = 2, K = 2 run within about 2 GB.
* `-DNFAIR=3`: room for the fairness bookkeeping of 6 processes; with the default, `-f` aborts with "too many processes".
* `-DBFS`: breadth-first search, gives the shortest counterexample (safety only).
* `-m1000000`: maximum search depth (default 10,000; we reached 275, so nothing was truncated).
* `-a`: search for acceptance cycles (liveness). `-f`: weak fairness. `-N S1`: choose which `ltl` to check.

**Results on `main`** (re-verified 30 Nov 2026, N = 2, K = 2):

| Check | Final `02_final.pml` | States | Naive `01_naive.pml` |
| :--- | :---: | ---: | :---: |
| Deadlock | ✅ | 12,427,383 (822.6 MB) | ✅ (38.5 M) |
| S1 | ✅ | 12,427,383 | ❌ (BFS 53) |
| S2 | ✅ | 12,427,383 | ✅ |
| S3 | ✅ | 15,285,736 | ✅ |
| S4 | ✅ | 12,427,383 | ❌ (BFS 43) |
| S5 | ✅ | 12,427,383 | ❌ (BFS 43) |
| S6 | ✅ | 12,427,383 | ❌ |
| S7 | ✅ | 12,427,383 | ❌ (BFS 37) |
| L1 | ✅ | 15,885,039 | ✅ |
| L2 | ✅ | 14,673,769 | ❌ |
| L3 | ✅ | 22,656,135 (2.06 GB) | ❌ |
| L4 | ✅ | 23,212,177 (2.09 GB) | ❌ |
| L5 | ✅ | 14,081,221 | ✅ |

State-space engineering (how 12.4 M became possible; first version > 34 M and unfinished):

| Step | Change | K = 1 states |
| :---: | :--- | ---: |
| 0 | initial integration | 27,368,622 |
| 1 | Marketplace and PaymentService handlers `atomic` | 4,650,983 |
| 2 | participants' "decide → send → await reply" `atomic` | 2,674,355 |
| 3 | reserve only when `AVAILABLE`; spoof only while another holds | 1,478,263 |
| 4 | dead locals reset **inside** the atomics | 298,241 |
| 5 | no `is_terminal -> break` in participants | 164,029 (K = 2: 12,427,383) |

---

## 15. Expected questions and answers

Each question is tagged with the member most likely to be asked: **(M1)** Khang (Marketplace, `defs.pml`), **(M2)** Uy (participants, assumptions, two listings), **(M3)** Nhan (PaymentService, LTL, naive model), **(M4)** Kiet (verification pipeline, scalability), **(All)** anyone. Every member should still be able to answer the (All) questions and the basics of the other parts.

| Section | Topic | Main owner |
| :--- | :--- | :--- |
| A | PROMELA and SPIN basics | All |
| B | Model design | M1, M2 |
| C | Properties | M3 |
| D | Payment service | M3 |
| E | Naive model and counterexamples | M3 |
| F | Verification process and results | M4 |
| G | "What if…" questions | All |
| H | Team, contributions and AI use | All |
| I | Scalability and the verification pipeline | M4 |
| J | Two-listing model | M2 |

### A. PROMELA and SPIN basics

**Q-A1. (All) What is the difference between `atomic` and `d_step`?**
`d_step` is compiled into **one** deterministic transition: no intermediate states, no non-determinism inside, and it must not block in the middle (only its first statement may be a guard). `atomic` runs its statements one after another without other processes interleaving, but it may contain blocking statements such as channel receives. If one blocks, atomicity is lost at that point and other processes run. As long as nothing blocks, neither other processes nor the never claim see the intermediate states. (We tested this on SPIN 6.5.1: `atomic { x = 1; x = 0 }` passes `[] (x == 0)`, while the same two statements without `atomic` fail it.) We use `d_step` for pure variable updates (state and ledger) because it is cheaper and guaranteed indivisible, and `atomic` around whole handlers that include channel sends and receives.

**Q-A2. (M2) What happens when a statement inside `atomic` blocks?**
Atomicity is suspended, other processes run, and when the statement becomes executable the process can continue (not necessarily immediately). This is how a Buyer's `atomic { send; receive reply }` lets the Marketplace run while it waits.

**Q-A3. (M3) Why `short` for balances instead of `byte`?**
`byte` is unsigned: 0 − 1 becomes 255 and the "non-negative" check could never fail. `short` is signed, so a negative balance caused by a bug is visible to S7.

**Q-A4. (All) What does an `end` label do?**
It marks a place where a process may legitimately stop. In the deadlock check, a state with no enabled transitions is an error ("invalid end state") unless every process is at an end label (or finished). Our processes idle at `end_seller`, `end_buyer`, `end_payment`, `end_active`/`end_mkt`.

**Q-A5. (All) What happens if several `if` guards are true?**
SPIN explores **all** of them. This non-determinism is how we model choices and races (decline or approve, deliver or not, timeout or message).

**Q-A6. (M1) Why can't you write `!nempty(c)` or `!full(c)`?**
SPIN forbids negating channel-status predicates because it would break partial-order reduction; you use `empty`/`nempty`/`full`/`nfull` directly. (Checked on SPIN 6.5.1: `!nempty(c)` and `!full(c)` give "syntax error".)

**Q-A7. (M1) Why did you not use SPIN's `timeout` keyword?**
`timeout` becomes true only when the whole system is blocked, so it can never race with a message in flight. Our timeouts are guarded transitions enabled during the whole state, so SPIN tries them at every possible moment.

**Q-A8. (M4) How does SPIN verify an LTL property?**
It negates the formula, builds a Büchi automaton (the never claim), and explores the product of the system and the claim. A safety violation is a reachable bad state (finite path). A liveness violation is a reachable accepting cycle (infinite path). If none exist, the property holds for this configuration.

**Q-A9. (M3, M4) What is a trail file?**
The recorded sequence of choices that leads to the violation. `spin -t -k file.trail model.pml` replays it on exactly that model text. It becomes invalid if the model changes, which is why the trails were regenerated after the refactor.

**Q-A10. (M4) What does "states stored" mean, and why do S1, S2, S4–S7 all have 12,427,383?**
It is the number of distinct global states visited. A `[] p` claim has a single state, so the product has the same size as the system itself. S3 has a nested `[]`, which gives its claim a second state; part of the space is visited twice (15.3 M).

### B. Model design

**Q-B1. (M1) Why is the Marketplace the only process that changes `ticket_state`?**
FR-2 says the marketplace serializes all events. One writer means no write-write races on the listing; all concurrency is in the order messages arrive, which SPIN explores.

**Q-B2. (M1) Why is the guard `nfull(pay_req)` needed?**
To avoid a circular wait. The Marketplace could block sending to a full `pay_req` while the PaymentService blocks sending to a full `pay_resp`, which only the Marketplace reads. With the guard, the Marketplace only takes new work when it can send. The `pay_resp` reader has no such guard, so the PaymentService can always unblock.

**Q-B3. (M1) Why does `cancel` not send a refund?**
At cancel time the charge might still be pending or might be declined. Refunding then could refund money that was never taken; that is exactly the naive BUG-4 that creates money. Instead, a successful charge for a cancelled reservation arrives as a stale `charge_ok` and is refunded under FR-9.

**Q-B4. (M1) What is the ABA problem and how do you solve it?**
Buyer A reserves (attempt 1), it times out, A reserves again (attempt 2). A late payment from attempt 1 carries the same buyer id, so checking only the buyer would wrongly accept it for attempt 2. Every reservation gets a fresh id `r` from a counter that only increases, and `charge_ok` must match `r == current_res_id`.

**Q-B5. (M2) Why K = 2 and not K = 1?**
With K = 1 nobody can reserve twice, so the ABA scenario cannot happen and S4/S1 could not be demonstrated. K = 2 is the smallest bound that exposes it. K must be finite so the state space is finite.

**Q-B6. (M2) Why does each buyer start with K units?**
So it can pay for each of its attempts even while an old charge is still waiting for its refund. Running out of money would add irrelevant failures.

**Q-B7. (M1) Why two phases in the Marketplace?**
After the listing is finished, late messages still arrive. Phase 2 rejects late commands (so participants don't block, FR-3) and refunds late payments (L3, L4).

**Q-B8. (M2) Why do the participants not break out of their loop when the listing is finished?**
Every guard is false once the listing is terminal, so they simply block at their end label. A `break` would make SPIN explore all orders in which they exit, which is irrelevant (it cost 7.5 M extra states).

**Q-B9. (M2) Why the spoofed requests?**
To check robustness: a buyer that is not the holder sends `cancel` or `confirm` with someone else's reservation. The final model must reject them with no effect. In the naive model this is what exposes BUG-3 (S5).

**Q-B10. (M1) Why reset local variables (`msg = 0; b = 0; r = 0`) at the end of a handler?**
Locals are part of the state. After a handler they hold leftover values that no longer matter, so states that differ only in leftovers would be stored separately. Resetting inside the atomic merges them. Resetting with separate statements made things worse (more interleaving points).

**Q-B11. (All) Do the `atomic` blocks hide real concurrency bugs?**
Not in our checks, and here is the evidence (the teacher asked for exactly this). (1) The Marketplace and PaymentService handlers each contain only **one** action other processes can see (receive first, sends last), so Lipton's reduction argument covers them. (2) The participants' "check the state → send" blocks contain **two** visible actions (reading `ticket_state` and appending to the shared `mkt_req`), so the argument does not cover them; we checked them by experiment instead. (3) `models/04_no_atomic.pml`, with no atomic at all, passes all 13 checks at K = 1, and the split-participant build (`-DSPLIT_PARTICIPANTS`) passes them at N = 2, K = 2. K = 1 alone is not enough: the ABA scenario (S4) needs a buyer to reserve twice. Note also that a claim does not see the inside of an atomic block, so "every state" means every state between atomic blocks ([M3 doc §3](docs/m3_ltl_and_counterexamples.md)).

**Q-B12. (M1) Is the timeout model realistic? A timeout can fire immediately.**
It is an over-approximation: every possible timing, including very short timeouts, is explored. For safety this is sound: if no timing breaks a property, no real timing will. It could only produce "unrealistic" counterexamples, and we got none on the final model.

### C. Properties

**Q-C1. (M3) What is the difference between safety and liveness?**
Safety: nothing bad ever happens (`[] P`); a violation is a finite path. Liveness: something good eventually happens (`[] (P -> <> Q)`); a violation is an infinite path where Q never comes. They are checked differently (assertion vs acceptance-cycle search).

**Q-C2. (M3) Why weak fairness for liveness?**
Without it, SPIN could report a "violation" where a process that is always ready (for example the PaymentService) is simply never scheduled. Real schedulers don't do that. Weak fairness: a process that is continuously enabled eventually takes a step. `-DNFAIR=3` because of 6 processes.

**Q-C3. (M3) Why no `X` operator?**
Formulas without `X` are stutter-invariant, which is the condition for partial-order reduction to be sound. With `X`, SPIN would need to disable the reduction and the state space would grow. "Next step" also has no meaning in an asynchronous system where steps of other processes interleave.

**Q-C4. (M3) What is a ghost variable and could it change the behaviour?**
A variable that only records history (for example "PAID was entered", "a stale payment was accepted") so an LTL state formula can check an event. It never appears in a protocol guard, so it cannot change behaviour. It is updated in the same `d_step` as the event, so the claim always sees it consistent.

**Q-C5. (M3) Why are ghosts not declared `hidden`?**
`hidden` variables are excluded from the state vector. Two states that differ only in a ghost would be treated as the same, so the claim could miss a violation. That would be unsound.

**Q-C6. (M3) How do you express S2 ("no other buyer can reserve while RESERVED") in LTL?**
Through an observer: at the moment a reservation is granted, `OBS_RESERVE_GRANT()` checks the pre-state (`AVAILABLE` with no holder) and sets a sticky flag if not. S2 says the flag is always false and that `RESERVED` always has a holder.

**Q-C7. (M3) Why does S3 have a nested `[]`?**
The requirement says a withdrawn listing is *never* sold afterwards. `[] (ticket_state == WITHDRAWN)` inside expresses "from then on, it stays withdrawn".

**Q-C8. (M3) How do you know a property is not vacuously true?**
Witness claims: for each key scenario we asserted "this never happens" and SPIN found a run where it does. So the triggers of the properties are really reachable. Example: the original L2 draft was vacuous and we replaced it.

**Q-C9. (M3) Why does S7 pass in mutant C while L3 fails?**
The stuck money is still in escrow, so the total is still 4 and conservation holds. Only liveness sees that the escrow never empties. Counting is not enough: money must also come back.

**Q-C10. (M3) What exactly does S7 check, and where?**
`Σ balance + escrow + seller_bal == B0` and every amount ≥ 0, in **every** reachable state. It is checked by the `ltl S7` claim and also by `assert(LEDGER_OK)` inside each ledger `d_step`, which even the deadlock run checks.

**Q-C11. (M3) Why does L2 check `charge_status[sale_res_id] == CHG_REFUNDED` and not just `REFUNDED`?**
The listing label `REFUNDED` is set by the Marketplace before the PaymentService actually returns the money. Checking the charge status proves the buyer really got the money back, not just that a label changed.

**Q-C12. (M3) Why is S6 tied to a flag set inside the PaymentService?**
The PaymentService is the only place that knows whether a charge is `HELD`. Any settlement attempt on a non-held charge (duplicate, never charged, declined) is a protocol error; it is rejected and recorded so S6 shows it.

### D. Payment service

**Q-D1. (M3) Why is every ledger update a `d_step`?**
Taking money from one account and adding to another must look instantaneous. If the two updates were separate, non-atomic steps, there would be a state where money left the buyer but hasn't reached escrow, and S7 ("in every state") would fail. In reality this is a database transaction.

**Q-D2. (M3) What happens if the Marketplace asks to pay out a charge that is not held?**
In the final model: nothing moves, the request is rejected and `violation_dup_settlement` is set, so S6 fails and we see the bug. The naive model pays anyway and clamps escrow at 0, which creates money (S7 counterexample).

**Q-D3. (M3) Why can the gateway decline even when the buyer has money?**
Real payment gateways decline for many reasons (fraud checks, network errors). Modelling it non-deterministically exercises FR-8(a) and the race between cancel and decline.

**Q-D4. (M3) Why does the PaymentService need `charge_payer[r]`?**
So a refund can only go back to the buyer who actually paid for reservation `r`. Otherwise a Marketplace bug could send someone else's money to the wrong buyer, and the total would still look correct.

**Q-D5. (M3) Can a charge be refunded and paid out?**
No. Both require `charge_status[r] == CHG_HELD`, and each moves it out of `HELD` in the same `d_step`.

### E. Naive model and counterexamples

**Q-E1. (M3) Why build a naive model at all?**
To show the properties have teeth: if a realistic bug exists, SPIN finds it. A property that never fails on anything could be wrong or vacuous.

**Q-E2. (M3) Walk me through the S7 counterexample.**
Buyer 1 reserves (r = 1), charge sent. Buyer 1 cancels. The gateway declines, so no money was taken. But the naive cancel already sent `refund(1,1)` (BUG-4a), and the naive PaymentService refunds without checking that the charge was held (BUG-4b). Buyer 1 gains a unit they never paid: balances `[2, 3]`, total 5 ≠ 4.

**Q-E3. (M3) Why are the trails 37–53 steps when DFS found violations at depth 126–195?**
We generated the trails with breadth-first search (`-DBFS`), which explores all short paths first and so finds the shortest counterexample, much easier to read.

**Q-E4. (M3) Why does the naive model also fail S6 and L2–L4?**
Same bugs, other symptoms: BUG-4 settles non-held charges (S6), BUG-3 lets a spoofed confirm settle an undelivered sale so the buyer gets neither ticket nor refund (L2), BUG-5 strands stale payments (L3, L4).

**Q-E5. (M3) Why didn't you inject "missing atomicity" as a bug?**
The Marketplace is the only reader of its channels, so splitting a handler would only let the never claim see half-updated variables. That is a modelling artefact, not a real protocol bug, and it would make the counterexample meaningless.

**Q-E6. (M3) Why does the naive model still pass S2, S3, L1, L5?**
No bug touches reservation granting, withdrawal, or the timeouts that force termination. That's intentional: each counterexample points at a specific bug.

### F. Verification process and results

**Q-F1. (M4) Why do you need a separate build for deadlock checking?**
Any `ltl` block makes pan disable the invalid-end-state check ("disabled by never claim"). We compile with `-DNOCLAIM` to remove the claims for that run.

**Q-F2. (M4) Is "0 errors" a proof of correctness?**
For this configuration (1 seller, 2 buyers, 2 attempts, 1 listing) the search is exhaustive, so yes: every possible interleaving was checked. For larger N or K it is evidence, which is what the scalability study examines.

**Q-F3. (M4) What does `-DCOLLAPSE` do? Is it exact?**
It compresses each stored state by storing repeated components once. It is lossless (exact), unlike `-DBITSTATE`, which is a hash-based approximation that can miss states.

**Q-F4. (M4) Why does liveness need more states and memory than safety?**
Cycle detection uses a nested depth-first search (a second search from each accepting state), and weak fairness is implemented by unfolding the state space into several copies, one per process plus bookkeeping. Both increase the number of stored states: L3/L4 reach 23 M states and 2 GB.

**Q-F5. (M4) How did you get the state space from > 34 M (unfinished) to 12.4 M?**
Atomic handlers and participant steps (as the spec's atomicity allows), pruning only hopeless requests, resetting dead locals inside atomics, and letting participants idle at end labels. Each step was measured (§14).

**Q-F6. (M4) What partial-order reduction does SPIN apply, and is it safe here?**
It skips orderings of independent steps that cannot affect the property. It is on by default and sound because our formulas have no `X` and we use only allowed channel predicates.

### G. "What if…" questions

| What if… | Answer |
| :--- | :--- |
| …you remove `r == current_res_id` from the `charge_ok` guard? | ABA bug: S4 (and S1) fail; this is mutant B / naive BUG-2 |
| …you remove the `HELD` check in the PaymentService? | Money can be created: S7 and S6 fail (BUG-4b) |
| …you remove `nfull(pay_req)`? | Possible circular-channel deadlock between Marketplace and PaymentService |
| …you remove the Phase 2 drain? | A late `charge_ok` after a terminal state is never refunded (L3, L4 fail), and a late command never gets a reply (participant blocks: deadlock) |
| …you remove the end labels? | The deadlock check reports invalid end states when everyone is idle |
| …the ledger update were not atomic at all (no `d_step`, no surrounding `atomic`)? | Other processes and the claim could see money "in the air" (taken from the buyer, not yet in escrow), so S7 would fail. Inside our `atomic` handler a plain sequence would also be hidden, but `d_step` is cheaper and stays indivisible even if someone later adds a blocking statement. |
| …you make channels unbounded or larger? | Bigger state space; PROMELA channels must be bounded for a finite search |
| …you make K unbounded? | Infinite state space; reservation ids would overflow; exhaustive verification impossible |
| …the gateway never declined? | FR-8(a) and the cancel/decline race would never be tested |
| …a buyer could cancel after `PAID`? | Against Assumption 5; the guard rejects it |
| …N = 3 or 4? | `SUM_BUYER_BAL` is already defined for N = 2, 3, 4 (`spin -a -DN=3 …`). `-DNFAIR=3` is still enough: tested on SPIN 6.5.1 with N = 4 (8 processes), the liveness run starts normally. The real limit is memory and time; that is M4's scalability study |

### H. Team, contributions and AI use

**Q-H1. (All) Which parts did you write?** Each member answers for their own parts:

| Member | Contribution |
| :--- | :--- |
| M1 Khang | `defs.pml` v2 contract (types, channels, globals); `Marketplace()` and `init` in both models: transition logic, four-part guards, two-phase termination, `nfull(pay_req)` deadlock fix, abstract timeouts; the post-merge refactor (`REPLY_BUYER`, `HANDLE_REFUND_OK`, `participants.pml` split); M1 report section |
| M2 Uy | `participants.pml` (Seller, Buyer: one-time choices, atomic request/reply, spoofing), sign-off of the participant contract and Assumptions 1–7; `03_two_listings.pml` (cross-listing isolation); M2 report section |
| M3 Nhan | `PaymentService()` (atomic escrow ledger, reject-not-clamp, refund-to-payer); `properties.pml` (S1–S7, L1–L5); `defs.pml` additions (`LEDGER_OK`, `OBS_*` hooks, `charge_payer`, `payout_res`, `violation_bad_withdraw`); `[M3]` atomic/observer additions in the Marketplace; `01_naive.pml` with BUG-1 to BUG-5 and the trails; non-vacuity and mutation tests; state-space reduction measurements; original reference Seller/Buyer; M3 report section |
| M4 Kiet | `scripts/run_checks.sh`, `results/metrics.csv`, scalability study (N, K, 2 listings, compression), final report and slides |

**Q-H2. (All) Did you use generative AI?**
Answer honestly and in line with the signed declaration (Organisation slide 15): if it was used, it was as support, and you reviewed, re-ran and verified every result yourself (every trail can be replayed and every check re-run).

**Q-H3. (All) How did you work together on one model?**
Barrier-based plan ([docs/temp_role_execution_plan.md](docs/temp_role_execution_plan.md)): first a shared interface (`defs.pml`), then each member's section on a feature branch, then pull requests merged into `main` by the team lead. Shared files (`defs.pml`, `participants.pml`, `properties.pml`) are included by both models, so the naive and the final model cannot drift apart.

### I. Scalability and the verification pipeline

**Q-I1. (M4) What is state explosion, and how does it show in this project?**
The number of global states grows roughly exponentially with the number of processes and the size of their local data and channels. The first integrated model (N = 2, K = 2) passed 34 M states without finishing; every extra buyer adds a process with its own locals, a reply channel and new interleavings.

**Q-I2. (M4) Which reduction techniques did we use, and which are exact?**

| Technique | Exact? | What it does |
| :--- | :---: | :--- |
| `atomic` / `d_step` | yes for our blocks (reduction argument + `04_no_atomic.pml` cross-check, M3 doc §3) | removes orderings equivalent to explored ones; restricts interleaving if misused |
| Partial-order reduction (default) | yes (no `X`, allowed channel predicates) | skips orderings of independent steps |
| `-DCOLLAPSE` | yes | lossless compression of stored states |
| `-DMA=n` | yes | minimised automaton storage: less memory, much slower |
| `-DBITSTATE` | **no** | hash bits instead of full states; can miss states (hash collisions), so a pass is not a proof; SPIN reports the expected hash-factor coverage |

**Q-I3. (M4) What should `run_checks.sh` do for each model?**
Three builds (§14): a deadlock build with `-DSAFETY -DNOCLAIM`, a safety build with `-DSAFETY` looping over `-N S1 … S7`, and a liveness build with `-DNFAIR=3` looping over `-a -f -N L1 … L5`; all with `-DCOLLAPSE` and `-m1000000`; log errors, states, transitions, memory, time to `results/metrics.csv`. The current skeleton does not do this yet (§16).

**Q-I4. (M4) How do you know a search was complete?**
pan prints the "max search depth too small" warning if it hit the depth limit, and reports the depth reached (275 in our runs, far below `-m1000000`). Without `-DBITSTATE`, a run with no such warning and 0 errors is exhaustive.

**Q-I5. (M4) Which parameters matter most for growth?**
N (each buyer is a new process and channel), then K (more reservation ids and retries), then the number of listings. Channel capacities also matter; they were kept minimal.

### J. Two-listing model

**Q-J1. (M2) What does the two-listing model add?**
Two listings share one Marketplace, one PaymentService and one escrow. It tests that the protocol stays correct when operations on different listings interleave, and it is part of the scalability study.

**Q-J2. (M2) How do you make sure money from listing 0 never settles listing 1?**
Each charge records its listing in `charge_listing[r]`. Payout and refund must name the same listing; otherwise nothing moves and `violation_cross_listing` is set, which S6 checks.

**Q-J3. (M2) Why is the 2-listing model run with K = 1?**
With two listings and K = 2 the state space is too large for exhaustive search on a laptop; K = 1 gives 11.6 M states (795 MB) for deadlock and safety.

**Q-J4. (M2) The L3 result for two listings used `-DBITSTATE`. Is that a proof?**
No. Bitstate is a partial search that can miss states, so it is strong evidence, not an exhaustive proof. Say this before you are asked.

**Q-J5. (M2) Why is `03_two_listings.pml` a separate copy and not `#include "defs.pml"`?**
Every per-listing variable becomes an array and every message gets a listing field, so the shared definitions do not fit unchanged. The cost is duplication: a fix in the base model must be copied by hand.

---

## 16. Known limitations

Saying these yourself shows understanding:

1. **Bounded verification.** Exhaustive only for N = 2, K = 2, one listing. Larger configurations are covered by the scalability study (and partly by bitstate search, which is not exhaustive).
2. **Abstract time.** No real clock; timeouts can fire at any moment. Good for safety (covers all timings), but we cannot say anything about *how long* things take.
3. **Abstracted payment gateway.** Fixed price 1, a decline is a coin flip, no partial failures or network loss (Assumption 1 says channels are reliable).
4. **Ghosts are instrumentation.** They are trusted to be placed correctly; mitigated by the mutation tests and witness claims.
5. **`scripts/run_checks.sh` on `main` is still the skeleton.** It runs deadlock checks with `./pan -E` and no `-DNOCLAIM` (so deadlocks are not reported), and builds liveness without `-DNFAIR=3` (so `-a -f` aborts). The numbers in this document come from the correct builds in §14, not from that script.
6. **`03_two_listings.pml` duplicates the protocol** instead of including `defs.pml`, so a change to the base model must be repeated there by hand.
7. **Scalability results are still to come.** `results/` is empty; N = 3, 4 and varying K have not been measured yet (M4).

---

## 17. Glossary

| Term | Meaning in this project |
| :--- | :--- |
| Acceptance cycle | An infinite loop through an accepting state of the never claim; how SPIN finds liveness violations (`-a`) |
| ABA problem | A value looks unchanged (same buyer) although it refers to a different thing (a new reservation); solved with reservation ids |
| Abstract timeout | A timeout modelled as a transition that can fire at any moment while its state lasts |
| `atomic` | Run a block without other processes interleaving (atomicity is lost if a statement blocks) |
| BFS / DFS | Breadth-first / depth-first search; BFS gives the shortest counterexample (`-DBFS`, safety only) |
| `B0` | Total money in the system, `N · K` (4 in the base configuration) |
| Büchi automaton | The automaton SPIN builds from a negated LTL formula; it accepts infinite runs |
| Charge status | `NONE → HELD → PAID_OUT \| REFUNDED`, per reservation id |
| `COLLAPSE` | Lossless state compression (`-DCOLLAPSE`) |
| Counterexample / trail | A concrete run that violates a property, saved as a `.trail` file and replayed with `spin -t -k` |
| `d_step` | A block compiled into one deterministic, indivisible transition |
| Deadlock / invalid end state | No process can move, and some process is not at an end label |
| End label | Label starting with `end`; marks a valid place to stop |
| Escrow | Money held by the payment service between charge and payout/refund |
| Ghost (history) variable | Variable that only records history for a property; never used in protocol guards |
| Interleaving | One possible order in which the steps of concurrent processes happen |
| Liveness | "Something good eventually happens" (`[] (P -> <> Q)`) |
| LTL | Linear Temporal Logic: `[]` always, `<>` eventually |
| Mutation test | Injecting a single bug on purpose to check that a property catches it |
| Naive model | `01_naive.pml`, the model with 5 intended bugs |
| Never claim | The automaton that runs alongside the system to detect violations |
| Non-vacuity / witness | Evidence that a property's trigger actually occurs, so a pass is meaningful |
| Observer hook | `OBS_*` inline that records a bad event in a sticky flag, judged against the pre-state |
| Partial-order reduction | SPIN optimisation that skips equivalent orderings of independent steps |
| Reservation id `r` | Fresh, increasing number for each reservation attempt |
| Safety | "Nothing bad ever happens" (`[] P`) |
| Stale charge | A `charge_ok` that does not match the active reservation; must be refunded (FR-9) |
| State space | All reachable global states of the model |
| Weak fairness | A process that stays enabled eventually takes a step (`-f`) |
