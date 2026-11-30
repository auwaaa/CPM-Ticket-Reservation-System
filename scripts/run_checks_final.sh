#!/usr/bin/env bash
# run_checks_final.sh - run SPIN checks on a model and log the results in a CSV file.
#
# Usage:  bash scripts/run_checks_final.sh <model.pml> [what]
#   what = all (default)  deadlock check, then S1..S7, then L1..L5
#          S1..S7 / L1..L5   only that claim
#          deadlock          only the deadlock check
#          scale             size measurements for several N and K, with memory and time limits
#
# Optional settings:  N=2 K=2 EXTRA="-DCOLLAPSE" NFAIR=3 METRICS_FILE=results/metrics.csv
#                     SCALE_CFGS="2,1 2,2" SCALE_TIMEOUT=900 SCALE_MEM_MB=6500
#
# Run it from the repo root. Nothing here stops on a failing check: read the ">>" lines.

# ---------- 1. Settings ----------
MODEL="$1"
WHAT="${2:-all}"
if [ -z "$MODEL" ] || [ ! -f "$MODEL" ]; then
    echo "Usage: bash $0 <model.pml> [all|deadlock|S1..S7|L1..L5|scale]"
    exit 1
fi

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
RESULTS="$ROOT/results"
CSV="${METRICS_FILE:-$RESULTS/metrics_simple.csv}"
BASE="$(basename "$MODEL" .pml)"

EXTRA="${EXTRA--DCOLLAPSE}"      # compression (use EXTRA="" for none)
NFAIR="${NFAIR:-3}"              # needed for liveness with 6 processes (use 4 for 03_two_listings with N>=3)
LIMIT=""                         # becomes "timeout <seconds>" in scale mode

DEFS=""
[ -n "${N:-}" ] && DEFS="$DEFS -DN=$N"
[ -n "${K:-}" ] && DEFS="$DEFS -DK=$K"

# ---------- 2. Output files ----------
mkdir -p "$RESULTS" || { echo "Cannot create $RESULTS (permission?)"; exit 1; }
if [ ! -f "$CSV" ]; then
    echo "timestamp,model,mode,ltl_property,errors,states_stored,transitions,memory_mb,elapsed_sec" > "$CSV" \
        || { echo "Cannot write $CSV (permission?)"; exit 1; }
fi

# delete the files spin and gcc create when the script ends
trap 'rm -f pan pan.c pan.h pan.b pan.m pan.p pan.t _spin_nvr.tmp "$BASE.pml.trail"' EXIT

# ---------- 3. Helpers ----------
# compile <gcc flags>: build the verifier (pan) from pan.c
compile() {
    gcc -O2 "$@" -o pan pan.c || { echo "gcc failed"; exit 1; }
}

# num <pattern>: last number found in the lines of $log that match the pattern
num() {
    grep -oE "$1" "$log" | tail -n1 | grep -oE '[0-9.]+(e[+-][0-9]+)?' | tail -n1
}

# run_check <mode> <name> [pan options]: run pan once, then log the numbers and keep a trail if it failed
run_check() {
    mode="$1"; name="$2"; shift 2
    log="$RESULTS/${BASE}_${name}.log"
    rm -f "$BASE.pml.trail"

    $LIMIT ./pan "$@" | tee "$log"          # show the full pan output and keep it

    errors=$(num 'errors: [0-9]+')
    if [ -n "$errors" ]; then               # pan finished
        states=$(num '[0-9.e+]+ states, stored')
        trans=$(num '[0-9.e+]+ transitions')
        mem=$(num '[0-9.]+[[:space:]]+total actual memory usage')
        secs=$(num 'elapsed time [0-9.]+ seconds')
    else                                    # pan was stopped (time or memory limit): use its last progress line
        errors="NA"
        states=$(num 'States= *[0-9.e+]+')
        trans=$(num 'Transitions= *[0-9.e+]+')
        mem=$(num 'Memory= *[0-9.]+')
        secs=$(num 't= *[0-9.]+')
    fi

    echo "$(date -u +%Y-%m-%dT%H:%M:%SZ),$BASE,$mode,$name,$errors,${states:-NA},${trans:-NA},${mem:-NA},${secs:-NA}" >> "$CSV"
    echo ">> $name: errors=$errors states=${states:-NA} memory_mb=${mem:-NA} seconds=${secs:-NA}"

    if [ -f "$BASE.pml.trail" ]; then       # a failed claim leaves a trail: keep it, never over trails/
        mkdir -p "$RESULTS/trails_new"
        mv "$BASE.pml.trail" "$RESULTS/trails_new/${BASE}_${name}.trail"
        echo ">> trail saved: results/trails_new/${BASE}_${name}.trail"
    fi
}

