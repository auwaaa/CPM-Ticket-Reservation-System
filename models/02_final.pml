/*
 * 02_final.pml - Hardened model of the Ticket Reservation System
 * Must satisfy all safety properties (S1-S7), deadlock freedom, and
 * liveness properties (L1-L5) of docs/revised_project_proposal.md.
 *
 * File Organization: Option A (single-file section markers per team agreement)
 *
 * Lines tagged [M3] inside M1's section were added by M3 and do not change
 * the protocol logic:
 *   - OBS_* calls: ghost observers (they only write violation_* ghosts);
 *   - atomic { ... } around each message/timeout handler. Justification
 *     (reduction argument, Lipton 1975): each handler is
 *         [receive on a channel only the Marketplace reads]
 *         [exactly ONE d_step that other processes / the claims can see]
 *         [sends on channels only the Marketplace writes]
 *     plus local bookkeeping. Moving the receive later and the sends earlier
 *     never changes what another process can observe, so making the handler
 *     atomic removes only orderings that are equivalent to explored ones.
 *     Caveat: channels are bounded; mkt_req[4] holds at most N+1 requests
 *     (one per participant), so it is never full for N <= 3.
 *     Cross-check: models/04_no_atomic.pml (no atomic anywhere) gives the
 *     same 13 results (docs/m3_ltl_and_counterexamples.md, Section 3);
 *   - msg = 0; b = 0; r = 0 at the end of a handler: clears dead locals so
 *     that states differing only in "last message seen" are merged.
 * The M2 section (`Seller` & `Buyer`) follows the v2 contract in
 * docs/temp_role_execution_plan.md §4.1 (reviewed & signed off by M2: Uy).
 */

#include "defs.pml"

