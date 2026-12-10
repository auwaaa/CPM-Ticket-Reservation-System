#!/usr/bin/env bash
# run_checks_final.sh - run SPIN checks on a model and log the results in a CSV file.
#
# Usage:  bash scripts/run_checks_final.sh <model.pml> [what]
#   what = all (default)  deadlock check, then S1..S7, then L1..L5
#          safety / liveness  all claims of the selected kind
#          S1..S7 / L1..L5   only that claim
#          deadlock          only the deadlock check
#          scale             size measurements for several N and K, with memory and time limits
#
# Optional settings:  N=2 K=2 EXTRA="-DCOLLAPSE" NFAIR=3 RESULTS_DIR=results/m4-v3
#                     SPIN_EXTRA=-DSPLIT_PARTICIPANTS METRICS_FILE=results/m4-v3/metrics.csv
#                     SCALE_CFGS="2,1 2,2" SCALE_TIMEOUT=900 SCALE_MEM_MB=6500
#                     SCALE_VARIANTS="collapse noreduce nocompress bitstate"
#
# Run it from the repo root. The runner records counterexamples and keeps going.

# ---------- 1. Settings ----------
set -o pipefail
export LC_ALL=C
MODEL="${1:-}"
# A model-only command has no second argument, so it selects the full suite.
WHAT="${2:-all}"
if [ -z "$MODEL" ] || [ ! -f "$MODEL" ]; then
    echo "Usage: bash $0 <model.pml> [all|deadlock|safety|liveness|S1..S7|L1..L5|scale]"
    exit 1
fi

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
MODEL_DIR="$(cd "$(dirname "$MODEL")" && pwd)" || exit 1
MODEL="$(basename "$MODEL")"
RESULTS="${RESULTS_DIR:-$ROOT/results/m4-v3}"
[[ "$RESULTS" = /* ]] || RESULTS="$PWD/$RESULTS"
CSV="${METRICS_FILE:-$RESULTS/metrics.csv}"
[[ "$CSV" = /* ]] || CSV="$PWD/$CSV"
BASE="$(basename "$MODEL" .pml)"

EXTRA="${EXTRA--DCOLLAPSE}"      # compression (use EXTRA="" for none)
n="${N:-2}"
k="${K:-2}"
m=1
[[ "$BASE" == 03_two_listings ]] && m=2
default_nfair=3
[[ "$m" = 2 && "$n" =~ ^[34]$ ]] && default_nfair=4
NFAIR="${NFAIR:-$default_nfair}"
read -r -a extra_flags <<< "$EXTRA"
read -r -a spin_flags <<< "${SPIN_EXTRA:-}"
limit=()

# ---------- 2. Output files ----------
mkdir -p "$RESULTS" "$(dirname "$CSV")" || exit 1
header="timestamp,model,mode,ltl_property,errors,states_stored,transitions,memory_mb,elapsed_sec,N,K,M,build,status,depth,hash_factor,pan_exit,spin_extra,nfair,log"
if [ ! -f "$CSV" ]; then
    echo "$header" > "$CSV" \
        || { echo "Cannot write $CSV (permission?)"; exit 1; }
else
    IFS= read -r csv_header < "$CSV"
    # A Windows editor can save the same CSV header with a trailing CR.
    if [[ "${csv_header%$'\r'}" != "$header" ]]; then
        echo "CSV header differs. Choose a fresh METRICS_FILE." >&2
        exit 1
    fi
fi

# Keep generated verifiers and trails away from the repository root.
WORK="$(mktemp -d)" || exit 1
trap 'rm -rf -- "$WORK"' EXIT
cp "$MODEL_DIR"/*.pml "$WORK"/ && cd "$WORK" || exit 1

# ---------- 3. Helpers ----------
# compile <gcc flags>: build the verifier (pan) from pan.c
compile() {
    build="$*"
    gcc -O2 "$@" -o pan pan.c || { echo "gcc failed"; exit 1; }
}

generate() {
    # Model settings apply once to the generated pan.c used by all three builds.
    # For example, SPIN_EXTRA=-DSPLIT_PARTICIPANTS selects the split participants.
    spin -a "-DN=$n" "-DK=$k" "${spin_flags[@]}" "$MODEL" || exit 1
}

# Read the last number matching a SPIN summary or progress field.
log_number() {
    grep -oE "$2" "$1" | tail -n1 | grep -oE '[0-9.]+(e[+-][0-9]+)?' | tail -n1
}

# run_check <mode> <name> [pan options]: run pan once, then log the numbers and keep a trail if it failed
run_check() {
    local mode="$1" name="$2"
    shift 2
    local log key errors states trans mem secs depth hash status rc trail fairness=NA
    key="${BASE}_N${n}_K${k}_M${m}_${name}.${WORK##*/}"
    log="$RESULTS/$key.log"
    trail="$MODEL.trail"
    rm -f "$trail"

    "${limit[@]}" ./pan -m1000000 "$@" 2>&1 | tee "$log"
    local -a codes=("${PIPESTATUS[@]}")
    rc=${codes[0]}
    [[ "${codes[1]}" = 0 ]] || exit 1

    errors=$(log_number "$log" 'errors: [0-9]+')
    states=$(log_number "$log" '[0-9.e+-]+ states, stored')
    trans=$(log_number "$log" '[0-9.e+-]+ transitions')
    mem=$(log_number "$log" '[0-9.]+[[:space:]]+total actual memory usage')
    secs=$(log_number "$log" 'elapsed time [0-9.]+ seconds')
    depth=$(log_number "$log" 'depth reached [0-9]+')
    hash=$(log_number "$log" 'hash factor: *[0-9.e+-]+')

    # SPIN may exit successfully after hitting a search limit. Check its log too.
    status=incomplete
    if [[ "$errors" =~ ^[1-9][0-9]*$ && -s "$trail" ]]; then
        status=counterexample
    elif [[ "$errors" = 0 && "$rc" = 0 ]] &&
        ! grep -Eiq 'search not completed|max search depth too small|out of memory|cannot allocate|too many processes|VECTORSZ.*small' "$log"; then
        status=complete
        [[ " $build " != *" -DBITSTATE "* ]] || status=bitstate
    fi
    if [[ "$status" = incomplete ]]; then errors=NA; fi
    # A stopped search may have printed progress without a final summary.
    [[ -n "$states" ]] || states=$(log_number "$log" 'States= *[0-9.e+-]+')
    [[ -n "$trans" ]] || trans=$(log_number "$log" 'Transitions= *[0-9.e+-]+')
    [[ -n "$mem" ]] || mem=$(log_number "$log" 'Memory= *[0-9.]+')
    [[ -n "$secs" ]] || secs=$(log_number "$log" 't= *[0-9.]+')
    [[ -n "$depth" ]] || depth=$(log_number "$log" 'Depth= *[0-9]+')
    [[ "$mode" != liveness ]] || fairness="$NFAIR"

    local -a row=(
        "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$BASE" "$mode" "$name" "$errors"
        "${states:-NA}" "${trans:-NA}" "${mem:-NA}" "${secs:-NA}" "$n" "$k" "$m"
        "$build" "$status" "${depth:-NA}" "${hash:-NA}" "$rc"
        "${SPIN_EXTRA:-NA}" "$fairness" "$key.log"
    )
    (IFS=,; printf '%s\n' "${row[*]}") >> "$CSV" || exit 1
    echo ">> $name: $status errors=$errors states=${states:-NA} memory_mb=${mem:-NA} seconds=${secs:-NA}"

    if [ -f "$trail" ]; then
        mkdir -p "$RESULTS/trails_new" || exit 1
        mv "$trail" "$RESULTS/trails_new/$key.trail" || exit 1
        echo ">> trail saved: $RESULTS/trails_new/$key.trail"
    fi
}

