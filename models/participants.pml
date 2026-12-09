/*
 * participants.pml - Seller and Buyer(id) proctypes
 * Ticket Reservation System (CPM Group 2) — Owner: Pham Khac Uy (M2, 10423122)
 *
 * Shared via #include by BOTH 01_naive.pml and 02_final.pml so the naive and
 * hardened models differ ONLY in Marketplace and PaymentService.
 * Reviewed, verified, and documented in docs/m2_participants_and_assumptions.md.
 *
 * Design rules (revised to preserve full client-side concurrency):
 *  - NO `atomic` / `d_step` in Seller or Buyer: participants run fully
 *    asynchronously and may be preempted at ANY step — between observing
 *    `ticket_state` and sending a request (TOCTOU / stale requests), or
 *    between receiving `reserve_ok` and sending `cancel` (late cancel racing
 *    with `charge_ok`, `res_timeout`, or `PAID`);
 *  - every command is immediately followed by reading its 1-to-1 reply (FR-3);
 *  - every non-deterministic choice is bounded by flags / K, so there are no
 *    busy-wait `skip` loops that could hide liveness violations;
 *  - an idle participant blocks at an end-label (`end_seller` / `end_buyer`),
 *    which is a valid end state without needing `:: is_terminal -> break`;
 *  - guards model a client acting on its observed state (e.g. seeing AVAILABLE
 *    before clicking Reserve) without atomicity, so concurrent races and late
 *    rejected commands are fully explored by SPIN.
 */
#define SELLER_ID 0   /* sender_id field is unused for seller commands */

proctype Seller() {
    mtype:msg reply;
    bool withdraw_tried  = false;
    bool deliver_decided = false;

end_seller:
    do
    /* FR-5: optionally withdraw after observing AVAILABLE
     * (no atomic -> may be preempted before send, exercising late withdraw) */
    :: (ticket_state == AVAILABLE && !withdraw_tried) ->
        withdraw_tried = true;
        mkt_req ! withdraw(SELLER_ID, NO_RES);
        seller_ch ? reply;
        reply = 0

    /* FR-10: after observing PAID, either deliver (races with delivery_timeout) or never deliver */
    :: (ticket_state == PAID && !deliver_decided) ->
        deliver_decided = true;
        if
        :: mkt_req ! deliver(SELLER_ID, NO_RES);
           seller_ch ? reply;
           reply = 0
        :: skip    /* non-delivery: delivery_timeout must refund the buyer (L2) */
        fi
    od
}

proctype Buyer(byte id) {
    mtype:msg reply;
    byte attempts = 0;          /* FR-12: at most K reservation attempts */
    byte my_res   = NO_RES;     /* latest reservation id granted to this buyer */
    byte tmp_r    = NO_RES;
    bool confirm_decided = false;
    bool spoofed  = false;

end_buyer:
    do
    /* FR-4 / FR-6: reserve after observing AVAILABLE (Marketplace auto-charges on accept)
     * No atomic: allows TOCTOU preemption before send AND arbitrary delay before cancel */
    :: (attempts < K && ticket_state == AVAILABLE) ->
        attempts++;
        mkt_req ! reserve(id, NO_RES);
        buyer_ch[id] ? reply, tmp_r;
        if
        :: reply == reserve_ok ->
            my_res = tmp_r;
            if
            :: mkt_req ! cancel(id, my_res);    /* FR-8(b): races with charge result / res_timeout / PAID */
               buyer_ch[id] ? reply, tmp_r
            :: skip                             /* wait or abandon: charge / res_timeout resolve it */
            fi
        :: else -> skip                         /* reserve_fail: lost the race */
        fi;
        reply = 0;
        tmp_r = 0

    /* FR-11: the winning buyer either confirms explicitly or stays silent (confirm_timeout) */
    :: (ticket_state == DELIVERED && current_buyer == id && !confirm_decided) ->
        confirm_decided = true;
        if
        :: mkt_req ! confirm(id, my_res);
           buyer_ch[id] ? reply, tmp_r
        :: skip
        fi;
        reply = 0;
        tmp_r = 0

    /* Spoofed / stale request, at most once per buyer: must be rejected without effect */
    :: (!spoofed && current_buyer != id && current_buyer != NO_BUYER && !is_terminal) ->
        spoofed = true;
        if
        :: mkt_req ! cancel(id, 1);  buyer_ch[id] ? reply, tmp_r
        :: mkt_req ! confirm(id, 1); buyer_ch[id] ? reply, tmp_r
        fi;
        reply = 0;
        tmp_r = 0
    od
}