# ---------- 4. Scale mode ----------
if [ "$WHAT" = "scale" ]; then
    CONFIGS="${SCALE_CFGS:-2,1 2,2 3,1 4,1 3,2}"          # N,K pairs
    if [[ "$BASE" == 03_two_listings* ]]; then CONFIGS="${SCALE_CFGS:-2,1}"; fi

    LIMIT="timeout ${SCALE_TIMEOUT:-900}"                 # stop a run after this many seconds
    ulimit -v $(( ${SCALE_MEM_MB:-6500} * 1024 ))         # stop a run that needs more memory (MB)

    for cfg in $CONFIGS; do
        n="${cfg%,*}"
        k="${cfg#*,}"
        spin -a -DN="$n" -DK="$k" "$MODEL" || { echo "spin failed"; exit 1; }

        for tag in collapse noreduce bitstate; do
            if [ "$tag" = "collapse" ]; then flags="-DCOLLAPSE"; fi
            if [ "$tag" = "noreduce" ]; then flags="-DCOLLAPSE -DNOREDUCE"; fi   # partial-order reduction off
            if [ "$tag" = "bitstate" ]; then flags="-DBITSTATE"; fi              # not exhaustive
            echo "=== scale N=$n K=$k [$tag] ==="
            compile -DSAFETY -DNOCLAIM $flags
            run_check scale "N${n}_K${k}_${tag}"
        done
    done
    echo "=== Done. Results in $CSV ==="
    exit 0
fi

# ---------- 5. Decide what to run ----------
do_deadlock=0
safety=""
liveness=""
if   [ "$WHAT" = "all" ];      then do_deadlock=1; safety="S1 S2 S3 S4 S5 S6 S7"; liveness="L1 L2 L3 L4 L5"
elif [ "$WHAT" = "deadlock" ]; then do_deadlock=1
elif [[ "$WHAT" == S[1-7] ]];  then safety="$WHAT"
elif [[ "$WHAT" == L[1-5] ]];  then liveness="$WHAT"
else
    echo "Unknown option: $WHAT (use all, deadlock, S1..S7, L1..L5 or scale)"
    exit 1
fi

# ---------- 6. Run ----------
echo "=== [1/4] spin -a: $MODEL ==="
spin -a $DEFS "$MODEL" || { echo "spin failed"; exit 1; }

echo "=== [2/4] Deadlock check ==="
if [ $do_deadlock = 1 ]; then
    compile -DSAFETY -DNOCLAIM $EXTRA
    run_check deadlock deadlock
fi

echo "=== [3/4] Safety checks ==="
if [ -n "$safety" ]; then
    compile -DSAFETY $EXTRA
    for p in $safety; do
        run_check safety "$p" -N "$p"
    done
fi

echo "=== [4/4] Liveness checks (weak fairness) ==="
if [ -n "$liveness" ]; then
    compile -DNFAIR="$NFAIR" $EXTRA
    for p in $liveness; do
        run_check liveness "$p" -a -f -N "$p"
    done
fi

echo "=== Done. Results in $CSV ==="