# M4 verification on the current models

The v3 changes in `1c15f7e` strengthen authorization observers, ledger checks, and the L4/L5 completion conditions. Use the historical [M4 report](m4_progress_report.md) and the [v3 handoff](DIFF.md) for comparison. The checked-in `results/metrics_final.csv`, `results/m3/`, and `trails/` predate that change.

## 1. Set up a fresh run

Use WSL Ubuntu with SPIN, GCC, Bash, GNU coreutils, and Perl on PATH. Run from the repository root. Replace the RAM and runtime caps below to fit the WSL allocation. Run benchmarks serially on the same machine for comparable timings.

```bash
cd /mnt/c/WiSe_26/CE1/CPM-Ticket-Reservation-System
export RESULTS_DIR="results/m4-v3-$(date -u +%Y%m%dT%H%M%SZ)"
mkdir -p "$RESULTS_DIR"
set -o pipefail
{ git rev-parse HEAD; git status --short; spin -V; gcc --version; uname -a; free -h; } \
  | tee "$RESULTS_DIR/environment.txt"
bash -n scripts/run_checks_final.sh
run() { bash scripts/run_checks_final.sh "$@"; }
```

If PowerShell and WSL show different Git status output for the same checkout, use `git diff --ignore-cr-at-eol --stat` in WSL to check whether the differences are line endings. The repository uses LF for shell scripts.

Use `run_checks_final.sh` for this study. It builds in a temporary directory, records the configuration and build flags in each row, and saves the verifier log and any trail under the run directory. A full suite writes 13 rows. The runner continues through counterexamples and incomplete searches. Read the CSV status even when the script exits successfully.

## 2. Verify the baseline and cross-checks

```bash
N=2 K=1 run models/02_final.pml                 # smoke test
N=2 K=2 run models/02_final.pml                 # full one-listing baseline
N=2 K=1 run models/04_no_atomic.pml             # relaxed atomicity
```

The baseline uses compressed full-state search with partial-order reduction. The deadlock build disables claims with `-DNOCLAIM` so invalid end-state detection is active. Confirm the log says `invalid end states +`. Assertion failures can also appear in this run. The end-state check detects global blocking outside valid end states. FR-3's exact-one-reply obligation would require additional request/reply instrumentation to verify directly.

The safety build uses `-DSAFETY` and selects one named claim with `-N`. The liveness build uses `-DNFAIR=3` and `-a -f -N` for weakly fair acceptance-cycle search. The v3 handoff reports 164,029 deadlock states for the one-listing smoke test and 10,003,443 for the K=1 atomicity cross-check. The K=2 baseline allows the same buyer to reserve again under a new reservation ID, as required by the ABA scenario. Its post-hardening spot checks cover deadlock, S1, S2, S5, S7 and L5. Use the full fresh CSV to fill in the remaining claims and record fresh timings.

## 3. Reproduce the negative controls

```bash
N=2 K=2 run models/01_naive.pml safety          # comparable full-state safety build
N=2 K=2 run models/01_naive.pml L3              # acceptance-cycle contrast for §3.2
for p in S1 S4 S5 S6 S7; do
  N=2 K=2 EXTRA=-DBFS run models/01_naive.pml "$p"
done
```

Expect S1, S4, S5, S6 and S7 to produce safety counterexamples, and S2 and S3 to complete without an error. Use the BFS runs for shortest safety trails in the selected verifier build. Use the historical WSL toolchain (SPIN 6.5.2) for BFS if the local SPIN 6.5.3 generator emits the `g_store` compile error observed with GCC 15.2. DFS still provides replayable counterexamples for that setup. Use the CSV `log` field to find the matching trail basename. For example, replay S4 from the same model revision and matching parameter values.

```bash
mkdir -p "$RESULTS_DIR/logs/naive/replays"
for p in S1 S4 S5 S6 S7; do
  log=$(awk -F, -v claim="$p" '
    $2 != "01_naive" {next}
    $4 != claim {next}
    $10 != 2 {next}
    $11 != 2 {next}
    $13 !~ /-DBFS/ {next}
    $14 == "counterexample" {print $20}
  ' "$RESULTS_DIR/metrics.csv" | tail -n1)

  if [ -z "$log" ]; then
    printf '%s: no matching BFS counterexample found\n' "$p"
    continue
  fi

  basename="${log##*/}"
  spin -t -DN=2 -DK=2 \
    -k "$RESULTS_DIR/trails_new/${basename%.log}.trail" \
    -p -g -l models/01_naive.pml | tee "$RESULTS_DIR/logs/naive/replays/replay_${p}.txt"
done
```

Verify that each replay reaches the reported violation and review the last transitions. SPIN's normal `trail ends after ...` line may include a final claim step, so state which count you use. Acceptance-cycle trails have a prefix and a cycle.

## 4. Measure scalability

```bash
export SCALE_MEM_MB=6500 SCALE_TIMEOUT=900
SCALE_CFGS="2,1 2,2 3,1 4,1 3,2 2,3" run models/02_final.pml scale
```

The scale matrix uses claim-free deadlock searches on the one-listing model. Compare buyer growth at fixed K=1 and retry growth at fixed N=2. Compare `collapse` with `noreduce` to isolate partial-order reduction and with `nocompress` to isolate state compression. `SCALE_VARIANTS=collapse` runs only the baseline storage mode for a shorter first pass. `SCALE_TIMEOUT` applies to each scale search. `SCALE_MEM_MB` sets SPIN's allocator budget via `MEMLIM`. Allow headroom for the verifier process and OS. A scale result covers the deadlock search only.

