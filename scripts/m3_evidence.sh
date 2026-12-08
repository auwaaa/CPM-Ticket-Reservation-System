#!/usr/bin/env bash
# m3_evidence.sh - [M3] evidence that the 12 LTL properties are meaningful.
#
#   Part 1, mutants.   Each mutant is models/02_final.pml with ONE injected fault,
#                      made here by an exact text replacement (the script prints the
#                      diff). The claim that should catch the fault must be VIOLATED.
#                      Some mutants also list a claim that must still HOLD: that shows
#                      what a property does not cover (e.g. S7 cannot see stuck money).
#   Part 2, witnesses. For each important scenario X, the claim "X never happens" is
#                      checked on the unchanged final model. It must be VIOLATED,
#                      which proves X is reachable, so no property passes only
#                      because its situation never occurs.
#
# Usage (from the repo root):  bash scripts/m3_evidence.sh [all|mutants|witnesses]
# Needs spin and gcc on PATH. Everything runs in a temporary folder: models/ is not
# changed. Takes about 5 minutes. Each line ends in OK or UNEXPECTED; the last line
# counts them. Explained in docs/m3_ltl_and_counterexamples.md, Section 2.3.

WHAT="${1:-all}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
cp "$ROOT"/models/*.pml "$WORK"/ || exit 1
cd "$WORK" || exit 1
ok=0; bad=0

# mutate <in> <out> <count> <from> <to>: replace text <from> by <to> in <in>.
# Any run of white space in <from> matches any run of white space, so re-indenting
# the model does not break the script. <from> must occur exactly <count> times.
mutate() {
    FROM="$4" TO="$5" COUNT="$3" perl -0777 -ne '
        my $p = join("\\s+", map { quotemeta } split(/\s+/, $ENV{FROM}));
        my $n = () = /$p/g;
        if ($n != $ENV{COUNT}) { print STDERR "pattern found $n times, expected $ENV{COUNT}: $ENV{FROM}\n"; exit 1 }
        s/$p/$ENV{TO}/g; print' "$1" > "$2" || { echo "!! could not build $2: 02_final.pml changed"; exit 1; }
}

# check <model> <K> <safety|liveness> <claim> <violated|holds> <label>
check() {
    model="$1"; k="$2"; kind="$3"; claim="$4"; expect="$5"; label="$6"
    spin -a -DK="$k" "$model" > /dev/null || { echo "!! spin failed on $model"; exit 1; }
    if [ "$kind" = safety ]; then
        gcc -O2 -w -DSAFETY -DCOLLAPSE -o pan pan.c && ./pan -m1000000 -N "$claim" > run.log 2>&1
    else
        gcc -O2 -w -DNFAIR=3 -DCOLLAPSE -o pan pan.c && ./pan -m1000000 -a -f -N "$claim" > run.log 2>&1
    fi
    errors=$(grep -oE 'errors: [0-9]+' run.log | grep -oE '[0-9]+')
    states=$(grep -oE '[0-9.e+]+ states, stored' run.log | grep -oE '^[0-9.e+]+')
    got="holds"; [ "${errors:-0}" != 0 ] && got="violated"
    [ -z "$errors" ] && got="incomplete"
    if [ "$got" = "$expect" ]; then verdict="OK"; ok=$((ok + 1)); else verdict="UNEXPECTED"; bad=$((bad + 1)); fi
    printf "  %-34s K=%s %-3s expected %-8s got %-8s (%s states)  %s\n" \
        "$label" "$k" "$claim" "$expect" "$got" "${states:-?}" "$verdict"
    rm -f pan pan.* _spin_nvr.tmp ./*.trail
}

show() { echo; echo "== $1"; diff 02_final.pml "$2" | sed 's/^/     /'; }

if [ "$WHAT" = all ] || [ "$WHAT" = mutants ]; then
    echo "=== Part 1: single-fault mutants of 02_final.pml ==="

    # A: confirm_timeout pays out reservation 1 instead of the active one
    mutate 02_final.pml mutA.pml 1 \
        'pay_req ! payout(current_buyer, current_res_id)' \
        'pay_req ! payout(current_buyer, 1)   /* MUTANT A */'
    show "A: confirm_timeout pays out reservation 1" mutA.pml
    check mutA.pml 2 safety S6 violated "A wrong payout"

    # B: charge_ok accepted without checking the reservation id (the ABA bug)
    mutate 02_final.pml mutB.pml 1 \
        'b == current_buyer && r == current_res_id && r != NO_RES) -> d_step { OBS_CHARGE_ACCEPT' \
        'b == current_buyer && r != NO_RES) ->   /* MUTANT B */
                d_step {
                    OBS_CHARGE_ACCEPT'
    show "B: charge_ok matched on the buyer only" mutB.pml
    check mutB.pml 2 safety S4 violated "B ABA"

    # C: a late charge_ok is no longer refunded (both places that handle it)
    mutate 02_final.pml mutC.pml 2 \
        'd_step { stale_refund_pending++ }; pay_req ! refund(b, r)' \
        'd_step { stale_refund_pending++ }; skip   /* MUTANT C */'
    show "C: late charge_ok not refunded" mutC.pml
    check mutC.pml 1 liveness L3 violated "C stuck escrow"
    check mutC.pml 1 liveness L4 violated "C stuck escrow"
    check mutC.pml 1 safety   S7 holds    "C stuck money is still counted"

    # D: reserve accepted in any non-final state
    mutate 02_final.pml mutD.pml 1 \
        ':: (ticket_state == AVAILABLE && b < N && next_res_id < MAX_RES_ID) ->' \
        ':: (!is_terminal && b < N && next_res_id < MAX_RES_ID) ->   /* MUTANT D */'
    show "D: reserve without checking AVAILABLE" mutD.pml
    check mutD.pml 1 safety S2 violated "D double grant"

    # E: withdraw accepted in any non-final state
    mutate 02_final.pml mutE.pml 1 \
        ':: (ticket_state == AVAILABLE) -> d_step { OBS_WITHDRAW' \
        ':: (!is_terminal) ->   /* MUTANT E */
                d_step {
                    OBS_WITHDRAW'
    show "E: withdraw without checking AVAILABLE" mutE.pml
    check mutE.pml 1 safety S3 violated "E bad withdraw"

    # F: no delivery_timeout (assumption A6 removed for PAID)
    mutate 02_final.pml mutF.pml 1 \
        ':: atomic { (ticket_state == PAID && nfull(pay_req)) -> /* [M3] atomic */ ticket_state = REFUNDED; pay_req ! refund(current_buyer, current_res_id) }' \
        ':: false   /* MUTANT F: delivery_timeout removed */'
    show "F: no delivery_timeout" mutF.pml
    check mutF.pml 1 liveness L2 violated "F seller never delivers"
    check mutF.pml 1 liveness L5 violated "F seller never delivers"

    # G: no res_timeout
    mutate 02_final.pml mutG.pml 1 \
        ':: d_step { (ticket_state == RESERVED) -> current_buyer = NO_BUYER; current_res_id = NO_RES; ticket_state = AVAILABLE }' \
        ':: false   /* MUTANT G: res_timeout removed */'
    show "G: no res_timeout" mutG.pml
    check mutG.pml 1 liveness L1 holds "G payment always answers (A4)"

    # H2: the payment service may lose a charge request (A4 removed), timeout kept
    mutate 02_final.pml mutH2.pml 1 \
        ':: pay_resp ! charge_fail(b, r)' \
        ':: skip   /* MUTANT H: charge lost, never answered */
            :: pay_resp ! charge_fail(b, r)'
    show "H2: charge may be lost, res_timeout kept" mutH2.pml
    check mutH2.pml 1 liveness L1 holds "H2 timeout rescues it"

    # H: charge may be lost AND no res_timeout (A4 and A6 removed)
    mutate mutG.pml mutH.pml 1 \
        ':: pay_resp ! charge_fail(b, r)' \
        ':: skip   /* MUTANT H: charge lost, never answered */
            :: pay_resp ! charge_fail(b, r)'
    show "H: charge may be lost and no res_timeout" mutH.pml
    check mutH.pml 1 liveness L1 violated "H reservation never ends"

    # I: confirm_timeout sends refund instead of payout (Hole 1)
    mutate 02_final.pml mutI.pml 1 \
        'pay_req ! payout(current_buyer, current_res_id)' \
        'pay_req ! refund(current_buyer, current_res_id)   /* MUTANT I */'
    show "I: confirm_timeout refunds instead of payout" mutI.pml
    check mutI.pml 1 liveness L5 violated "I settled without payout"

    # J: confirm drops b == current_buyer check (Hole 2)
    mutate 02_final.pml mutJ.pml 1 \
        ':: (ticket_state == DELIVERED && b == current_buyer && r == current_res_id && r != NO_RES && b < N) -> d_step { OBS_CONFIRM' \
        ':: (ticket_state == DELIVERED && r == current_res_id && r != NO_RES && b < N) ->   /* MUTANT J */
                d_step {
                    OBS_CONFIRM'
    show "J: confirm drops b == current_buyer" mutJ.pml
    check mutJ.pml 1 safety S5 violated "J spoofed confirm (S5)"
    check mutJ.pml 1 safety S6 violated "J wrong-payer payout (S6)"

    # K: cancel drops (b, r) ownership check (Hole 2)
    mutate 02_final.pml mutK.pml 1 \
        ':: (ticket_state == RESERVED && b == current_buyer && r == current_res_id && r != NO_RES && b < N) -> d_step { OBS_CANCEL' \
        ':: (ticket_state == RESERVED && b < N) ->   /* MUTANT K */
                d_step {
                    OBS_CANCEL'
    show "K: cancel drops (b, r) check" mutK.pml
    check mutK.pml 1 safety S2 violated "K spoofed cancel"

    # L: refund drops charge_payer[r] == b and credits wrong buyer (Hole 3)
    mutate 02_final.pml mutL.pml 1 \
        ':: (b < N && r > NO_RES && r < MAX_RES_ID && charge_status[r] == CHG_HELD && charge_payer[r] == b) -> d_step { escrow--; balance[b]++; charge_status[r] = CHG_REFUNDED; assert(LEDGER_OK) };' \
        ':: (b < N && r > NO_RES && r < MAX_RES_ID && charge_status[r] == CHG_HELD) ->   /* MUTANT L */
                d_step { escrow--; balance[1 - b]++; charge_status[r] = CHG_REFUNDED; assert(LEDGER_OK) };'
    show "L: refund credits wrong buyer" mutL.pml
    check mutL.pml 1 safety S7 violated "L wrong-buyer refund"

    # M: end_mkt omits pay_resp drain handler (Hole 4)
    mutate 02_final.pml mutM.pml 1 \
        ':: atomic { pay_resp ? msg, b, r -> /* [M3] atomic */ if :: msg == charge_ok -> d_step { stale_refund_pending++ }; pay_req ! refund(b, r) :: msg == refund_ok -> HANDLE_REFUND_OK(r) :: else -> skip fi; msg = 0; b = 0; r = 0 /* [M3] clear dead locals */ }' \
        ':: false   /* MUTANT M: end_mkt pay_resp drain removed */'
    show "M: end_mkt omits pay_resp drain" mutM.pml
    check mutM.pml 1 liveness L4 violated "M terminal unread pay_resp"
fi

if [ "$WHAT" = all ] || [ "$WHAT" = witnesses ]; then
    echo
    echo "=== Part 2: witness claims on the unchanged 02_final.pml (each must be violated) ==="
    cp 02_final.pml witness.pml
    cat >> witness.pml <<'EOF'

/* [M3] witness claims: "X never happens". A violation proves X is reachable. */
ltl W1 { [] !(ticket_state == REFUNDED) }                   /* refund after non-delivery    */
ltl W2 { [] !(ticket_state == SETTLED && seller_bal == 1) } /* settlement with payout       */
ltl W3 { [] !(ticket_state == WITHDRAWN) }                  /* seller withdraws             */
ltl W4 { [] !(stale_refund_pending > 0) }                   /* a late charge is refunded    */
ltl W5 { [] !(ticket_state == RESERVED && current_res_id > 1 &&
              charge_status[current_res_id - 1] == CHG_HELD &&
              charge_payer[current_res_id - 1] == current_buyer) }
                    /* ABA: a buyer holds a new reservation while its previous charge is still held */
ltl W6 { [] !(escrow >= 2) }                                /* two charges held at once     */
ltl W7 { [] !(ever_paid && sale_res_id >= 3) }              /* a sale after three reservations */
EOF
    check witness.pml 2 safety W1 violated "W1 refund after non-delivery"
    check witness.pml 2 safety W2 violated "W2 settlement with payout"
    check witness.pml 2 safety W3 violated "W3 withdrawal"
    check witness.pml 2 safety W4 violated "W4 late charge refunded"
    check witness.pml 2 safety W5 violated "W5 ABA situation"
    check witness.pml 2 safety W6 violated "W6 two charges held"
    check witness.pml 2 safety W7 violated "W7 sale after 3 reservations"
fi

echo
echo "=== $ok OK, $bad UNEXPECTED ==="
[ "$bad" = 0 ]
