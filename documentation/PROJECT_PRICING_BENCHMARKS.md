# Incremental project pricing benchmarks

Measured December 19, 2026 on Windows 11 x64 using Flutter's test runner and Dart 3.14.0. Timings cover pricing and file access where indicated. They exclude UI rendering. These are development measurements on synthetic jobs, so they should be compared on the same machine.

## Findings

Across all six fixtures, the paired median time for a single-room price edit fell by 43–64%. Building filter changes took 48–65% less time. The cache has a cost when every room changes. The median catalog change took up to 10.5% longer in the paired runs. Full refresh results varied across runs, so these measurements do not establish a reliable refresh speedup.

The [pricing service](../lib/services/project_room_pricing.dart) caches price results by room model. A new snapshot replaces the model after a disk reload or live edit. Tax, scoped purchases and optional items are checked for each room. Changes to the catalog, pricing tier, labor rates or base costs invalidate shared price inputs. The [room store](../lib/services/project_room_store.dart) queues background reads and loads only the flow, racks and cost data needed for pricing.

## Reproduce

Run from the repository root in PowerShell. The default uses a temporary local folder.

```powershell
flutter test --no-pub -r expanded tool/project_pricing_benchmark.dart
```

Set `PRICING_BENCH_DIR` to an existing writable scratch directory to include a second run. For example, use a private folder on a test share. The harness creates a unique subdirectory for each project and removes it on teardown. These measurements used a loopback SMB path to the local build directory. This exercises SMB file access on the same computer, without campus network latency.

Each room has the same 25 separately priced device models, with half of the rooms in each of two buildings. One room is open for editing. The harness checks totals after each operation. Pricing measurements use five warm-ups and 31 recorded iterations. Full refresh uses one warm-up and five recorded iterations. The first local case can include more Dart JIT activity. Small changes, especially for full refresh and catalog updates, can reflect background load.

## Paired pricing measurements

Each pair uses identical in-memory room snapshots and alternates which calculation runs first. The uncached path recomputes room prices. Both paths rebuild project totals, control checks, and the master parts list. Each pair checks the project total, room totals, and master line keys, quantities and amounts. File access, setting up edits, and assertions are outside the timer. Storage labels identify the fixture source.

A price edit changes one room. Filtering alternates the visible building. A catalog edit changes a model present in every room, forcing all prices to be recalculated. Negative reductions indicate more time spent.

| Source | Rooms | Operation | Uncached median (ms) | Cached median (ms) | Median reduction | Uncached p90 (ms) | Cached p90 (ms) |
|---|---:|---|---:|---:|---:|---:|---:|
| Local | 10 | Price edit | 1.61 | 0.92 | 42.8% | 1.83 | 4.08 |
| Local | 10 | Building filter | 0.80 | 0.41 | 49.0% | 2.21 | 0.53 |
| Local | 10 | Catalog change | 1.36 | 1.39 | -1.6% | 1.94 | 2.15 |
| Local | 50 | Price edit | 9.13 | 3.29 | 64.0% | 10.39 | 5.91 |
| Local | 50 | Building filter | 3.81 | 1.37 | 64.1% | 5.00 | 2.50 |
| Local | 50 | Catalog change | 6.89 | 6.96 | -0.9% | 8.84 | 8.52 |
| Local | 100 | Price edit | 14.90 | 5.73 | 61.5% | 17.19 | 10.12 |
| Local | 100 | Building filter | 10.54 | 4.90 | 53.6% | 13.34 | 7.47 |
| Local | 100 | Catalog change | 19.73 | 21.80 | -10.5% | 26.04 | 26.27 |
| SMB | 10 | Price edit | 1.32 | 0.68 | 48.9% | 2.27 | 1.20 |
| SMB | 10 | Building filter | 0.65 | 0.29 | 55.2% | 1.18 | 0.51 |
| SMB | 10 | Catalog change | 1.27 | 1.27 | -0.1% | 2.17 | 2.12 |
| SMB | 50 | Price edit | 6.82 | 2.58 | 62.1% | 8.94 | 3.94 |
| SMB | 50 | Building filter | 3.65 | 1.27 | 65.2% | 4.77 | 2.04 |
| SMB | 50 | Catalog change | 6.43 | 7.04 | -9.4% | 8.97 | 8.61 |
| SMB | 100 | Price edit | 17.59 | 9.05 | 48.6% | 24.50 | 12.14 |
| SMB | 100 | Building filter | 8.47 | 4.42 | 47.8% | 12.13 | 5.59 |
| SMB | 100 | Catalog change | 15.05 | 15.26 | -1.4% | 18.28 | 21.60 |

## End-to-end provider measurements

These operations start with a loaded project. The timer includes applying the change and getting the project estimate. Full refresh also includes checking timestamps and loading every closed room. The two final-code Phase 3 columns are separate runs of the same provider operations. The final run also performed the paired tests after each room count. The Phase 2 baseline was measured before the pricing and room store refactor. These runs were taken separately under variable system load, so the paired comparison above is better for isolating the effect of caching.

| Storage | Rooms | Operation | Phase 2 median (ms) | Phase 3 first median (ms) | Phase 3 repeat median (ms) |
|---|---:|---|---:|---:|---:|
| Local | 10 | Price edit | 6.48 | 4.33 | 2.24 |
| Local | 10 | Building filter | 2.94 | 1.76 | 0.68 |
| Local | 10 | Catalog change | 4.23 | 6.07 | 3.35 |
| Local | 10 | Full refresh | 61.47 | 74.81 | 60.16 |
| Local | 50 | Price edit | 12.30 | 8.87 | 6.02 |
| Local | 50 | Building filter | 5.46 | 4.27 | 2.27 |
| Local | 50 | Catalog change | 11.37 | 18.59 | 9.14 |
| Local | 50 | Full refresh | 253.88 | 301.81 | 199.55 |
| Local | 100 | Price edit | 25.34 | 12.52 | 8.09 |
| Local | 100 | Building filter | 11.25 | 5.80 | 3.24 |
| Local | 100 | Catalog change | 22.54 | 26.19 | 17.47 |
| Local | 100 | Full refresh | 464.55 | 507.56 | 368.51 |
| SMB | 10 | Price edit | 2.24 | 1.77 | 0.86 |
| SMB | 10 | Building filter | 0.96 | 0.63 | 0.29 |
| SMB | 10 | Catalog change | 2.06 | 3.15 | 1.64 |
| SMB | 10 | Full refresh | 66.87 | 81.69 | 49.73 |
| SMB | 50 | Price edit | 11.56 | 7.92 | 3.01 |
| SMB | 50 | Building filter | 5.82 | 3.02 | 1.33 |
| SMB | 50 | Catalog change | 10.89 | 14.03 | 8.35 |
| SMB | 50 | Full refresh | 337.56 | 388.01 | 234.22 |
| SMB | 100 | Price edit | 23.13 | 13.82 | 11.98 |
| SMB | 100 | Building filter | 11.58 | 5.68 | 5.26 |
| SMB | 100 | Catalog change | 20.42 | 25.81 | 23.80 |
| SMB | 100 | Full refresh | 572.91 | 710.61 | 465.33 |
