/*
 * 04_no_atomic.pml - Atomicity cross-check of 02_final.pml (owner: M3)
 *
 * Purpose: show that the atomic sections of the verified model hide no error.
 * Same protocol logic, same defs.pml and properties.pml as 02_final.pml, but:
 *   1. no atomic around any handler, timeout or participant step: every guard,
 *      send and receive is its own interleaving point;
 *   2. d_step is kept ONLY where one logical change is made at once and the
 *      real system has no intermediate state: a listing transition together
 *      with the ghost/observer updates that record it, and a ledger transfer
 *      (Assumption 7);
 *   3. no dead-local resets (they only reduce states inside an atomic block).
 * init still starts all processes inside one atomic (it only fixes the order
 * of process creation, before any behaviour).
 *
 * Keep the protocol logic in step with 02_final.pml if that model changes.
 *
 * Run (all 13 checks; K=1 is exhaustive in about 0.6-1.6 GB per check):
 *   K=1 bash scripts/run_checks_final.sh models/04_no_atomic.pml
 * Results: docs/m3_ltl_and_counterexamples.md, Section 3.
 * N=2, K=2 does not fit in memory exhaustively (estimated > 10^8 states).
 */
#include "defs.pml"

proctype Marketplace() {
    mtype:msg msg;
    byte b, r, assigned_r;

end_active:
    do
    :: is_terminal -> break

    :: (nfull(pay_req) && nempty(mkt_req)) ->
        mkt_req ? msg, b, r;
        if
        :: msg == reserve ->
            if
            :: (ticket_state == AVAILABLE && b < N && next_res_id < MAX_RES_ID) ->
                d_step {
                    OBS_RESERVE_GRANT();
                    assigned_r = next_res_id;
                    current_res_id = assigned_r;
                    next_res_id++;
                    current_buyer = b;
                    ticket_state = RESERVED
                };
                buyer_ch[b] ! reserve_ok(assigned_r);
                pay_req ! charge(b, assigned_r)
            :: else -> REPLY_BUYER(b, reserve_fail, NO_RES)
            fi
        :: msg == withdraw ->
            if
            :: (ticket_state == AVAILABLE) ->
                d_step { OBS_WITHDRAW(); ticket_state = WITHDRAWN };
                seller_ch ! withdraw_ok
            :: else -> seller_ch ! withdraw_fail
            fi
        :: msg == cancel ->
            if
            :: (ticket_state == RESERVED && b == current_buyer && r == current_res_id && r != NO_RES && b < N) ->
                d_step { OBS_CANCEL(b, r); current_buyer = NO_BUYER; current_res_id = NO_RES; ticket_state = AVAILABLE };
                buyer_ch[b] ! cancel_ok(r)
            :: else -> REPLY_BUYER(b, cancel_fail, r)
            fi
        :: msg == deliver ->
            if
            :: (ticket_state == PAID) ->
                d_step { ever_delivered = true; ticket_state = DELIVERED };
                seller_ch ! deliver_ok
            :: else -> seller_ch ! deliver_fail
            fi
        :: msg == confirm ->
            if
            :: (ticket_state == DELIVERED && b == current_buyer && r == current_res_id && r != NO_RES && b < N) ->
                d_step { OBS_CONFIRM(b, r); deliveryConfirmed = true; ticket_state = SETTLED };
                pay_req ! payout(b, r);
                buyer_ch[b] ! confirm_ok(r)
            :: else -> REPLY_BUYER(b, confirm_fail, r)
            fi
        :: else -> skip
        fi

    :: pay_resp ? msg, b, r ->
        if
        :: msg == charge_ok ->
            if
            :: (ticket_state == RESERVED && b == current_buyer && r == current_res_id && r != NO_RES) ->
                d_step {
                    OBS_CHARGE_ACCEPT(b, r);
                    ever_paid = true; sale_count++; sale_buyer = b; sale_res_id = r;
                    ticket_state = PAID
                }
            :: else ->
                d_step { stale_refund_pending++ };
                pay_req ! refund(b, r)
            fi
        :: msg == charge_fail ->
            if
            :: (ticket_state == RESERVED && b == current_buyer && r == current_res_id && r != NO_RES) ->
                d_step { OBS_CHARGE_FAIL(b, r); current_buyer = NO_BUYER; current_res_id = NO_RES; ticket_state = AVAILABLE }
            :: else -> skip
            fi
        :: msg == refund_ok -> HANDLE_REFUND_OK(r)
        :: msg == payout_ok -> skip
        :: else -> skip
        fi

    :: d_step { (ticket_state == RESERVED) ->
        current_buyer = NO_BUYER; current_res_id = NO_RES; ticket_state = AVAILABLE }

    :: (ticket_state == PAID && nfull(pay_req)) ->
        ticket_state = REFUNDED;
        pay_req ! refund(current_buyer, current_res_id)

    :: (ticket_state == DELIVERED && nfull(pay_req)) ->
        d_step { deliveryConfirmed = true; ticket_state = SETTLED };
        pay_req ! payout(current_buyer, current_res_id)
    od;

end_mkt:
    do
    :: mkt_req ? msg, b, r ->
        if
        :: (msg == reserve && b < N) -> buyer_ch[b] ! reserve_fail(NO_RES)
        :: (msg == cancel && b < N)  -> buyer_ch[b] ! cancel_fail(r)
        :: (msg == confirm && b < N) -> buyer_ch[b] ! confirm_fail(r)
        :: (msg == withdraw)         -> seller_ch ! withdraw_fail
        :: (msg == deliver)          -> seller_ch ! deliver_fail
        :: else -> skip
        fi
    :: pay_resp ? msg, b, r ->
        if
        :: msg == charge_ok -> d_step { stale_refund_pending++ }; pay_req ! refund(b, r)
        :: msg == refund_ok -> HANDLE_REFUND_OK(r)
        :: else -> skip
        fi
    od
}

