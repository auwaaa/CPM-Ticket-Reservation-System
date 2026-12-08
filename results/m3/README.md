# M3 verification outputs

Raw SPIN outputs behind the results, the atomicity cross-check and the non-vacuity evidence in
[`docs/m3_ltl_and_counterexamples.md`](../../docs/m3_ltl_and_counterexamples.md) (§2.3, §3.4, §6).
All files were produced on branch `feat/payment-ltl-v3` (models and properties as of commit
`38ad581`), with SPIN 6.5.1, GCC 15.1, `-DCOLLAPSE` and N = 2.

| File | What it is | How to reproduce (from the repo root) |
| :--- | :--- | :--- |
| `02_final_K2.csv` | `02_final.pml`, K = 2: deadlock, S1–S7, L1–L5 (13 / 13 pass) | `METRICS_FILE=results/m3/02_final_K2.csv bash scripts/run_checks_final.sh models/02_final.pml` |
| `evidence.txt` | 14 mutants (A–M and H2) and 7 witness claims: 25 checks, all as expected | `bash scripts/m3_evidence.sh` |
| `crosscheck_04_no_atomic_K1.csv`, `04_no_atomic_K1/*.log` | `04_no_atomic.pml` (no `atomic` blocks), K = 1: deadlock, S1–S7, L1–L5 | `K=1 METRICS_FILE=results/m3/crosscheck_04_no_atomic_K1.csv bash scripts/run_checks_final.sh models/04_no_atomic.pml` |
| `split_K2/*.log` | `02_final.pml -DSPLIT_PARTICIPANTS`, K = 2: deadlock, S1–S7, L1–L5 | `spin -a -DSPLIT_PARTICIPANTS models/02_final.pml`, then `gcc -DSAFETY [-DNOCLAIM] -DCOLLAPSE` or `gcc -DNFAIR=3 -DCOLLAPSE`, and `./pan -m1000000 -N Sx` or `./pan -m1000000 -a -f -N Lx` |

The K = 2 liveness runs need about 2–2.6 GB of memory (L3, L4).
