/*
 * defs.pml - Shared definitions, message types, channels, and ghost variables
 * Ticket Reservation System (CPM Group 2)
 *
 * Barrier 0 (v2) Interface — Aligned with docs/revised_project_proposal.md
 * Co-owned by M1 & M3. M1 drafted v2; M3 reviewed it and added the S7 ledger
 * macro, the observer hooks, and the payout_res / violation_bad_withdraw
 * ghosts needed by S3/S4. Pending M2/M4 approval.
 */

#ifndef N
#define N 2         /* Number of concurrent Buyers (N >= 2); sets buyer_ch[] and balance[] size (used by S7) */
#endif

#ifndef K
#define K 2         /* Bounded reservation attempts per Buyer (FR-12); guarantees finite state space */
#endif

#define INIT_BAL   K                  /* Starting wallet balance per buyer (fixed price = 1 unit per ticket) */
#define B0         (N * INIT_BAL)     /* Total system money constant (4 when N=2, K=2); used by LEDGER_OK -> ltl S7 */
#define NO_BUYER   255                /* Sentinel meaning "no active buyer holder"; used by ltl S1, S2, S3 */
#define NO_RES     0                  /* Sentinel meaning "no active reservation/payout ID"; used by ltl S1, S2, S4 */
#define MAX_RES_ID ((N * K) + 2)      /* Array bound strictly above max allocated reservation IDs (6 when N=2, K=2) */

/* Per-charge single-settlement status codes (enforces ltl S6 in PaymentService; CHG_REFUNDED checked in ltl L2) */
#define CHG_NONE     0   /* Reservation ID r has not been charged yet */
#define CHG_HELD     1   /* 1 unit is currently locked in escrow for r (eligible once for payout or refund) */
#define CHG_PAID_OUT 2   /* Escrow released to seller_bal (final; blocks duplicate payout/refund for S6) */
#define CHG_REFUNDED 3   /* Escrow returned to buyer; checked by ltl L2 on non-delivery */

/* -------------------------------------------------------------------------
 * System States (7 states)
 * ------------------------------------------------------------------------- */
mtype:state = {
    AVAILABLE,   /* Initial/released state; checked by ltl L1 */
    RESERVED,    /* Buyer holds lock waiting on payment/cancel/res_timeout; checked by ltl S2, L1 */
    PAID,        /* Payment committed to escrow, waiting deliver or delivery_timeout; checked by ltl L1, L2, L5 */
    DELIVERED,   /* Seller delivered, waiting buyer confirm or confirm_timeout */
    SETTLED,     /* Terminal: seller paid out; checked by ltl S5, L5 */
    WITHDRAWN,   /* Terminal: seller withdrew before sale; checked by ltl S3 */
    REFUNDED     /* Terminal: buyer refunded after delivery_timeout; checked by ltl L2, L5 */
};

/* -------------------------------------------------------------------------
 * Protocol Messages & Replies (FR-2, FR-3, FR-6: auto-charge on reserve)
 * ------------------------------------------------------------------------- */
mtype:msg = {
    /* Buyer <-> Marketplace (all carry 1-to-1 *_ok / *_fail replies on buyer_ch[N]) */
    reserve, reserve_ok, reserve_fail,
    cancel,  cancel_ok,  cancel_fail,
    confirm, confirm_ok, confirm_fail,

    /* Seller <-> Marketplace (replies return on seller_ch) */
    withdraw, withdraw_ok, withdraw_fail,
    deliver,  deliver_ok,  deliver_fail,

    /* Marketplace <-> PaymentService (escrow commands on pay_req; outcomes on pay_resp) */
    charge, charge_ok, charge_fail,
    payout, payout_ok,
    refund, refund_ok
};

/* -------------------------------------------------------------------------
 * Bounded Channels (Assumption 1)
 * ------------------------------------------------------------------------- */
chan mkt_req     = [4] of { mtype:msg, byte, byte }; /* { msg_type, sender_id, res_id }: shared Seller+Buyer inbox */
chan buyer_ch[N] = [2] of { mtype:msg, byte };       /* { reply_msg, res_id }: 1-to-1 replies only (FR-3, no push) */
chan seller_ch   = [2] of { mtype:msg };             /* { reply_msg }: 1-to-1 replies to Seller */

chan pay_req     = [2] of { mtype:msg, byte, byte }; /* { cmd, buyer_id, res_id }: Marketplace -> PaymentService */
chan pay_resp    = [2] of { mtype:msg, byte, byte }; /* { reply_msg, buyer_id, res_id }: PaymentService -> Marketplace */

