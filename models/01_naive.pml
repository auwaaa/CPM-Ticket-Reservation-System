/*
 * 01_naive.pml - Naive (buggy) model of the Ticket Reservation System
 * Owner: M3. Purpose: reproduce concrete SPIN counterexamples for the
 * safety properties S1, S4, S5 and S7 (Barrier 2), and illustrate the
 * liveness failures L3/L4 that a missing stale-charge refund causes.
 *
 * Everything that is NOT a bug is identical to 02_final.pml: the same
 * defs.pml, the same Seller/Buyer (M2 section is copied verbatim), the same
 * ghost observers, the same atomic message handling (Assumption 3) and the
 * same properties.pml. Each counterexample therefore points at exactly one
 * injected defect. Every defect is tagged [BUG-n] in the code.
 *
 *  [BUG-1] -> S1  Re-entrant payment acceptance. charge_ok is accepted while
 *                 RESERVED *or already PAID* ("a duplicate confirmation is
 *                 harmless"), so a second charge_ok sells the listing again
 *                 and overwrites current_res_id.
 *  [BUG-2] -> S4  ABA stale-charge acceptance. charge_ok is matched on the
 *                 buyer id only, not on the reservation id, so a late
 *                 charge_ok(b, r1) from b's expired attempt is accepted for
 *                 b's new reservation r2 (the exact scenario of the proposal's
 *                 "Why res_id is required" rationale).
 *  [BUG-3] -> S5  Unguarded confirmation. confirm is accepted in PAID as well
 *                 as DELIVERED and without checking (b, r), so any buyer can
 *                 trigger the seller payout before the ticket is delivered.
 *  [BUG-4] -> S7  Optimistic refund-on-cancel + unchecked refund.
 *                 (a) cancel immediately sends refund(b, r), assuming the
 *                     charge already succeeded, although charge(b, r) may
 *                     still be pending or be declined;
 *                 (b) the naive PaymentService refunds/pays out without
 *                     checking that the charge is HELD, and clamps escrow at
 *                     0 instead of rejecting, so money is created.
 *  [BUG-5] -> L3, L4  Stale charge_ok is silently dropped (no refund), so the
 *                 buyer's money stays in escrow forever.
 *
 * Note on "missing atomicity": the Marketplace is the single consumer of
 * mkt_req/pay_resp, so a non-atomic handler cannot be interleaved with
 * another handler of the same process. Splitting handlers would only expose
 * torn intermediate states to the never claim (a modelling artefact, not a
 * protocol bug), so the injected defects are guard/logic defects instead.
 * The atomic handlers are justified exactly as in 02_final.pml (header
 * there); they are kept identical so each counterexample isolates one bug.
 */

#include "defs.pml"

/* === M1 SECTION START: Naive Marketplace (Buggy) === */
proctype Marketplace() {
    mtype:msg msg;
    byte b, r, assigned_r;

end_active:
    do
    :: is_terminal ->
        break

    /* ---- user commands ---- */
    :: atomic { (nfull(pay_req) && nempty(mkt_req)) ->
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
            :: else ->
                REPLY_BUYER(b, reserve_fail, NO_RES)
            fi

        :: msg == withdraw ->
            if
            :: (ticket_state == AVAILABLE) ->
                d_step {
                    OBS_WITHDRAW();
                    ticket_state = WITHDRAWN
                };
                seller_ch ! withdraw_ok
            :: else ->
                seller_ch ! withdraw_fail
            fi

        :: msg == cancel ->
            if
            :: (ticket_state == RESERVED && b == current_buyer && r == current_res_id && r != NO_RES && b < N) ->
                d_step {
                    OBS_CANCEL(b, r);
                    current_buyer = NO_BUYER;
                    current_res_id = NO_RES;
                    ticket_state = AVAILABLE
                };
                pay_req ! refund(b, r);              /* [BUG-4a] refund before the charge outcome is known */
                buyer_ch[b] ! cancel_ok(r)
            :: else ->
                REPLY_BUYER(b, cancel_fail, r)
            fi

        :: msg == deliver ->
            if
            :: (ticket_state == PAID) ->
                d_step {
                    ever_delivered = true;
                    ticket_state = DELIVERED
                };
                seller_ch ! deliver_ok
            :: else ->
                seller_ch ! deliver_fail
            fi

        :: msg == confirm ->
            if
            :: (ticket_state == PAID || ticket_state == DELIVERED) && b < N ->   /* [BUG-3] no DELIVERED-only, no (b, r) check */
                d_step {
                    OBS_CONFIRM(b, r);
                    deliveryConfirmed = true;
                    ticket_state = SETTLED
                };
                pay_req ! payout(current_buyer, current_res_id);
                buyer_ch[b] ! confirm_ok(r)
            :: else ->
                REPLY_BUYER(b, confirm_fail, r)
            fi

        :: else -> skip
        fi;
        msg = 0; b = 0; r = 0; assigned_r = 0
       }

    /* ---- payment results ---- */
    :: atomic { pay_resp ? msg, b, r ->
        if
        :: msg == charge_ok ->
            if
            :: (ticket_state == RESERVED || ticket_state == PAID) && b == current_buyer ->  /* [BUG-1] re-entry, [BUG-2] no r check */
                d_step {
                    OBS_CHARGE_ACCEPT(b, r);
                    if
                    :: !ever_paid -> sale_buyer = b; sale_res_id = r   /* ghost: latch the FIRST sale */
                    :: else -> skip
                    fi;
                    ever_paid = true;
                    sale_count++;
                    current_res_id = r;               /* "bind the paid reservation" */
                    ticket_state = PAID
                }
            :: else ->
                d_step { stale_refund_pending++ }    /* ghost: a refund is now owed       */
                                                      /* [BUG-5] ...but none is ever sent */
            fi

        :: msg == charge_fail ->
            if
            :: (ticket_state == RESERVED && b == current_buyer && r == current_res_id && r != NO_RES) ->
                d_step {
                    OBS_CHARGE_FAIL(b, r);
                    current_buyer = NO_BUYER;
                    current_res_id = NO_RES;
                    ticket_state = AVAILABLE
                }
            :: else -> skip
            fi

        :: msg == refund_ok ->
            HANDLE_REFUND_OK(r)

        :: msg == payout_ok ->
            skip

        :: else -> skip
        fi;
        msg = 0; b = 0; r = 0
       }

    /* FR-8(c): Abstract res_timeout (RESERVED -> AVAILABLE) */
    :: d_step {
        (ticket_state == RESERVED) ->
        current_buyer = NO_BUYER;
        current_res_id = NO_RES;
        ticket_state = AVAILABLE
    }

    /* FR-10(b): Abstract delivery_timeout (PAID -> REFUNDED) */
    :: atomic { (ticket_state == PAID && nfull(pay_req)) ->
        ticket_state = REFUNDED;
        pay_req ! refund(current_buyer, current_res_id)
       }

    /* FR-11(b): Abstract confirm_timeout (DELIVERED -> SETTLED) */
    :: atomic { (ticket_state == DELIVERED && nfull(pay_req)) ->
        d_step {
            deliveryConfirmed = true;
            ticket_state = SETTLED
        };
        pay_req ! payout(current_buyer, current_res_id)
       }
    od;

end_mkt:
    do
    :: atomic { mkt_req ? msg, b, r ->
        if
        :: (msg == reserve && b < N) -> buyer_ch[b] ! reserve_fail(NO_RES)
        :: (msg == cancel && b < N)  -> buyer_ch[b] ! cancel_fail(r)
        :: (msg == confirm && b < N) -> buyer_ch[b] ! confirm_fail(r)
        :: (msg == withdraw)         -> seller_ch ! withdraw_fail
        :: (msg == deliver)          -> seller_ch ! deliver_fail
        :: else -> skip
        fi;
        msg = 0; b = 0; r = 0
       }

    :: atomic { pay_resp ? msg, b, r ->
        if
        :: msg == charge_ok ->
            d_step { stale_refund_pending++ }        /* [BUG-5] owed, never refunded */
        :: msg == refund_ok ->
            HANDLE_REFUND_OK(r)
        :: else -> skip
        fi;
        msg = 0; b = 0; r = 0
       }
    od;
}
/* === M1 SECTION END: Naive Marketplace === */

