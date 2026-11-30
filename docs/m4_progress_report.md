# M4 Progress Report: SPIN Verification Pipeline

**Role:** M4 (SPIN verification, scalability, report)
**Project:** Ticket Reservation System in PROMELA and LTL (CPM Group 2)
**Setup used:** WSL Ubuntu, SPIN 6.5.2, gcc, a fresh clone of the repo
**Script used:** `scripts/run_checks_simple.sh` (the original repo script's layout, with deadlock and scale additions)
**Report version:** updated after the team's repo update (models refactored, new trails)

---

## 1. What M4 has to deliver

1. A script that runs all the SPIN checks automatically.
2. The saved counterexample trails (`trails/`).
3. A results file (`results/metrics.csv`) with states, transitions, memory and time.
4. A scalability study (more buyers, more retries, two listings, compression).
5. The Verification and Scalability sections of the report, plus slides.

---

## 2. Repo update review: what changed and what M4 must do

### 2.1 What changed in the update

| File | Change | Effect on M4 |
| :--- | :--- | :--- |
| `participants.pml` (new) | `Seller` and `Buyer` moved out of `01_naive.pml` and `02_final.pml` into one shared file, included with `#include "participants.pml"` | The script passes the model path to `spin -a`, which finds the include in the same folder. **No script change needed** |
| `defs.pml` | New shared helpers `REPLY_BUYER` and `HANDLE_REFUND_OK`. The unused ghost variable `delivery_timed_out` was **removed** | The model text changed, so **old results and old trails are out of date** |
| `01_naive.pml`, `02_final.pml` | Use the shared helpers and `participants.pml` | Same as above |
| `properties.pml` | No change | The 12 claims (S1–S7, L1–L5) are the same |
| `03_two_listings.pml` | Smaller channels, new helpers, build notes in the header (`spin -a -DK=1`). It sets `M=2` itself and stops with `#error` for any other `M` | The simple script never passes `-DM`, so this works as is |
| Four trail files | Same number of lines, different contents | They were regenerated for the new models. **Use these new trails with the new models only** |
| M1, M2, M3 documents | M2 now includes the two-listing results; M3 says `NFAIR=4` is needed for `N >= 3` on the two-listing model | Gives target numbers to reproduce (section 5.4) |

### 2.2 Changes M4 must make

| # | Change | Done when |
| :-: | :--- | :--- |
| C1 | Pull the update into the working clone | `ls models/` shows `participants.pml` |
| C2 | Put `run_checks_simple.sh` in `scripts/` | `bash -n` reports no errors |
| C3 | Use a clean `results/` folder (no results from the old models) | `results/` is empty before the baseline |
| C4 | Re-run the hardened baseline on the updated model | 13 results, all `errors=0` |
| C5 | Re-run the naive safety checks and replay the new trails | S1, S4, S5, S6, S7 fail, S2, S3 pass, replays end at 54, 44, 44, 38 |
| C6 | Run the scalability sweep | Rows for each configuration, or a clear `errors=NA` at the limit |
| C7 | Run the two-listing model with `K=1` | Matches M2's numbers |
| C8 | Check that the README mentions `participants.pml` and `03_two_listings.pml` | README file list updated |
| C9 | Commit the script, `metrics.csv` and replay logs on `feat/verification` | Pull request opened |

Detailed commands for each one are in section 6.

---

## 3. The script

### 3.1 Problems with the original script

The original repo script was written for an earlier model:

- It ran `./pan -E`, which **turns off deadlock (end-state) detection**.
- With no claim name it ran only the default claim (S1) for both safety and liveness, so S2 to S7 and L1 to L5 were never checked.
- Its liveness build lacked `-DNFAIR=3`. M3's report says `pan` aborts with "too many processes" without it.
- It had no deadlock stage and no scalability mode.
- It copied no trails, and its number patterns missed values like `4.7e+08`.

### 3.2 What `run_checks_simple.sh` does

It keeps the original layout (same header, variables, `cleanup`, `extract_and_log`, stage banners and CSV columns) and changes or adds the following.

| Usage | What runs |
| :--- | :--- |
| `<model.pml>` | Deadlock check, then S1 to S7, then L1 to L5 |
| `<model.pml> S3` (or any `S1`..`S7`) | Only that safety claim |
| `<model.pml> L3` (or any `L1`..`L5`) | Only that liveness claim |
| `<model.pml> deadlock` | Only the deadlock check |
| `<model.pml> scale` | Scalability sweep, with memory and time limits |

| Stage | Build flags | Pan options | Why |
| :--- | :--- | :--- | :--- |
| Deadlock (new) | `-DSAFETY -DNOCLAIM -DCOLLAPSE` | none | Any `ltl` block disables the deadlock check, so claims are left out |
| Safety | `-DSAFETY -DCOLLAPSE` | `-N S1` .. `-N S7` | One run per claim. `-E` removed |
| Liveness | `-DNFAIR=3 -DCOLLAPSE` | `-a -f -N L1` .. `-N L5` | Cycle search under weak fairness |

Settings you can change from the command line: `N`, `K` (passed to `spin -a` only), `EXTRA` (compile flags, default `-DCOLLAPSE`), `NFAIR`, `METRICS_FILE`, `SCALE_CFGS`, `SCALE_TIMEOUT`, `SCALE_MEM_MB`.

Extras added to the original:
- Trails of failed claims are moved to `results/trails_new/<model>_<claim>.trail`, so they never overwrite the committed `trails/`.
- After each claim a one-line summary is printed: `>> S1: errors=0 states=... memory_mb=... elapsed_sec=...`.
- `|| true` after `pan`, so one failing claim does not stop the run.
- Number patterns accept `4.7e+08` and whole-number seconds. If `pan` did not finish, the last progress figures are saved instead of `NA`.
- An unknown second argument prints an error.

**What the script does not do** (compared with a more elaborate version that was also written):
- It does not print PASS or FAIL. You judge each line yourself: `errors=0` is a pass, `errors=1` is a violation. Section 5 lists what to expect.
- It always exits 0 unless the script itself fails, so it cannot gate a merge on its own.
- There is no preflight check. If `spin` or `gcc` is missing, the first command fails with its own error.
- It works in the current folder (run it from the repo root) and cleans up its generated files.

### 3.3 Fixes made along the way

| Problem | Cause | Fix |
| :--- | :--- | :--- |
| `.sh` file opened VS Code instead of running | PowerShell does not run `.sh` files | Run it with `bash` |
| `no include path ... stdio.h` | The gcc in Git Bash could not find its headers | Use a shell where gcc works |
| `macro 'M'`, `macro 'N'` errors | `-DN/-DK/-DM` were passed to gcc | Pass them only to `spin -a` |
| `spin: command not found` in MSYS2 | MSYS2 does not see the Windows PATH | Add the SPIN folder to PATH |
| `wordsize (8 iso 4)` | Windows `spin.exe` and Windows gcc disagree on word size | **Switched to WSL** |
| `Permission denied` | File was not executable | `chmod +x` or run with `bash` |
| `mem=NA` in the CSV | An earlier pattern expected spaces, but `pan` uses a tab | Use `[[:space:]]` |
| S6 showed as unexpected on naive | S6 also fails there (same bug as S7) | Know that S6 is expected to fail |
| Naive run overwrote the committed trails | Failing trails were copied into `trails/` | New trails go to `results/trails_new/` |
| K=3 run filled all memory and swap | No limits on a `pan` run | `scale` mode caps each run (`SCALE_MEM_MB`, `SCALE_TIMEOUT`) |

---

## 4. How to read the output and the CSV

**On screen** (the full `pan` output is shown, followed by a summary line):
```text
>> S1: errors=1 states=254 memory_mb=181.601 elapsed_sec=0
>> trail saved: results/trails_new/01_naive_S1.trail
```
- `errors=0`: the property holds for every state searched.
- `errors=1` (or more): a violation was found, and a trail was saved.
- `errors=NA`: `pan` did not finish (a time or memory limit stopped it). The numbers are the last ones seen.

**CSV** (`results/metrics.csv`, original columns):

| Column | Meaning |
| :--- | :--- |
| `timestamp` | When the check finished (UTC) |
| `model` | Which model file |
| `mode` | `deadlock`, `safety`, `liveness` or `scale` |
| `ltl_property` | `none` for deadlock, `S1`..`S7`, `L1`..`L5`, or a scale label like `N3_K1_collapse` |
| `errors` | Errors found, or `NA` |
| `states_stored`, `transitions` | Size of the search |
| `memory_mb`, `elapsed_sec` | Cost of the search |

N and K appear only in the scale labels. Rows from normal runs use the defaults (N=2, K=2) unless you set them on the command line.

**Logs:** one per run in `results/`: `<model>_deadlock.log`, `<model>_S1.log` ..., `<model>_L1.log` ..., `<model>_scale_N<n>_K<k>_<variant>.log`.

---

## 5. Results

> **Important:** the tables in 5.1 and 5.2 were produced on the models **before** the repo update, by an earlier version of the script. They matched M3's report exactly. They must be re-run on the updated models (C4 and C5) and replaced if anything differs. Keep them as the reference for comparison.

### 5.1 Hardened model `02_final.pml` (N=2, K=2), pre-update run

All 13 checks gave `errors=0`.

| Check | States | Transitions | Memory (MB) | Time (s) |
| :--- | ---: | ---: | ---: | ---: |
| Deadlock | 12,427,383 | 49,461,822 | 822.6 | 29.3 |
| S1 | 12,427,383 | 49,466,898 | 917.4 | 30.6 |
| S2 | 12,427,383 | 49,466,898 | 917.4 | 30.2 |
| S3 | 15,285,736 | 73,420,034 | 1,048.3 | 42.4 |
| S4 | 12,427,383 | 49,466,898 | 917.4 | 31.8 |
| S5 | 12,427,383 | 49,466,898 | 917.4 | 30.4 |
| S6 | 12,427,383 | 49,466,898 | 917.4 | 30.5 |
| S7 | 12,427,383 | 49,466,898 | 917.4 | 30.8 |
| L1 | 15,885,039 | 91,482,730 | 1,214.9 | 57.5 |
| L2 | 14,673,769 | 84,110,705 | 1,150.2 | 52.8 |
| L3 | 22,656,135 | about 4.73e8 | 2,072.6 | 241 |
| L4 | 23,212,177 | about 4.02e8 | 2,102.3 | 213 |
| L5 | 14,081,221 | 70,422,981 | 1,118.5 | 45.4 |

Notes:
- The safety runs share one state space because a `[] P` claim does not branch. S3 is larger because its formula has a nested `[]`.
- `pan` prints only 8 digits, so very large transition counts are rounded.
- Memory for the safety runs is a bit higher than the deadlock run because the claim is included.

### 5.2 Naive model `01_naive.pml` (N=2, K=2), safety, pre-update run

`01_naive.pml` is the hardened model with five bugs put back in. It shares `defs.pml`, `participants.pml` and `properties.pml` with the hardened model, so the same claims judge both.

| Property | Expected | States explored |
| :--- | :---: | ---: |
| S1 | `errors=1` | 254 |
| S2 | `errors=0` | 38,546,531 |
| S3 | `errors=0` | 42,517,862 |
| S4 | `errors=1` | 50 |
| S5 | `errors=1` | 2,384 |
| S6 | `errors=1` (same bug as S7) | 60 |
| S7 | `errors=1` | 5,019 |

For failing runs, "states explored" is only what the search visited before it hit the error. It is not the size of the full state space.

Trail replays (pre-update) ended at S1 = 54, S4 = 44, S5 = 44, S7 = 38. This is M3's step count plus one for the final claim step. The new trails have the same line counts, so the same lengths are expected.

### 5.3 First scalability observation: K=3 does not fit

During an earlier scale run, `N=2, K=3` with `-DCOLLAPSE` was still searching when memory ran out.

| Observation | Value |
| :--- | :--- |
| States stored when stopped | about 1.35 × 10^8 and still growing |
| Memory | about 7.4 GB of 7.8 GB (swap full) |
| Depth | 293 |
| Time | about 508 s |
| Outcome | Stopped by hand. Not finished |

This is a verification boundary: **exhaustive search of N=2, K=3 does not fit in about 8 GB with compression.** The run was on the pre-update model. The current script caps each scale run (6,500 MB, 900 s), so such a case now ends by itself with `errors=NA`.

### 5.4 Two-listing results reported by M2 (targets to reproduce)

`03_two_listings.pml` with M=2, N=2, K=1:

| Check | Build | States | Memory | Time | Errors |
| :--- | :--- | ---: | ---: | ---: | :---: |
| Deadlock | `-DSAFETY -DNOCLAIM -DCOLLAPSE` | 11,580,794 | 795.2 MB | 41.2 s | 0 |
| Safety S1, S6, S7 | `-DSAFETY -DCOLLAPSE` | 11,580,794 | 795.2 MB | 43.6 to 50.1 s | 0 |
| Liveness L3 | `-DBITSTATE -DNFAIR=3` (not exhaustive) | 32,723,334 | 77.2 MB | 162 s | 0 |

---

## 6. Steps to run and check

Run everything in WSL from the **repo root** (the script creates its working files in the current folder and removes them afterwards). Use `bash scripts/run_checks_simple.sh ...` so the executable bit does not matter.

### Setup (C1, C2, C3)

```bash
cd <your-clone-folder>
git pull
ls models/                          # must list participants.pml
git status --short                  # should print nothing

cp /mnt/c/Users/<you>/Downloads/run_checks_simple.sh scripts/run_checks_simple.sh
dos2unix scripts/run_checks_simple.sh
bash -n scripts/run_checks_simple.sh && echo "syntax ok"
git config core.fileMode false

export METRICS_FILE=results/metrics.csv      # write to the deliverable file name (same columns as the original)
rm -f results/metrics.csv results/*.log      # clean results from earlier test runs
```
Smoke test (about 1 minute), writing to a throwaway CSV:
```bash
K=1 METRICS_FILE=/tmp/smoke.csv bash scripts/run_checks_simple.sh models/02_final.pml
```
Expected: 13 `>>` lines, all `errors=0` (deadlock states 164,029 for K=1).

### Baseline (C4, about 25 minutes)

```bash
tmux new -s baseline                         # detach: Ctrl+B then D; return: tmux attach -t baseline
bash scripts/run_checks_simple.sh models/02_final.pml 2>&1 | tee results/baseline_run.log
```
Expected: all 13 summary lines show `errors=0`. The counts should match section 5.1. If they differ slightly but all are `errors=0`, use the new numbers. Any `errors=1` means a real problem in the updated model, so stop and report it.

### Naive checks and trails (C5)

```bash
for p in S1 S2 S3 S4 S5 S6 S7; do bash scripts/run_checks_simple.sh models/01_naive.pml $p; done
git status trails/                           # must show no changes
for p in S1 S4 S5 S7; do
  spin -t -k trails/01_naive_$p.trail -p -g -l models/01_naive.pml > results/replay_$p.txt 2>&1
  echo "== $p"; tail -n 4 results/replay_$p.txt
done
grep -il "UNEXECUTABLE\|trail ends\|cannot find" results/replay_*.txt || echo "no replay errors"
```
Expected: S1, S4, S5, S6, S7 give `errors=1` with a "trail saved" line, S2 and S3 give `errors=0` (about 2 minutes each). Replays end at steps 54, 44, 44 and 38, then `no replay errors`.

Optional (naive deadlock and liveness, to check M3's claim that L2 to L4 fail there; this takes a long time): `bash scripts/run_checks_simple.sh models/01_naive.pml deadlock`, then `... L2`, `... L3`, `... L4`.

### Scalability (C6)

```bash
tmux new -s scale
bash scripts/run_checks_simple.sh models/02_final.pml scale 2>&1 | tee results/scale_run.log
watch -n 5 free -h                           # in a second terminal
```
- Default configurations (N K): `2 1`, `2 2`, `3 1`, `4 1`, `3 2`. Choose your own with `SCALE_CFGS="2 1;3 1"`.
- Per configuration: `collapse`, then `noreduce` and `nocompress` if `collapse` finished, then `bitstate` (not exhaustive).
- Each run is capped at 6,500 MB and 900 s (`SCALE_MEM_MB`, `SCALE_TIMEOUT`). A capped run shows `errors=NA` with the last states and memory seen. Report that as the verification boundary.
- Worst case total is about 2 hours. Stop with `pkill -x pan; pkill -f run_checks_simple.sh` if memory stays within 1 GB of the limit.
- Look at the results: `grep scale results/metrics.csv | cut -d, -f4-9 | column -s, -t`.

### Two listings (C7, always with `K=1`)

```bash
K=1 bash scripts/run_checks_simple.sh models/03_two_listings.pml deadlock
for p in S1 S6 S7; do K=1 bash scripts/run_checks_simple.sh models/03_two_listings.pml $p; done
K=1 EXTRA="-DBITSTATE" bash scripts/run_checks_simple.sh models/03_two_listings.pml L3
```
Expected (section 5.4): deadlock 11,580,794 states, about 795 MB; S1, S6, S7 the same state count; L3 about 32.7 million states and 77 MB (non-exhaustive). Rows for these runs show N and K as the defaults in the CSV, so note "M=2, K=1" in the report table. For `N >= 3` on this model set `NFAIR=4`.

### README and docs (C8)

```bash
grep -n "participants\|03_two" README.md docs/*.md | head
```
The README file list should also show `participants.pml` and `03_two_listings.pml`, and its liveness command should include `-DNFAIR=3`. Tell the team if it does not.

### Commit (C9)

```bash
git checkout -b feat/verification
git add scripts/run_checks_simple.sh results/metrics.csv results/replay_*.txt docs/m4_progress_report.md
git status --short                           # no logs, pan files or trails_new/ should appear
git commit -m "M4: run_checks_simple, metrics.csv, replay logs, M4 report"
git push -u origin feat/verification
```
Do not `git add results/` as a whole. Then open a pull request into `main`.

---

## 7. Are the log files needed?

- **Not required.** The plan asks for `metrics.csv`, the trails and the report. The logs are the raw `pan` output behind each CSV row.
- **Useful as evidence.** They hold details the CSV does not.
- **Suggestion:** keep them locally. Commit only the four trail replay logs (`results/replay_*.txt`). Do not paste logs into the report.

---

## 8. Notes for the final report

- State the tools: SPIN 6.5.2, gcc version, WSL2 and RAM, idle machine.
- State the builds: deadlock `-DSAFETY -DNOCLAIM`, safety `-DSAFETY`, liveness `-DNFAIR=3 -a -f`, all with `-DCOLLAPSE`.
- Why `-DNFAIR=3`: M3's report (section 8) says `pan -a -f` aborts with six processes without it.
- Say that the pre-update counts reproduced M3's results exactly, and say whether the post-update counts match.
- Explain that naive `errors=1` rows show states explored until the error.
- Trails only replay on the exact model text that made them. They must be regenerated if any of `01_naive.pml`, `defs.pml`, `participants.pml` or `properties.pml` change.
- Large transition counts are rounded by `pan` to 8 digits. BITSTATE results are not exhaustive.
- The script prints no pass/fail verdicts, so the report tables should state the rule used: `errors=0` means the property holds, and the naive model is expected to violate S1, S4, S5, S6, S7.

*(Space reserved: attach `metrics.csv` and the scalability table here once the runs are finished.)*

---

# Appendix A: The script from top to bottom

This appendix is written so each block can become one slide. Every block has a **Slide takeaway** line.

## A.1 The pipeline in one picture

```text
 model.pml  --(spin -a)-->  pan.c  --(gcc + flags)-->  pan  --(run one claim)-->  log + CSV row
 (N, K set here)           (verifier source)         (verifier program)          (+ trail if it fails)
```

The script repeats this for each group of checks: deadlock, safety, liveness.

## A.2 Quick reference: what each flag does

| Flag | Where | Meaning |
| :--- | :--- | :--- |
| `-DSAFETY` | gcc | Build only for safety checks (faster, no cycle search) |
| `-DNOCLAIM` | gcc | Leave out the LTL claims, so the deadlock check works |
| `-DNFAIR=3` | gcc | Room for weak fairness with 6 processes (4 for the two-listing model at N >= 3) |
| `-DCOLLAPSE` | gcc | Compress states to save memory |
| `-DBITSTATE` | gcc | Very compact storage, not exhaustive (can miss states) |
| `-DNOREDUCE` | gcc | Turn off partial-order reduction (to measure how much it helps) |
| `-N S1` | pan | Check only the claim named S1 |
| `-a -f` | pan | Search for acceptance cycles, under weak fairness (liveness) |

## A.3 The full script

```bash
#!/usr/bin/env bash
# run_checks_simple.sh - Run SPIN deadlock, safety and LTL liveness checks (and a scalability sweep) and log metrics.
# Usage: ./scripts/run_checks_simple.sh <model.pml> [ltl_property_name | deadlock | scale]
#   (no 2nd arg)      deadlock check, then S1..S7, then L1..L5
#   S1..S7 / L1..L5   only that claim
#   deadlock          only the deadlock check
#   scale             scalability sweep (N, K and compression variants) with memory/time limits
# Optional env: N=2 K=2 EXTRA="-DCOLLAPSE" NFAIR=3 SCALE_CFGS="2 1;2 2" SCALE_TIMEOUT=900 SCALE_MEM_MB=6500

set -euo pipefail

if [ $# -lt 1 ]; then
    echo "Usage: $0 <model.pml> [ltl_name | deadlock | scale]"
    exit 1
fi

MODEL_PATH="$1"
LTL_NAME="${2:-}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
RESULTS_DIR="$REPO_ROOT/results"
TRAILS_NEW="$RESULTS_DIR/trails_new"
# Own CSV file: its columns are the original ones, so it must not be mixed with the other script's metrics.csv
METRICS_FILE="${METRICS_FILE:-$RESULTS_DIR/metrics_simple.csv}"

if [ ! -f "$MODEL_PATH" ]; then
    echo "Error: Model file not found: $MODEL_PATH"
    exit 1
fi

mkdir -p "$RESULTS_DIR"
if [ ! -f "$METRICS_FILE" ]; then
    echo "timestamp,model,mode,ltl_property,errors,states_stored,transitions,memory_mb,elapsed_sec" > "$METRICS_FILE"
fi

MODEL_BASE="$(basename "$MODEL_PATH" .pml)"
TIMESTAMP="$(date -u +"%Y-%m-%dT%H:%M:%SZ")"

SAFETY_PROPS="S1 S2 S3 S4 S5 S6 S7"
LIVENESS_PROPS="L1 L2 L3 L4 L5"
EXTRA="${EXTRA--DCOLLAPSE}"          # compression on by default; EXTRA="" turns it off
NFAIR="${NFAIR:-3}"                  # 6 processes need NFAIR=3 for weak fairness (4 for 03_two_listings at N>=3)
SCALE_TIMEOUT="${SCALE_TIMEOUT:-900}"
SCALE_MEM_MB="${SCALE_MEM_MB:-6500}"
LIM_TIME=0; LIM_MEM=0                # 0 = no limit (only scale mode sets limits)
LAST_ERRORS="NA"

# N and K go to spin only (never to gcc: pan.c uses N and M as variable names)
SPIN_DEFS=()
[ -n "${N:-}" ] && SPIN_DEFS+=("-DN=$N")
[ -n "${K:-}" ] && SPIN_DEFS+=("-DK=$K")

cleanup() {
    rm -f pan pan.c pan.h pan.b pan.m pan.p pan.t _spin_nvr.tmp "$MODEL_BASE.pml.trail"
}
trap cleanup EXIT

extract_and_log() {
    local mode="$1"
    local ltl_prop="$2"
    local log_file="$3"

    local errors states transitions memory elapsed
    errors="$(grep -oE 'errors: [0-9]+' "$log_file" | awk '{print $2}' | tail -n1 || echo "NA")"
    states="$(grep -oE '[0-9.e+]+ states, stored' "$log_file" | awk '{print $1}' | tail -n1 || echo "NA")"
    transitions="$(grep -oE '[0-9.e+]+ transitions' "$log_file" | awk '{print $1}' | tail -n1 || echo "NA")"
    memory="$(grep -oE '[0-9.]+[[:space:]]+total actual memory usage' "$log_file" | awk '{print $1}' | tail -n1 || echo "NA")"
    elapsed="$(grep -oE 'elapsed time [0-9.]+ seconds' "$log_file" | awk '{print $3}' | tail -n1 || echo "NA")"

    # If pan did not finish (time or memory limit), keep the last progress figures instead
    if [ -z "$errors" ] || [ "$errors" = "NA" ]; then
        errors="NA"
        states="$(grep -oE 'States= *[0-9.e+]+' "$log_file" | awk '{print $NF}' | tail -n1 || echo "NA")"
        transitions="$(grep -oE 'Transitions= *[0-9.e+]+' "$log_file" | awk '{print $NF}' | tail -n1 || echo "NA")"
        memory="$(grep -oE 'Memory= *[0-9.]+' "$log_file" | awk '{print $NF}' | tail -n1 || echo "NA")"
        elapsed="$(grep -oE 't= *[0-9.]+' "$log_file" | awk '{print $NF}' | tail -n1 || echo "NA")"
    fi
    LAST_ERRORS="$errors"

    echo "$TIMESTAMP,$MODEL_BASE,$mode,$ltl_prop,$errors,${states:-NA},${transitions:-NA},${memory:-NA},${elapsed:-NA}" >> "$METRICS_FILE"
    echo ">> $ltl_prop: errors=$errors states=${states:-NA} memory_mb=${memory:-NA} elapsed_sec=${elapsed:-NA}"
}

# Keep the counterexample of a failed claim under results/trails_new/ (never over the committed trails/)
save_trail() {
    local prop="$1"
    if [ -f "$MODEL_BASE.pml.trail" ]; then
        mkdir -p "$TRAILS_NEW"
        mv "$MODEL_BASE.pml.trail" "$TRAILS_NEW/${MODEL_BASE}_${prop}.trail"
        echo ">> trail saved: $TRAILS_NEW/${MODEL_BASE}_${prop}.trail"
    fi
}

# run_claim <mode> <name> <log> [pan options...] - run ./pan once, log it, save its trail if it failed
run_claim() {
    local mode="$1" prop="$2" log_file="$3"
    shift 3
    rm -f "$MODEL_BASE.pml.trail"
    ( [ "$LIM_MEM" -gt 0 ] && ulimit -v $((LIM_MEM * 1024)); timeout "$LIM_TIME" ./pan "$@" ) | tee "$log_file" || true
    extract_and_log "$mode" "$prop" "$log_file"
    save_trail "$prop"
}

# ---------------------------------------------------------------- scalability sweep
if [ "$LTL_NAME" = "scale" ]; then
    DEFAULT_CFGS="2 1;2 2;3 1;4 1;3 2"          # "N K" pairs
    case "$MODEL_BASE" in 03_two_listings*) DEFAULT_CFGS="2 1";; esac
    IFS=';' read -ra CFGS <<< "${SCALE_CFGS:-$DEFAULT_CFGS}"

    # scale_run <n> <k> <tag> [gcc flags...]: deadlock check for one configuration and one flag variant
    scale_run() {
        local n="$1" k="$2" tag="$3"
        shift 3
        echo "=== scale N=$n K=$k [$tag] ==="
        spin -a -DN="$n" -DK="$k" "$MODEL_PATH"
        gcc -O2 -DSAFETY -DNOCLAIM "$@" -o pan pan.c
        LIM_MEM="$SCALE_MEM_MB"; LIM_TIME="$SCALE_TIMEOUT"
        run_claim "scale" "N${n}_K${k}_${tag}" "$RESULTS_DIR/${MODEL_BASE}_scale_N${n}_K${k}_${tag}.log"
        LIM_MEM=0; LIM_TIME=0
    }

    for cfg in "${CFGS[@]}"; do
        read -r n k <<< "$cfg"
        scale_run "$n" "$k" collapse -DCOLLAPSE
        if [ "$LAST_ERRORS" != "NA" ]; then      # finished: also measure the comparison variants
            scale_run "$n" "$k" noreduce -DCOLLAPSE -DNOREDUCE
            scale_run "$n" "$k" nocompress
        fi
        scale_run "$n" "$k" bitstate -DBITSTATE   # not exhaustive
    done

    echo "=== Done. Metrics appended to $METRICS_FILE ==="
    exit 0
fi

# ---------------------------------------------------------------- normal checks
RUN_DEADLOCK=0; RUN_SAFETY=""; RUN_LIVENESS=""
case "$LTL_NAME" in
    "")        RUN_DEADLOCK=1; RUN_SAFETY="$SAFETY_PROPS"; RUN_LIVENESS="$LIVENESS_PROPS" ;;
    deadlock)  RUN_DEADLOCK=1 ;;
    S[0-9]*)   RUN_SAFETY="$LTL_NAME" ;;
    L[0-9]*)   RUN_LIVENESS="$LTL_NAME" ;;
    *)         echo "Error: unknown second argument: $LTL_NAME (use S1..S7, L1..L5, deadlock or scale)"; exit 1 ;;
esac

echo "=== [1/4] Generating verifier with spin -a: $MODEL_PATH ==="
spin -a "${SPIN_DEFS[@]}" "$MODEL_PATH"

echo "=== [2/4] Deadlock check (-DSAFETY -DNOCLAIM) ==="
if [ "$RUN_DEADLOCK" = 1 ]; then
    gcc -O2 -DSAFETY -DNOCLAIM $EXTRA -o pan pan.c
    run_claim "deadlock" "none" "$RESULTS_DIR/${MODEL_BASE}_deadlock.log"
else
    echo "(skipped)"
fi

echo "=== [3/4] Safety check (-DSAFETY) ==="
if [ -n "$RUN_SAFETY" ]; then
    gcc -O2 -DSAFETY $EXTRA -o pan pan.c
    for prop in $RUN_SAFETY; do
        run_claim "safety" "$prop" "$RESULTS_DIR/${MODEL_BASE}_${prop}.log" -N "$prop"
    done
else
    echo "(skipped)"
fi

echo "=== [4/4] Liveness / acceptance-cycle check (-a -f) ==="
if [ -n "$RUN_LIVENESS" ]; then
    gcc -O2 -DNFAIR="$NFAIR" $EXTRA -o pan pan.c
    for prop in $RUN_LIVENESS; do
        run_claim "liveness" "$prop" "$RESULTS_DIR/${MODEL_BASE}_${prop}.log" -a -f -N "$prop"
    done
else
    echo "(skipped)"
fi

echo "=== Done. Metrics appended to $METRICS_FILE ==="
```

## A.4 Block-by-block explanation

### Block 1. Header and usage

**What it does:** Comments that say how to run the script. The second argument chooses what runs: nothing (everything), a claim name, `deadlock`, or `scale`. It also lists the settings you can change.

**Slide takeaway:** One command runs the whole verification, and a second word narrows it down.

### Block 2. Inputs and paths

- `set -euo pipefail` stops the script on errors, unset variables and failures inside pipes.
- Reads the model path (first argument) and the claim or mode (second argument), and checks the model file exists.
- Finds the repo root from the script's own location and sets the results folder.
- `METRICS_FILE` defaults to `results/metrics_simple.csv` and can be changed (the report uses `results/metrics.csv`).

**Slide takeaway:** Bad input fails early, and results always go to one known place.

### Block 3. CSV header

Writes the header on first use: `timestamp, model, mode, ltl_property, errors, states_stored, transitions, memory_mb, elapsed_sec`.

**Slide takeaway:** Every check adds one row to a single table.

### Block 4. Settings

- Claim lists: `S1` to `S7`, `L1` to `L5`.
- `EXTRA` defaults to `-DCOLLAPSE` (compression). `EXTRA=""` turns it off.
- `NFAIR` defaults to 3.
- `SCALE_TIMEOUT` and `SCALE_MEM_MB` default to 900 s and 6,500 MB, and are used in scale mode only (`LIM_TIME=0 LIM_MEM=0` means no limit elsewhere).
- `N` and `K`, when set on the command line, are collected into `SPIN_DEFS` and passed to `spin -a` only. Passing them to gcc would break the build, because `pan.c` uses `N` and `M` as variable names.

**Slide takeaway:** Sensible defaults, and the configuration is changed in one place.

### Block 5. `cleanup`

Runs when the script ends and deletes the generated files (`pan`, `pan.c`, `_spin_nvr.tmp`, a stray trail). That is why the script should be run from the repo root.

**Slide takeaway:** The repo is left clean after every run.

### Block 6. `extract_and_log`

- Reads `errors`, `states`, `transitions`, `memory` and `elapsed time` from the `pan` log.
- Patterns accept values like `4.7e+08` and whole-number seconds.
- If `pan` did not finish (no `errors:` line), it takes the last progress figures instead and records `errors=NA`.
- Appends one CSV row and prints a one-line summary starting with `>>`.
- Remembers the errors value in `LAST_ERRORS` (used by scale mode).

**Slide takeaway:** The CSV is filled by reading `pan`'s own report, so the numbers are exactly what SPIN printed.

### Block 7. `save_trail`

If a failed claim left a trail file, moves it to `results/trails_new/<model>_<claim>.trail`.

**Slide takeaway:** Each counterexample is kept, and the committed `trails/` folder is never overwritten.

### Block 8. `run_claim`

1. Deletes any old trail.
2. Runs `./pan` with the options given, optionally limited by `LIM_MEM` (virtual memory) and `LIM_TIME` (seconds), and shows the full output while saving it to a log.
3. Calls `extract_and_log` and `save_trail`.
4. `|| true` stops one failing claim from ending the whole run.

**Slide takeaway:** One function runs, measures, records and saves the counterexample for every kind of check.

### Block 9. Scale mode

Chosen with `scale` as the second argument.
- `scale_run n k tag flags`: builds the deadlock verifier for one (N, K) with the given flags, runs it under the memory and time caps, and logs it as `N<n>_K<k>_<tag>`.
- For each configuration (default `2 1; 2 2; 3 1; 4 1; 3 2`, or `2 1` for the two-listing model):
  1. `collapse` (`-DCOLLAPSE`).
  2. If that finished, `noreduce` (`-DCOLLAPSE -DNOREDUCE`, partial-order reduction off) and `nocompress` (no compression).
  3. `bitstate` (`-DBITSTATE`, not exhaustive).
- Only the deadlock check is run, because it explores the same state space as the safety claims, so it is a fair size measurement.
- A run that hits a limit is recorded with `errors=NA` and the last figures seen. That is the verification boundary.

**Slide takeaway:** One mode produces the whole growth and reduction table and stops safely at the memory boundary.

### Block 10. Choosing what to run

A `case` on the second argument sets three switches: run deadlock, which safety claims, which liveness claims. No argument means everything. `S1`..`S7` or `L1`..`L5` means one claim. `deadlock` means the deadlock check only. Anything else prints an error.

**Slide takeaway:** The same script serves a full run and a quick one-claim check.

### Block 11. The four stages

| Stage | What it does |
| :--- | :--- |
| `[1/4]` | `spin -a` turns the model into `pan.c` (with N and K if set) |
| `[2/4]` | Deadlock: `gcc -DSAFETY -DNOCLAIM`, one run |
| `[3/4]` | Safety: `gcc -DSAFETY`, one run per claim with `-N` |
| `[4/4]` | Liveness: `gcc -DNFAIR=...`, one run per claim with `-a -f -N` |

A stage that is not selected prints `(skipped)`. The model is generated once and compiled once per stage.

**Slide takeaway:** Three kinds of question need three kinds of build, so the script keeps them apart.

### Block 12. Done

Prints where the metrics went. There is no pass/fail summary: read the `>>` lines.

**Slide takeaway:** The script reports facts, and the report states the rule used to judge them.

## A.5 Known limits

- No automatic pass/fail verdict and no non-zero exit code on a violation.
- Large transition counts (above about 10^8) are rounded by `pan` to 8 digits.
- `BITSTATE` runs are not exhaustive.
- The memory cap limits virtual memory, so it can stop a run slightly earlier than real memory use would.
- Trails from this script are the first ones the search finds, not the shortest. For the shortest ones, build safety with `-DBFS`, as M3 did.
- The script was tested with stand-in programs for `spin`, `gcc` and `pan` to check its logic. Its first real runs are on the updated models.
- Normal runs use the default N=2, K=2 unless set on the command line, and the CSV does not record N and K for them.

## A.6 Slide outline suggestion

1. **Goal:** one command to verify the model.
2. **Pipeline:** model, `spin -a`, gcc, `pan`, log and CSV (picture in A.1).
3. **Three kinds of check:** deadlock, safety, liveness, and why separate builds (Block 11).
4. **What the original script missed:** only the default claim, `-E`, no `NFAIR` (section 3.1).
5. **What it records:** CSV columns (section 4).
6. **Safety nets:** clean-up, trails kept out of `trails/`, memory and time limits (Blocks 5, 7, 8, 9).
7. **Scalability mode:** configurations, flag comparison, boundary results (Block 9).
8. **Limits:** no verdicts, rounded counts, BITSTATE, trail length (A.5).