### Targeted reruns with a 12 GB WSL cap

The first sweep stopped at the 6,500 MB memory cap for the cases below. After restarting WSL, return to the repository root and check `free -h`. For a 10,000 MB SPIN budget, start with at least 11 GiB available in Kali and enough free RAM on the Windows host. Run the searches serially.

```bash
export RESULTS_DIR=results/m4-v3-20261209T155848Z
run() { bash scripts/run_checks_final.sh "$@"; }

# Closest to completion in the first sweep.
SCALE_CFGS="3,1" SCALE_VARIANTS=nocompress \
  SCALE_MEM_MB=7500 SCALE_TIMEOUT=900 run models/02_final.pml scale

# Retry the three memory-capped compressed searches.
SCALE_CFGS="4,1 3,2 2,3" SCALE_VARIANTS=collapse \
  SCALE_MEM_MB=10000 SCALE_TIMEOUT=1800 run models/02_final.pml scale
```

If you need updated results for the other full-state variants, retry only the cases that were capped in the first sweep.

```bash
SCALE_CFGS="4,1 3,2 2,3" SCALE_VARIANTS="noreduce nocompress" \
  SCALE_MEM_MB=10000 SCALE_TIMEOUT=1800 run models/02_final.pml scale
```

The runner appends new CSV rows and gives each run its own log. Keep both attempts so you can report the boundary at each budget. If SPIN hits the new memory cap, record the partial state count and stop reason. If `pan_exit=124`, record that the configured timeout expired.

## 5. Extract the report metrics

For submission, use `metrics_submission.csv` in the timestamped results folder. Its `log` column gives paths relative to that folder. Preserve the `logs/` subfolders and include the naive trails in `trails_new/` and replays in `logs/naive/replays/`. The separate `archive/` folder holds evidence outside the submission CSV.

| CSV field | What to use in the report |
|---|---|
| `N,K,M,build,nfair` | Configuration, compression and reduction flags, and fairness capacity. |
| `status,errors` | `complete` plus zero errors supports a completed exhaustive result for that check. `counterexample` identifies a saved failing execution. `incomplete` with `NA` requires the stop reason from the log. `bitstate` with zero errors means the sampled search found no violation. |
| `states_stored,transitions` | Model/search size for completed runs. Use partial counts only as progress or states visited before a counterexample. Preserve rounded scientific notation from SPIN. |
| `memory_mb,elapsed_sec` | SPIN's total actual memory and verifier-reported time. Keep the same hash and depth limits across comparisons. Report `NA` if the tool emitted no metric. |
| `depth,hash_factor,pan_exit,log` | Search depth, BITSTATE diagnostic, exit code and source log. Hash factor is a coverage indicator. Check the log for max-depth, memory-limit and timeout failures before reporting a verdict. |

Use one row per claim for §3.3 or group safety claims only when the reported values support grouping. For §3.4 use one comparable deadlock row per configuration and storage variant, show the first capped point under the measured budget, and label BITSTATE rows separately. Earlier `N=2,K=3` progress figures in the M4 report describe an interrupted historical run. They are useful as context until the capped sweep is complete.

Before submission, reconcile the Introduction and §§2, 3.2, 3.5, 4.3 and 4.4 with the new CSV and replays, particularly the full K=2 claims, atomicity table, and shortest trail lengths.

## 6. Run SPIN directly

Run this block from the repository root in WSL Bash. It builds the three verifiers explicitly and saves one log per check. Start with `k=1` for a smoke test or use `k=2` for the report baseline.

```bash
(
  set -e
  set -o pipefail
  n=2
  k=2
  out="$(mktemp -d "$PWD/results/manual-N${n}-K${k}.XXXXXX")"
  work="$(mktemp -d)"
  trap 'rm -rf -- "$work"' EXIT
  cp models/*.pml "$work/"
  cd "$work"
  spin -a "-DN=$n" "-DK=$k" 02_final.pml

  # Deadlock and assertions. Leave out the LTL claims.
  gcc -O2 -DSAFETY -DNOCLAIM -DCOLLAPSE -o pan pan.c
  ./pan -m1000000 | tee "$out/deadlock.log"

  # Safety. Select one named claim per run.
  gcc -O2 -DSAFETY -DCOLLAPSE -o pan pan.c
  for claim in S1 S2 S3 S4 S5 S6 S7; do
    ./pan -m1000000 -N "$claim" | tee "$out/$claim.log"
  done

  # Liveness. Search for acceptance cycles under weak process fairness.
  gcc -O2 -DNFAIR=3 -DCOLLAPSE -o pan pan.c
  for claim in L1 L2 L3 L4 L5; do
    ./pan -m1000000 -a -f -N "$claim" | tee "$out/$claim.log"
  done
  printf 'Saved logs: %s\n' "$out"
)
```

The manual block writes logs. Record the results in your own CSV or table. For scalability, generate `pan.c` for each N,K pair, keep the claim-free deadlock build, add `-DMEMLIM=6500` to GCC, and run `timeout 900 ./pan -m1000000`. Use `-DCOLLAPSE` for compressed search, add `-DNOREDUCE` to disable reduction, or remove `-DCOLLAPSE` for the uncompressed comparison. For sampled search, replace `-DCOLLAPSE` with `-DBITSTATE`.

For the atomicity cross-check, use `04_no_atomic.pml` at K=1. To produce a shortest naive S4 counterexample, generate from `01_naive.pml` at K=2, compile with `gcc -O2 -DSAFETY -DBFS -o pan pan.c`, then run `./pan -N S4`. Copy `01_naive.pml.trail` to the results directory before leaving the temporary workspace.