/* === M2 SECTION START: Participants (Seller & Buyer) === */
#ifdef SPLIT_PARTICIPANTS   /* same optional switch as 02_final.pml */
#include "participants_split.pml"
#else
#include "participants.pml"
#endif
/* === M2 SECTION END: Participants (Seller & Buyer) === */


/* === M3 SECTION START: Naive PaymentService (Buggy) === */
/*
 * Same atomic ledger operations as 02_final.pml, but payout/refund trust the
 * caller: they do not check that the charge is HELD (or who paid it), and
 * they clamp escrow at 0 instead of rejecting. The S6 observer line is the
 * same instrumentation as in the final model; it only records the fact.
 */
proctype PaymentService() {
    mtype:msg cmd;
    byte b, r;

end_payment:
    do
    :: atomic { pay_req ? cmd, b, r ->
        if
        :: cmd == charge ->
            if
            :: (b < N && r > NO_RES && r < MAX_RES_ID && charge_status[r] == CHG_NONE && balance[b] >= 1) ->
                d_step {
                    balance[b]--;
                    escrow++;
                    charge_status[r] = CHG_HELD;
                    charge_payer[r] = b
                };
                pay_resp ! charge_ok(b, r)
            :: pay_resp ! charge_fail(b, r)
            fi

        :: cmd == payout ->                          /* [BUG-4b] no HELD check, escrow clamped */
            d_step {
                violation_dup_settlement = (violation_dup_settlement || charge_status[r] != CHG_HELD);
                seller_bal++;
                if
                :: escrow > 0 -> escrow--
                :: else -> skip
                fi;
                charge_status[r] = CHG_PAID_OUT;
                payout_res = r
            };
            pay_resp ! payout_ok(b, r)

        :: cmd == refund ->                          /* [BUG-4b] no HELD check, escrow clamped */
            d_step {
                violation_dup_settlement = (violation_dup_settlement || charge_status[r] != CHG_HELD);
                balance[b]++;
                if
                :: escrow > 0 -> escrow--
                :: else -> skip
                fi;
                charge_status[r] = CHG_REFUNDED
            };
            pay_resp ! refund_ok(b, r)

        :: else -> skip
        fi;
        cmd = 0; b = 0; r = 0
       }
    od
}
/* === M3 SECTION END: Naive PaymentService === */

/* === M1 SECTION START: Init === */
init {
    byte i = 0;
    atomic {
        run Marketplace();
        run PaymentService();
        run Seller();
        do
        :: i < N ->
            run Buyer(i);
            i++
        :: else -> break
        od;
    }
}
/* === M1 SECTION END: Init === */

/* === M3 SECTION START: LTL Specifications (S1-S7, L1-L5) === */
#include "properties.pml"
/* === M3 SECTION END: LTL Specifications (S1-S7, L1-L5) === */