/* === M1 SECTION START: Marketplace === */
proctype Marketplace() {
    mtype:msg msg;
    byte b, r, assigned_r;

    /* Phase 1: Active ticket lifecycle (FR-1..FR-11, Assumption 6).
     * end_active [M3]: an unsold listing with no pending work (buyers out of
     * attempts, seller idle) is a legitimate quiescent state, not a deadlock. */
end_active:
    do
    :: is_terminal ->
        break

    /* ---- user commands ---- */
    :: atomic { (nfull(pay_req) && nempty(mkt_req)) ->            /* [M3] atomic */
        mkt_req ? msg, b, r;
        if
        :: msg == reserve ->
            if
            :: (ticket_state == AVAILABLE && b < N && next_res_id < MAX_RES_ID) ->
                d_step {
                    OBS_RESERVE_GRANT();                            /* [M3] S2 observer */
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
                    OBS_WITHDRAW();                                 /* [M3] S3 observer */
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
            :: (ticket_state == DELIVERED && b == current_buyer && r == current_res_id && r != NO_RES && b < N) ->
                d_step {
                    OBS_CONFIRM(b, r);
                    deliveryConfirmed = true;
                    ticket_state = SETTLED
                };
                pay_req ! payout(b, r);
                buyer_ch[b] ! confirm_ok(r)
            :: else ->
                REPLY_BUYER(b, confirm_fail, r)
            fi

        :: else -> skip
        fi;
        msg = 0; b = 0; r = 0; assigned_r = 0                       /* [M3] clear dead locals */
       }

    /* ---- payment results ---- */
    :: atomic { pay_resp ? msg, b, r ->                              /* [M3] atomic */
        if
        :: msg == charge_ok ->
            if
            :: (ticket_state == RESERVED && b == current_buyer && r == current_res_id && r != NO_RES) ->
                d_step {
                    OBS_CHARGE_ACCEPT(b, r);                        /* [M3] S4 observer */
                    ever_paid = true;
                    sale_count++;
                    sale_buyer = b;
                    sale_res_id = r;
                    ticket_state = PAID
                }
            :: else ->
                /* FR-9 / S4 / L4: Stale charge_ok triggers refund without mutating listing state */
                d_step { stale_refund_pending++ };
                pay_req ! refund(b, r)
            fi

        :: msg == charge_fail ->
            /* FR-8(a): Matching charge_fail releases active reservation back to AVAILABLE */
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
        msg = 0; b = 0; r = 0                                       /* [M3] clear dead locals */
       }

    /* FR-8(c): Abstract res_timeout (RESERVED -> AVAILABLE) */
    :: d_step {
        (ticket_state == RESERVED) ->
        current_buyer = NO_BUYER;
        current_res_id = NO_RES;
        ticket_state = AVAILABLE
    }

    /* FR-10(b): Abstract delivery_timeout (PAID -> REFUNDED) */
    :: atomic { (ticket_state == PAID && nfull(pay_req)) ->          /* [M3] atomic */
        ticket_state = REFUNDED;
        pay_req ! refund(current_buyer, current_res_id)
       }

    /* FR-11(b), Assumption 6: Abstract confirm_timeout (DELIVERED -> SETTLED) */
    :: atomic { (ticket_state == DELIVERED && nfull(pay_req)) ->     /* [M3] atomic */
        d_step {
            deliveryConfirmed = true;
            ticket_state = SETTLED
        };
        pay_req ! payout(current_buyer, current_res_id)
       }
    od;

    /* Phase 2: Terminal drain loop (reject late user commands & refund late stale charges per L3/L4) */
end_mkt:
    do
    :: atomic { mkt_req ? msg, b, r ->                               /* [M3] atomic */
        if
        :: (msg == reserve && b < N) -> buyer_ch[b] ! reserve_fail(NO_RES)
        :: (msg == cancel && b < N)  -> buyer_ch[b] ! cancel_fail(r)
        :: (msg == confirm && b < N) -> buyer_ch[b] ! confirm_fail(r)
        :: (msg == withdraw)         -> seller_ch ! withdraw_fail
        :: (msg == deliver)          -> seller_ch ! deliver_fail
        :: else -> skip
        fi;
        msg = 0; b = 0; r = 0                                       /* [M3] clear dead locals */
       }

    :: atomic { pay_resp ? msg, b, r ->                              /* [M3] atomic */
        if
        :: msg == charge_ok ->
            d_step { stale_refund_pending++ };
            pay_req ! refund(b, r)
        :: msg == refund_ok ->
            HANDLE_REFUND_OK(r)
        :: else -> skip
        fi;
        msg = 0; b = 0; r = 0                                       /* [M3] clear dead locals */
       }
    od;
}
/* === M1 SECTION END: Marketplace === */

/* === M2 SECTION START: Participants (Seller & Buyer) === */
#ifdef SPLIT_PARTICIPANTS   /* [M3] optional: spin -a -DSPLIT_PARTICIPANTS (default build unchanged) */
#include "participants_split.pml"
#else
#include "participants.pml"
#endif
/* === M2 SECTION END: Participants (Seller & Buyer) === */

/* === M3 SECTION START: PaymentService === */
/*
 * Atomic integer escrow ledger (Assumption 7) with per-charge single
 * settlement (S6). Every ledger mutation is one d_step, so no process and no
 * never claim can observe a half-done transfer (S7 holds in EVERY state).
 *
 *   charge(b, r) : balance[b] -1, escrow +1, charge_status[r]: NONE -> HELD
 *                  (or a non-deterministic decline -> charge_fail)
 *   payout(b, r) : escrow -1, seller_bal +1,     charge_status[r]: HELD -> PAID_OUT
 *   refund(b, r) : escrow -1, balance[b] +1,     charge_status[r]: HELD -> REFUNDED
 *
 * A payout/refund whose charge is not HELD (never charged, declined, or
 * already settled) moves NO money: it is rejected and recorded in the
 * violation_dup_settlement ghost, so S6 reports the protocol error.
 * A refund must name the buyer who was actually charged for r (checked
 * against charge_payer[r]), so money can never be refunded to someone else.
 *
 * Atomicity (two levels, both justified):
 *   - d_step around each ledger transfer: Assumption 7. A transfer is one
 *     bank transaction; a state with money "in the air" does not exist in
 *     the real system, so it must not exist in the model either.
 *   - atomic around each request: [receive on pay_req, read only here]
 *     [one ledger d_step] [send on pay_resp, written only here]. Same
 *     reduction argument as the Marketplace handlers (see the file header).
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
            :: (r > NO_RES && r < MAX_RES_ID && charge_status[r] != CHG_NONE) ->
                violation_dup_settlement = true;    /* rejected: duplicate charge for same r */
                pay_resp ! charge_fail(b, r)
            :: else ->
                if
                :: (b < N && r > NO_RES && r < MAX_RES_ID && charge_status[r] == CHG_NONE && balance[b] >= 1) ->
                    d_step {
                        balance[b]--;
                        escrow++;
                        charge_status[r] = CHG_HELD;
                        charge_payer[r] = b;
                        assert(LEDGER_OK)
                    };
                    pay_resp ! charge_ok(b, r)
                :: pay_resp ! charge_fail(b, r)    /* gateway declines (Assumption 4: always answers) */
                fi
            fi

        :: cmd == payout ->
            if
            :: (b < N && r > NO_RES && r < MAX_RES_ID && charge_status[r] == CHG_HELD && charge_payer[r] == b) ->
                d_step {
                    escrow--;
                    seller_bal++;
                    charge_status[r] = CHG_PAID_OUT;
                    payout_res = r;
                    assert(LEDGER_OK)
                };
                pay_resp ! payout_ok(b, r)
            :: else ->
                violation_dup_settlement = true     /* rejected: unbacked, duplicate, or wrong-payer payout */
            fi

        :: cmd == refund ->
            if
            :: (b < N && r > NO_RES && r < MAX_RES_ID && charge_status[r] == CHG_HELD && charge_payer[r] == b) ->
                d_step {
                    escrow--;
                    balance[b]++;
                    charge_status[r] = CHG_REFUNDED;
                    assert(LEDGER_OK)
                };
                pay_resp ! refund_ok(b, r)
            :: else ->
                violation_dup_settlement = true     /* rejected: unbacked, duplicate or misdirected refund */
            fi

        :: else ->
            assert(false)                           /* only charge/payout/refund travel on pay_req */
        fi;
        cmd = 0; b = 0; r = 0                       /* clear dead locals */
       }
    od
}
/* === M3 SECTION END: PaymentService === */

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
