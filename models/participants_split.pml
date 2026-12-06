/*
 * participants_split.pml - Seller and Buyer(id) with only reduction-justified
 * atomic blocks. PROPOSAL by M3 for M2 (owner of participants.pml); NOT used
 * by default. Build with:  spin -a -DSPLIT_PARTICIPANTS models/02_final.pml
 *
 * Same choices, flags and bounds as participants.pml. The only difference is
 * where atomicity ends. participants.pml makes "check the listing state ->
 * send the request" one atomic step; that step contains TWO actions other
 * processes can see (reading the global ticket_state and appending to the
 * shared mkt_req queue), so the reduction argument does not cover it.
 * Here every atomic block contains at most ONE such action:
 *   atomic { global guard ; local flag update }   -> the guard read
 *   send on mkt_req                               -> its own step
 *   atomic { receive own reply ; local decision ; at most one send }
 *        (buyer_ch[id] / seller_ch are read only by their owner and are never
 *         full, so the receive commutes with every other process's action)
 * Result (N=2, K=2): see docs/m3_ltl_and_counterexamples.md, Section 3.
 */
#define SELLER_ID 0   /* sender_id field is unused for seller commands */

proctype Seller() {
    mtype:msg reply;
    bool withdraw_tried  = false;
    bool deliver_decided = false;

end_seller:
    do
    :: atomic { (ticket_state == AVAILABLE && !withdraw_tried) -> withdraw_tried = true };
       mkt_req ! withdraw(SELLER_ID, NO_RES);
       atomic { seller_ch ? reply; reply = 0 }
    :: atomic { (ticket_state == PAID && !deliver_decided) -> deliver_decided = true };
       if
       :: mkt_req ! deliver(SELLER_ID, NO_RES);
          atomic { seller_ch ? reply; reply = 0 }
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
    :: atomic { (attempts < K && ticket_state == AVAILABLE) -> attempts++ };
       mkt_req ! reserve(id, NO_RES);
       atomic {
           buyer_ch[id] ? reply, tmp_r;
           if
           :: reply == reserve_ok ->
               my_res = tmp_r;
               if
               :: mkt_req ! cancel(id, my_res);
                  buyer_ch[id] ? reply, tmp_r          /* blocks: atomicity is released here */
               :: skip
               fi
           :: else -> skip
           fi;
           reply = 0; tmp_r = 0
       }
    :: atomic { (ticket_state == DELIVERED && current_buyer == id && !confirm_decided) -> confirm_decided = true };
       if
       :: mkt_req ! confirm(id, my_res);
          atomic { buyer_ch[id] ? reply, tmp_r; reply = 0; tmp_r = 0 }
       :: skip
       fi
    :: atomic { (!spoofed && current_buyer != id && current_buyer != NO_BUYER && !is_terminal) -> spoofed = true };
       if
       :: mkt_req ! cancel(id, 1)
       :: mkt_req ! confirm(id, 1)
       fi;
       atomic { buyer_ch[id] ? reply, tmp_r; reply = 0; tmp_r = 0 }
    od
}
