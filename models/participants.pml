/*
 * participants.pml - Seller and Buyer(id) proctypes
 * Ticket Reservation System (CPM Group 2) — Owner: Pham Khac Uy (M2, 10423122)
 *
 * Shared via #include by BOTH 01_naive.pml and 02_final.pml so the naive and
 * hardened models differ ONLY in Marketplace and PaymentService.
 * Reviewed, verified, and documented in docs/m2_participants_and_assumptions.md.
 *
 * Design rules:
 *  - every command is immediately followed by reading its 1-to-1 reply (FR-3);
 *  - each "decide -> send -> await reply" step is one atomic action of the
 *    participant (it blocks inside the atomic until the reply arrives, which
 *    lets the other processes run in the meantime);
 *  - every non-deterministic choice is made once (bounded by flags), so there
 *    are no busy-wait `skip` loops that could hide liveness violations;
 *  - an idle participant blocks at an end-label, which is a valid end state.
 *    There is deliberately no `:: is_terminal -> break`: every guard is false
 *    once the listing is terminal, so participants stop cleanly anyway, and
 *    the N+1 possible orders of "who exits first" are not explored (this
 *    alone cut the N=2, K=2 state space from 20.0 M to 12.4 M states);
 *  - a buyer only tries to reserve when it sees the listing AVAILABLE, and
 *    only spoofs while ANOTHER buyer holds the listing (the only moment a
 *    spoof can do harm). Both keep the FR-4 race and the ABA scenario while
 *    pruning interleavings that can only be rejected.
 */
#define SELLER_ID 0   /* sender_id field is unused for seller commands */

proctype Seller() {
    mtype:msg reply;
    bool withdraw_tried  = false;
    bool deliver_decided = false;

end_seller:
    do
    /* FR-5: optionally withdraw while AVAILABLE (may race with a reserve) */
    :: atomic { (ticket_state == AVAILABLE && !withdraw_tried) ->
        withdraw_tried = true;
        mkt_req ! withdraw(SELLER_ID, NO_RES);
        seller_ch ? reply;
        reply = 0
       }

    /* FR-10: in PAID, either deliver (races with delivery_timeout) or never deliver */
    :: atomic { (ticket_state == PAID && !deliver_decided) ->
        deliver_decided = true;
        if
        :: mkt_req ! deliver(SELLER_ID, NO_RES);
           seller_ch ? reply;
           reply = 0
        :: skip    /* non-delivery: delivery_timeout must refund the buyer (L2) */
        fi
       }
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
    /* FR-4 / FR-6: reserve; the Marketplace auto-charges on accept (no `pay` command) */
    :: atomic { (attempts < K && ticket_state == AVAILABLE) ->
        attempts++;
        mkt_req ! reserve(id, NO_RES);
        buyer_ch[id] ? reply, tmp_r;
        if
        :: reply == reserve_ok ->
            my_res = tmp_r;
            if
            :: mkt_req ! cancel(id, my_res);    /* FR-8(b): races with charge result / res_timeout */
               buyer_ch[id] ? reply, tmp_r
            :: skip                            /* wait or abandon: charge / res_timeout resolve it */
            fi
        :: else -> skip                        /* reserve_fail: lost the race */
        fi;
        reply = 0; tmp_r = 0
       }

    /* FR-11: the winning buyer either confirms explicitly or stays silent (confirm_timeout) */
    :: atomic { (ticket_state == DELIVERED && current_buyer == id && !confirm_decided) ->
        confirm_decided = true;
        if
        :: mkt_req ! confirm(id, my_res);
           buyer_ch[id] ? reply, tmp_r
        :: skip
        fi;
        reply = 0; tmp_r = 0
       }

    /* Spoofed / stale request, at most once per buyer: must be rejected without effect */
    :: atomic { (!spoofed && current_buyer != id && current_buyer != NO_BUYER && !is_terminal) ->
        spoofed = true;
        if
        :: mkt_req ! cancel(id, 1);  buyer_ch[id] ? reply, tmp_r
        :: mkt_req ! confirm(id, 1); buyer_ch[id] ? reply, tmp_r
        fi;
        reply = 0; tmp_r = 0
       }
    od
}