/* ---- Seller and Buyer: participants.pml without atomic ---- */
#define SELLER_ID 0

proctype Seller() {
    mtype:msg reply;
    bool withdraw_tried  = false;
    bool deliver_decided = false;

end_seller:
    do
    :: (ticket_state == AVAILABLE && !withdraw_tried) ->
        withdraw_tried = true;
        mkt_req ! withdraw(SELLER_ID, NO_RES);
        seller_ch ? reply
    :: (ticket_state == PAID && !deliver_decided) ->
        deliver_decided = true;
        if
        :: mkt_req ! deliver(SELLER_ID, NO_RES);
           seller_ch ? reply
        :: skip
        fi
    od
}

proctype Buyer(byte id) {
    mtype:msg reply;
    byte attempts = 0;
    byte my_res   = NO_RES;
    byte tmp_r    = NO_RES;
    bool confirm_decided = false;
    bool spoofed  = false;

end_buyer:
    do
    :: (attempts < K && ticket_state == AVAILABLE) ->
        attempts++;
        mkt_req ! reserve(id, NO_RES);
        buyer_ch[id] ? reply, tmp_r;
        if
        :: reply == reserve_ok ->
            my_res = tmp_r;
            if
            :: mkt_req ! cancel(id, my_res);
               buyer_ch[id] ? reply, tmp_r
            :: skip
            fi
        :: else -> skip
        fi
    :: (ticket_state == DELIVERED && current_buyer == id && !confirm_decided) ->
        confirm_decided = true;
        if
        :: mkt_req ! confirm(id, my_res);
           buyer_ch[id] ? reply, tmp_r
        :: skip
        fi
    :: (!spoofed && current_buyer != id && current_buyer != NO_BUYER && !is_terminal) ->
        spoofed = true;
        if
        :: mkt_req ! cancel(id, 1);  buyer_ch[id] ? reply, tmp_r
        :: mkt_req ! confirm(id, 1); buyer_ch[id] ? reply, tmp_r
        fi
    od
}


proctype PaymentService() {
    mtype:msg cmd;
    byte b, r;

end_payment:
    do
    :: pay_req ? cmd, b, r ->
        if
        :: cmd == charge ->
            if
            :: (r > NO_RES && r < MAX_RES_ID && charge_status[r] != CHG_NONE) ->
                violation_dup_settlement = true;
                pay_resp ! charge_fail(b, r)
            :: else ->
                if
                :: (b < N && r > NO_RES && r < MAX_RES_ID && charge_status[r] == CHG_NONE && balance[b] >= 1) ->
                    d_step { balance[b]--; escrow++; charge_status[r] = CHG_HELD; charge_payer[r] = b; assert(LEDGER_OK) };
                    pay_resp ! charge_ok(b, r)
                :: pay_resp ! charge_fail(b, r)
                fi
            fi
        :: cmd == payout ->
            if
            :: (b < N && r > NO_RES && r < MAX_RES_ID && charge_status[r] == CHG_HELD && charge_payer[r] == b) ->
                d_step { escrow--; seller_bal++; charge_status[r] = CHG_PAID_OUT; payout_res = r; assert(LEDGER_OK) };
                pay_resp ! payout_ok(b, r)
            :: else -> violation_dup_settlement = true
            fi
        :: cmd == refund ->
            if
            :: (b < N && r > NO_RES && r < MAX_RES_ID && charge_status[r] == CHG_HELD && charge_payer[r] == b) ->
                d_step { escrow--; balance[b]++; charge_status[r] = CHG_REFUNDED; assert(LEDGER_OK) };
                pay_resp ! refund_ok(b, r)
            :: else -> violation_dup_settlement = true
            fi
        :: else -> assert(false)
        fi
    od
}

init {
    byte i = 0;
    atomic {
        run Marketplace(); run PaymentService(); run Seller();
        do :: i < N -> run Buyer(i); i++ :: else -> break od
    }
}

#include "properties.pml"
