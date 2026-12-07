# M3 verification outputs

Raw SPIN outputs behind the atomicity cross-check and the non-vacuity evidence described in
[`docs/m3_ltl_and_counterexamples.md`](../../docs/m3_ltl_and_counterexamples.md) (§2.3, §3.4).
The main results of the final model are in [`../metrics_final.csv`](../metrics_final.csv).
All runs used SPIN 6.5.1 and GCC 15.1 with `-DCOLLAPSE` and N = 2.

| File | What it is | How to reproduce (from the repo root) |
| :--- | :--- | :--- |
| `evidence.txt` | 9 mutants (A–G and H2 with one fault each, H with two) and 7 witness claims, 19 checks, all as expected | `bash scripts/m3_evidence.sh` |
| `crosscheck_04_no_atomic_K1.csv`, `04_no_atomic_K1/*.log` | `04_no_atomic.pml` (no `atomic` blocks), K = 1: deadlock, S1–S7, L1–L5 | `K=1 METRICS_FILE=results/m3/crosscheck_04_no_atomic_K1.csv bash scripts/run_checks_final.sh models/04_no_atomic.pml` |
| `split_K2/*.log` | `02_final.pml -DSPLIT_PARTICIPANTS`, K = 2: deadlock, S1–S7, L1–L5 | `spin -a -DSPLIT_PARTICIPANTS models/02_final.pml`, then `gcc -DSAFETY [-DNOCLAIM] -DCOLLAPSE` or `gcc -DNFAIR=3 -DCOLLAPSE`, and `./pan -m1000000 -N Sx` or `./pan -m1000000 -a -f -N Lx` |

The `split_K2` logs were produced from a copy of the model that differs from the committed
files only in comments and in the name of the included participants file. The liveness runs
need about 2.5 GB of memory (L3, L4).