/* -------------------------------------------------------------------------
 * Global Listing State & Integer Escrow Accounting (FR-1, Assumption 7)
 * ------------------------------------------------------------------------- */
mtype:state ticket_state = AVAILABLE;  /* Authoritative listing state (sole owner: Marketplace); used by ltl S2, S3, S5, L1, L2, L5 */

byte current_buyer  = NO_BUYER;        /* Buyer ID holding RESERVED/PAID/DELIVERED; used by ltl S1, S2, S3 */
byte current_res_id = NO_RES;          /* Active reservation ID matching current_buyer; used by ltl S1, S2 */
byte next_res_id    = 1;               /* Monotonic counter allocating unique IDs (prevents ABA; supports ltl S1, S4) */
bool deliveryConfirmed = false;        /* True after buyer confirm or confirm_timeout; checked by ltl S5 */

/* Signed `short` balances ensure an over-debit drops to -1 instead of wrapping modulo 256 */
short balance[N] = INIT_BAL;           /* Per-buyer wallet funds; summed into SUM_BUYER_BAL for ltl S7 */
short escrow     = 0;                  /* Total funds locked pending payout/refund; used by ltl S7, L3 */
short seller_bal = 0;                  /* Total funds paid out to seller; used by ltl S5, S6, S7 */
byte charge_status[MAX_RES_ID];        /* Per-reservation CHG_* status; enforces S6 & checked by ltl L2 */
byte charge_payer[MAX_RES_ID];         /* Buyer who funded charge r; ensures refunds credit exact payer (S6, S7) */

#if N == 2
#define SUM_BUYER_BAL   (balance[0] + balance[1])
#define ALL_BAL_NONNEG  (balance[0] >= 0 && balance[1] >= 0)
#define ALL_BAL_LE_INIT (balance[0] <= INIT_BAL && balance[1] <= INIT_BAL)
#elif N == 3
#define SUM_BUYER_BAL   (balance[0] + balance[1] + balance[2])
#define ALL_BAL_NONNEG  (balance[0] >= 0 && balance[1] >= 0 && balance[2] >= 0)
#define ALL_BAL_LE_INIT (balance[0] <= INIT_BAL && balance[1] <= INIT_BAL && balance[2] <= INIT_BAL)
#elif N == 4
#define SUM_BUYER_BAL   (balance[0] + balance[1] + balance[2] + balance[3])
#define ALL_BAL_NONNEG  (balance[0] >= 0 && balance[1] >= 0 && balance[2] >= 0 && balance[3] >= 0)
#define ALL_BAL_LE_INIT (balance[0] <= INIT_BAL && balance[1] <= INIT_BAL && balance[2] <= INIT_BAL && balance[3] <= INIT_BAL)
#else
#error "Unsupported N in defs.pml: add SUM_BUYER_BAL / ALL_BAL_NONNEG branch for this N"
#endif

/* S7 ledger predicate (Assumption 7): money is conserved, non-negative, and no buyer exceeds INIT_BAL.
 * Shared by the `ltl S7` claim (`[] LEDGER_OK`) and by the inline assert()s in PaymentService. */
#define LEDGER_OK ((SUM_BUYER_BAL + escrow + seller_bal == B0) && ALL_BAL_NONNEG && ALL_BAL_LE_INIT && escrow >= 0 && seller_bal >= 0)

/* -------------------------------------------------------------------------
 * Auxiliary Ghost Variables (for LTL S1-S7 and L1-L5)
 *
 * Ghost (history) variables only RECORD what happened; no process may use
 * them in a guard that changes protocol behaviour. They are updated inside
 * the same d_step as the transition they observe, so every claim sees them
 * consistent with ticket_state. NEVER declare them `hidden`: hidden variables
 * are excluded from the state vector, which would make the claims unsound.
 * ------------------------------------------------------------------------- */
byte sale_count  = 0;              /* Number of PAID entries (must stay <= 1); used by ltl S1 */
byte sale_buyer  = NO_BUYER;       /* Buyer ID latched on first PAID entry; used by ltl S1 */
byte sale_res_id = NO_RES;         /* Winning sale res_id; used by ltl S1, S4, L2 & HANDLE_REFUND_OK (L4) */
bool ever_paid          = false;   /* True once PAID entered; used by ltl S1 (consistency), S3 (never after WITHDRAWN) */
bool ever_delivered     = false;   /* True once DELIVERED entered; used by ltl S3, S5, L2 */
byte stale_refund_pending = 0;     /* In-flight stale charge_ok refunds owed; used by ltl L4 */
byte payout_res = NO_RES;          /* Reservation ID paid to seller (written by PaymentService); used by ltl S4 */

