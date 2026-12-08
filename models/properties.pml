/*
 * properties.pml - LTL specification S1-S7 (safety) and L1-L5 (liveness)
 * Ticket Reservation System (CPM Group 2) — Owner: M3
 *
 * Source of truth: docs/revised_project_proposal.md, Section 8.
 * Included by BOTH 01_naive.pml and 02_final.pml, so the buggy and the
 * hardened model are judged by exactly the same formulas.
 *
 * Conventions
 *  - No X (next) operator anywhere: every formula is stutter-invariant, so
 *    SPIN's partial-order reduction stays sound (spinroot ltl.html).
 *  - Safety claims have the shape [] P (S3 nests a [] inside). SPIN turns
 *    their negation into a never claim whose violation is an assert, so they
 *    are verified in a -DSAFETY build: ./pan -N S1 ... ./pan -N S7
 *  - Liveness claims have the response shape [] (P -> <> Q) and are verified
 *    with acceptance-cycle search under weak fairness: ./pan -a -f -N L1 ...
 *  - Any ltl block disables pan's deadlock check ("invalid end states -
 *    (disabled by never claim)"). Check deadlocks separately with a build
 *    compiled with -DNOCLAIM.
 *  - What the claims can see: SPIN evaluates a claim after each transition,
 *    and a non-blocking atomic block or d_step counts as ONE transition
 *    (checked: atomic { x = 1; x = 0 } satisfies [] (x == 0)). "Every
 *    reachable state" therefore means every state between atomic blocks.
 *    models/04_no_atomic.pml, where only single logical changes are d_steps,
 *    gives the same results (docs/m3_ltl_and_counterexamples.md, Section 3).
 *  - Every property has been shown to FAIL on some faulty model (naive model
 *    or a single-fault mutant), so none of them holds vacuously (same doc).
 */

/* ---------------------------------------------------------------- Safety -- */

/* S1 At-Most-Once Sale: PAID is entered at most once, post-payment states
 * always have the sale ghosts latched, and the sale's (buyer, reservation)
 * pair never changes. */
ltl S1 {
    [] ( (sale_count <= 1) &&
         ((ticket_state == PAID || ticket_state == DELIVERED ||
           ticket_state == SETTLED || ticket_state == REFUNDED) -> (ever_paid && sale_count == 1)) &&
         (ever_paid -> (current_buyer == sale_buyer && current_res_id == sale_res_id &&
                        sale_buyer != NO_BUYER && sale_res_id != NO_RES)) )
}

/* S2 Mutual Exclusion of Reservations: a reservation is only granted from
 * AVAILABLE with no holder, an active reservation is only canceled by its
 * own holder (b, r), and a RESERVED listing always has one holder (b, r).
 * The model has a single current_buyer, so "two holders at once" cannot be
 * represented; S2 checks that no grant or spoofed cancel breaks exclusivity. */
ltl S2 {
    [] ( !violation_mutex_reserve && !violation_bad_cancel &&
         (ticket_state == RESERVED -> (current_buyer != NO_BUYER && current_res_id != NO_RES)) )
}

/* S3 Withdrawal Integrity: withdraw is accepted only from AVAILABLE; a
 * WITHDRAWN listing was never sold or delivered, has no holder or active
 * reservation, has zero seller payout, and stays WITHDRAWN forever. */
ltl S3 {
    [] ( !violation_bad_withdraw &&
         (ticket_state == WITHDRAWN ->
              (!ever_paid && !ever_delivered && current_buyer == NO_BUYER &&
               current_res_id == NO_RES && seller_bal == 0 &&
               [] (ticket_state == WITHDRAWN))) )
}

/* S4 No Stale Charge Acceptance: a charge_ok/charge_fail is only accepted if it
 * matches the active (b, r) in RESERVED, and the seller is only ever paid
 * for the sale's own reservation. A stale charge may sit in escrow until it
 * is refunded (that is L4, not a violation of S4). */
ltl S4 {
    [] ( !violation_stale_accept &&
         (payout_res != NO_RES -> payout_res == sale_res_id) )
}

/* S5 Confirmed Delivery Before Payout: confirm is accepted only in DELIVERED
 * from the active (b, r), and whenever the seller holds money, the ticket was
 * delivered, delivery was confirmed (explicitly or by confirm_timeout), and
 * the listing is SETTLED. */
ltl S5 {
    [] ( !violation_bad_confirm &&
         (seller_bal > 0 -> (ever_delivered && deliveryConfirmed && ticket_state == SETTLED)) )
}

/* S6 Single Settlement per Charge: no duplicate charge and no payout/refund is
 * ever attempted on a charge that is not HELD (no duplicates, no unbacked
 * settlements), hence the seller is paid at most once. */
ltl S6 {
    [] ( !violation_dup_settlement && seller_bal <= 1 )
}

/* S7 Strict Money Conservation: sum(balance) + escrow + seller_bal == B0,
 * no account is negative, and no buyer exceeds INIT_BAL in every state. */
ltl S7 {
    [] LEDGER_OK
}

/* -------------------------------------------------------------- Liveness -- */

/* L1 Reservation Termination: RESERVED is always eventually left. */
ltl L1 {
    [] ( ticket_state == RESERVED -> <> (ticket_state == AVAILABLE || ticket_state == PAID) )
}

/* L2 Non-Delivery Refund: a PAID listing is either eventually delivered, or
 * it eventually reaches REFUNDED with the buyer's charge actually refunded. */
ltl L2 {
    [] ( ticket_state == PAID ->
         <> (ever_delivered ||
             (ticket_state == REFUNDED && charge_status[sale_res_id] == CHG_REFUNDED)) )
}

/* L3 Escrow Resolution: every held charge is eventually paid out or refunded. */
ltl L3 {
    [] ( escrow > 0 -> <> (escrow == 0) )
}

/* L4 Late-Payment Refund: every stale charge_ok (including any still queued
 * in pay_resp after the listing reaches a terminal state) eventually has its
 * refund completed and escrow emptied. */
ltl L4 {
    [] ( (stale_refund_pending > 0 || (is_terminal && escrow > 0)) ->
         <> (stale_refund_pending == 0 && escrow == 0) )
}

/* L5 Post-Sale Termination: once PAID, the listing eventually reaches
 * SETTLED (with seller paid out) or REFUNDED (with buyer refunded). */
ltl L5 {
    [] ( ticket_state == PAID ->
         <> ((ticket_state == SETTLED && seller_bal == 1 && charge_status[sale_res_id] == CHG_PAID_OUT) ||
             (ticket_state == REFUNDED && charge_status[sale_res_id] == CHG_REFUNDED)) )
}