# ---------- 4. Scale mode ----------
if [ "$WHAT" = "scale" ]; then
    CONFIGS="${SCALE_CFGS:-2,1 2,2 3,1 4,1 3,2}"          # N,K pairs
    if [[ "$BASE" == 03_two_listings* ]]; then CONFIGS="${SCALE_CFGS:-2,1}"; fi

    limit=(timeout "${SCALE_TIMEOUT:-900}")

    for cfg in $CONFIGS; do
        n="${cfg%,*}"
        k="${cfg#*,}"
        generate

        for tag in ${SCALE_VARIANTS:-collapse noreduce nocompress bitstate}; do
            case "$tag" in
                collapse) flags=(-DCOLLAPSE) ;;
                noreduce) flags=(-DCOLLAPSE -DNOREDUCE) ;;
                nocompress) flags=() ;;
                bitstate) flags=(-DBITSTATE) ;;
                *) echo "Unknown scale variant: $tag" >&2; exit 1 ;;
            esac
            echo "=== scale N=$n K=$k [$tag] ==="
            compile -DSAFETY -DNOCLAIM "-DMEMLIM=${SCALE_MEM_MB:-6500}" "${flags[@]}"
            run_check scale "N${n}_K${k}_${tag}"
        done
    done
    echo "=== Done. Results in $CSV ==="
    exit 0
fi

# ---------- 5. Decide what to run ----------
# Claim names determine which verifier build runs them.
safety_claims=(S1 S2 S3 S4 S5 S6 S7)
liveness_claims=(L1 L2 L3 L4 L5)
do_deadlock=0
safety=()
liveness=()
case "$WHAT" in
    all)
        do_deadlock=1
        safety=("${safety_claims[@]}")
        liveness=("${liveness_claims[@]}")
        ;;
    deadlock) do_deadlock=1 ;;
    safety) safety=("${safety_claims[@]}") ;;
    liveness) liveness=("${liveness_claims[@]}") ;;
    S[1-7]) safety=("$WHAT") ;;
    L[1-5]) liveness=("$WHAT") ;;
    *)
        echo "Unknown option: $WHAT (use all, deadlock, safety, liveness, S1..S7, L1..L5 or scale)"
        exit 1
        ;;
esac

# ---------- 6. Run ----------
echo "=== [1/4] spin -a: $MODEL ==="
generate

echo "=== [2/4] Deadlock check ==="
if [ $do_deadlock = 1 ]; then
    # Exclude the LTL claims so SPIN checks for invalid end states.
    compile -DSAFETY -DNOCLAIM "${extra_flags[@]}"
    run_check deadlock deadlock
fi

echo "=== [3/4] Safety checks ==="
if [ "${#safety[@]}" -gt 0 ]; then
    # Build the safety verifier once and select each named claim with pan -N.
    compile -DSAFETY "${extra_flags[@]}"
    for p in "${safety[@]}"; do
        run_check safety "$p" -N "$p"
    done
fi

echo "=== [4/4] Liveness checks (weak fairness) ==="
if [ "${#liveness[@]}" -gt 0 ]; then
    # Build the cycle-search verifier once with capacity for weak fairness.
    # At runtime, -a searches for acceptance cycles and -f enables weak fairness.
    compile -DNFAIR="$NFAIR" "${extra_flags[@]}"
    for p in "${liveness[@]}"; do
        run_check liveness "$p" -a -f -N "$p"
    done
fi

echo "=== Done. Results in $CSV ==="
