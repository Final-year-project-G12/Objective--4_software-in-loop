# Objective 4, Assam: audit summary

Emulated validation only. Numbers are in `../README.md`; every table and figure is in `../export_r<k>/` and `../results_campaign/`.

## Requirement checklist (same items as Tamil Nadu)

| # | Item | Status | Where |
|---|---|---|---|
| 1 | Re-export and validate the twin against Python (4 regimes, 2021 and 2024) | **done, passes** (5e-11 °C, 100.000 % identical actions) | `export_r<k>/validation_report_<year>.json` |
| 2 | Three-arm comparison (plain, PCM + B0, PCM + DQN benchmark) | done, 4 regimes | `three_arm_2021.csv/.json/.png` |
| 3 | One-day cycle plots | done, 4 regimes | `one_day_cycle_2021.csv/.png` |
| 4 | Edge cases (O3 M3 definitions) + dead and stuck pyranometer, three arms | done, 4 regimes, 0 hard-limit hours | `edge_cases_2024.csv/.png` |
| 5 | Checks: restart, energy closure, exponential, zero input, sub-step | done; **plain-tank sub-step gate fails** | `checks_report.json` |
| 6 | Hold test (12 start days, 72 h cap, 30/40/45/50 °C, three arms) | done, 4 regimes | `hold_test_2021.csv`, `hold_test_thresholds_2021.csv` |
| 7 | PCM swap (O1 top-3 × flow ×0.7/1.0/1.3) | done, 4 regimes | `pcm_swap_study.csv`, `results_campaign/` |
| 8 | Benchmark against Amanowicz & Turski 2025 | done (regime 0; plant-independent test) | `results_campaign/benchmark_amanowicz_*` |
| 9 | Sensor-fault 20-seed intervals | done, 4 regimes | `sensor_fault_20seed_ci_2024.csv` |
| 10 | Video and README | done: one video per regime, this README | `video/`, `pictures/` |
| - | Simulink model, generated C code | **not done**, by decision (no released learned controller) | scope document |
| - | 3-D cutaway and story videos (Uttarakhand-style) | **not done** | scope document |

## Problems found and how they were handled

1. **Objective 3 released B0, not a learned controller.** Arm 3 is the benchmark candidate and is labelled so everywhere.
2. **Plain-tank sub-step gate fails** (0.061 to 0.089 % against 0.05 %) in all four regimes; the PCM-tank gate passes. Reported, not relaxed; cause not identified.
3. **The plant hash of a copied Assam tree changes with line endings.** O3's plant lock and pre-registration hash raw file bytes; a git checkout that normalises line endings breaks them. The Assam folders in the O2 and O3 repositories are stored byte-exact (`-text` in `.gitattributes`). The twin's export reads the O3 tree beside this repository, which must keep its original bytes.
4. **Twin vs Python needs the forecast block as an input.** The 41-field observation includes the analog-ensemble forecast; it is exported, not recomputed.
5. **O2 chose n-Tricosane (O1 rank 3) in every regime.** The twin does not reproduce O1's order of the top three on delivery or hold time; the spread is small and three items cannot support a ranking claim.
6. **Amanowicz benchmark:** the matched-capsule mapping reproduces the paper's 26 K drop to 2 to 3 % with frozen constants, but the water-only case needs the fitted loss coefficient (12.96 K against 14 K; a-priori 7.5 K).

## Differences from the other states

- Compared with Tamil Nadu: 10-node tank instead of one water node, ENABLE/BYPASS instead of three actions, B0 released instead of SAC, four regimes instead of one primary regime.
- Compared with Uttarakhand: same plant structure and action set, but a DQN benchmark instead of a released PPO, a 41-field observation with a supplied forecast block, and fail-safe handled by O3's `SensorMonitor` with no extra hard-limit latch.