/* Violation flags, written only by the observer hooks below (Marketplace)
 * or by PaymentService's settlement guard. A correct model never sets them. */
bool violation_mutex_reserve  = false;  /* Checked in ltl S2: reserve granted while not AVAILABLE */
bool violation_bad_cancel     = false;  /* Checked in ltl S2: cancel accepted outside RESERVED or non-active (b, r) */
bool violation_bad_withdraw   = false;  /* Checked in ltl S3: withdraw accepted while not AVAILABLE */
bool violation_stale_accept   = false;  /* Checked in ltl S4: charge_ok/charge_fail accepted outside active (b, r) */
bool violation_bad_confirm    = false;  /* Checked in ltl S5: confirm accepted outside DELIVERED or non-active (b, r) */
bool violation_dup_settlement = false;  /* Checked in ltl S6: duplicate charge or settlement of non-HELD charge */

/* Terminal-listing helper: drives Marketplace Phase 1 -> Phase 2 exit (supports L3, L4, L5 & deadlock check)
 * and limits Buyer spoofing in participants.pml while active. */
#define is_terminal (ticket_state == SETTLED || ticket_state == WITHDRAWN || ticket_state == REFUNDED)

/* -------------------------------------------------------------------------
 * Observer hooks (M3). Call each one INSIDE the d_step that performs the
 * transition and BEFORE ticket_state / current_* are mutated, so the hook
 * judges the transition against the pre-state. Both 01_naive.pml and
 * 02_final.pml call the same hooks: the two models are measured by the
 * same yardstick and differ only in their protocol logic.
 * ------------------------------------------------------------------------- */
/* Feeds ltl S2: verifies mutual exclusion before granting a reservation. */
inline OBS_RESERVE_GRANT() {
    violation_mutex_reserve = (violation_mutex_reserve || ticket_state != AVAILABLE ||
                               current_buyer != NO_BUYER || current_res_id != NO_RES)
}

/* Feeds ltl S2: verifies cancel is accepted only in RESERVED for active (current_buyer, current_res_id). */
inline OBS_CANCEL(ob, ores) {
    violation_bad_cancel = (violation_bad_cancel || ticket_state != RESERVED ||
                            ob != current_buyer || ores != current_res_id || ores == NO_RES)
}

/* Feeds ltl S3: verifies withdraw is accepted only before reservation/sale. */
inline OBS_WITHDRAW() {
    violation_bad_withdraw = (violation_bad_withdraw || ticket_state != AVAILABLE)
}

/* Feeds ltl S4: verifies accepted charge_ok matches RESERVED and active (current_buyer, current_res_id). */
inline OBS_CHARGE_ACCEPT(ob, ores) {
    violation_stale_accept = (violation_stale_accept || ticket_state != RESERVED ||
                              ob != current_buyer || ores != current_res_id || ores == NO_RES)
}

/* Feeds ltl S4: verifies accepted charge_fail matches RESERVED and active (current_buyer, current_res_id). */
inline OBS_CHARGE_FAIL(ob, ores) {
    violation_stale_accept = (violation_stale_accept || ticket_state != RESERVED ||
                              ob != current_buyer || ores != current_res_id || ores == NO_RES)
}

/* Feeds ltl S5: verifies confirm is accepted only in DELIVERED for active (current_buyer, current_res_id). */
inline OBS_CONFIRM(ob, ores) {
    violation_bad_confirm = (violation_bad_confirm || ticket_state != DELIVERED ||
                             ob != current_buyer || ores != current_res_id || ores == NO_RES)
}

/* -------------------------------------------------------------------------
 * Shared Marketplace helpers (used by both 01_naive.pml and 02_final.pml)
 * ------------------------------------------------------------------------- */
/* Bounds-checked 1-to-1 reply helper (FR-3 explicit replies for *_fail branches). */
inline REPLY_BUYER(ob, omsg, ores) {
    if
    :: (ob < N) -> buyer_ch[ob] ! omsg(ores)
    :: else -> skip
    fi
}

/* Supports ltl L4: decrements stale_refund_pending when a stale refund finishes
 * (ignores ores == sale_res_id, which belongs to a primary delivery_timeout refund). */
inline HANDLE_REFUND_OK(ores) {
    if
    :: (ores != sale_res_id) ->
        d_step {
            if
            :: (stale_refund_pending > 0) -> stale_refund_pending--
            :: else -> skip
            fi
        }
    :: else -> skip
    fi
}
