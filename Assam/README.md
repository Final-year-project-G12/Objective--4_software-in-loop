# Objective 4: software-in-the-loop validation (Assam, common 100 L twin)

A MATLAB digital twin of the Assam PCM solar water heater (common 100 L tank, 2.0 m² flat-plate collector, 150 L/day, 10-node stratified tank, 306 to 330 capsules of n-Tricosane (C23), four climate regimes), driven hour by hour by the Objective 3 code path: weather → sensors → sensor monitor → 41-field observation → controller → collector-loop pump → O2 multinode tank with its in-kernel shield.

**Status: emulated validation only.** No physical rig. It shows the twin reproduces the Objective 3 simulator and how the arms behave on the same physics.

**Read this first:** Objective 3 **released B0 (always ENABLE) in all four regimes** (a valid negative result, L15). Arm 3 of the three-arm study is therefore **not a released controller**; it is the pre-registered R13 benchmark candidate `pooled_DQN_rall_s103_anen`, labelled "benchmark" everywhere. Scope and decisions: [`docs/OBJECTIVE4_ASSAM_SCOPE.md`](docs/OBJECTIVE4_ASSAM_SCOPE.md). Requirement checklist and problems found: [`reports/00_AUDIT_SUMMARY.md`](reports/00_AUDIT_SUMMARY.md).

## Headline results (2021, validation year, 1-hour steps)

| Regime | Arm | Delivered to 45 °C [kWh] | Window 18-09 h [kWh] | Shield hours | Hold at 45 °C, mean of 12 [h] | Hours over a hard limit |
|---|---|---|---|---|---|---|
| 0 | 1 plain tank + B0 | 1323.7 | 1098.1 | 112.7 | 50.0 | 0 |
| 0 | 2 PCM + B0 (released) | 1466.7 | 1232.2 | 820.9 | 60.1 | 0 |
| 0 | 3 PCM + DQN (benchmark) | 1465.3 | 1231.0 | 426.4 | 60.1 | 0 |
| 1 | 1 / 2 / 3 | 1285.4 / 1423.9 / 1423.1 | 1065.9 / 1195.2 / 1194.5 | 92.3 / 772.0 / 534.4 | 55.6 / 63.7 / 63.7 | 0 / 0 / 0 |
| 2 | 1 / 2 / 3 | 1389.0 / 1523.4 / 1522.2 | 1151.5 / 1276.0 / 1274.8 | 76.1 / 655.3 / 468.4 | 53.5 / 63.1 / 63.1 | 0 / 0 / 0 |
| 3 | 1 / 2 / 3 | 1297.1 / 1400.5 / 1399.3 | 1073.4 / 1167.3 / 1166.4 | 82.1 / 595.9 / 429.8 | 38.6 / 46.4 / 46.4 | 0 / 0 / 0 |

- **PCM gain:** the PCM tank delivers 103 to 143 kWh/yr more than the plain tank (about 8 to 11 %) and holds the 45 °C target 8 to 10 h longer. This is the contribution of O1 + O2.
- **Learned controller:** the DQN benchmark keeps 99.9 % of B0's delivery and cuts shield hours by 28 to 48 % (regime 0: 820.9 to 426.4 h, regime 3: 595.9 to 429.8 h), but does **not** change retention (identical hold times). That is the size of the effect O3 judged to be inside the repeatability band, which is why B0 stayed released.
- **Safety:** zero hours over a hard limit in every run: every full-year run, all 120 edge-case runs and all 480 sensor-fault runs.
- 2021 is an Objective 3 validation year (checkpoint selection used it): a fidelity check, not an unbiased performance figure.

## Folder layout

| Path | Purpose |
|---|---|
| `export_from_python.py` | Freezes plant parameters, weather, the supplied forecast block, DQN weights and a Python reference run (B0 and DQN) into `export_r<k>/`. Reads the Assam O3 tree beside this repository (`../../solar-pcm-control--Objective3/assam`, or `O3_ASSAM_ROOT`); modifies nothing there. |
| `export_campaign.py` | Builds the PCM-swap tanks through O2's own setup: O1 top-3 PCMs × flow ×0.7 / ×1.0 / ×1.3 and the water-only twin → `export_r<k>/campaign_cases.json`. |
| `export_r0` … `export_r3/` | One folder per regime: inputs for 2021 and 2024, validation reports, and every result table and figure. |
| `matlab/pcm_plant_hour.m` | One hour of the O2 multinode kernel, line-for-line port (frozen, never recalibrated). |
| `matlab/build_obs.m`, `dqn_policy.m`, `sensor_monitor.m`, `simulate_hours.m` | The 41-field observation, the DQN benchmark as a plain MLP, O3's `SensorMonitor` (fail-safe to B0), and the closed loop. |
| `matlab/validate_against_python.m` | Gate 1: open-loop, policy-only and closed-loop comparison with Python. Run first. |
| `matlab/three_arm.m`, `one_day_cycle.m`, `edge_cases.m`, `hold_test.m`, `run_checks.m`, `sensor_faults.m`, `pcm_swap_study.m`, `benchmark_amanowicz.m`, `make_day_video.m` | One script per deliverable. |
| `results_campaign/` | PCM-swap figures and ranking checks, Amanowicz benchmark. |
| `video/`, `pictures/` | One three-arm day video per regime and two stills. |
| `docs/OBJECTIVE4_ASSAM_SCOPE.md`, `reports/00_AUDIT_SUMMARY.md` | Scope, decisions, checklist, limitations. |

Shared helper: `../Common/make_plain.m` (plain-water tank of equal volume).

## How to run

```bash
# 1. export from Python (any Python with the Objective 3 dependencies; reads the Assam O3 tree)
python Assam/export_from_python.py --all          # 4 regimes x 2021 and 2024
python Assam/export_campaign.py --all             # PCM-swap tanks
```
```matlab
% 2. MATLAB (R2024a), from Assam/matlab
validate_against_python(0, 2021)   % gate 1; repeat for regimes 0-3 and years 2021, 2024   (~1.5 min each)
three_arm(0)                       % three-arm comparison, 2021                              (~1 min)
one_day_cycle(0)                   % one-day cycle plot
edge_cases(0)                      % 10 cases x 3 arms, 2024                                 (~1 min)
hold_test(0)                       % 12 start days x 3 arms, 72 h cap                        (~2 min)
run_checks(0)                      % restart, closure, exponential, zero input, sub-step     (~3 min)
sensor_faults(0)                   % 20-seed intervals, healthy / dead / stuck                (~1 min)
pcm_swap_study(0)                  % O1 top-3 x 3 flows, B0 and DQN                          (~5 min)
benchmark_amanowicz(0)             % Amanowicz & Turski 2025 benchmark                        (~10 s)
make_day_video(0)                  % three-arm day video                                     (~2 min)
```

## What has been verified

| Check | Result |
|---|---|
| Twin vs Python, 4 regimes × 2021 and 2024 | node temperatures within 5.0e-11 °C open-loop; **100.000 % identical actions** for B0 and the DQN, closed-loop and policy-only; observation within 6e-8 (float32 rounding); delivered energy, shield hours and bypass hours equal to Python |
| Restart correctness | exact: max ΔT = 0, Δh = 0, identical actions (state, previous action, kernel record and sensor-monitor memory carried) |
| Energy closure (4800 h, B0 and DQN) | residual about 3e-11 % of collector heat (limit 0.1 %) |
| Plain-tank cool-down | matches the implicit-Euler exponential to 1e-12 K (time constant 116 h, regime 0) |
| Zero input | drift 2.6e-13 °C |
| Sub-step gate, PCM tank | passes in every regime (largest change 0.0037 %, gate 0.05 %) |
| **Sub-step gate, plain tank** | **fails in every regime: 0.061 to 0.089 % against the 0.05 % gate.** Reported, not relaxed. The plain tank has no melting hours, so this is not the PCM-band effect; the cause is not identified. |

## Edge cases (regime 0, 2024, 7-day median window, event on days 2 to 4)

O3's M3 definitions: clear, no sun, rain/cloud, low temperature, heat wave, sensor noise, 24 h blackout, dead pyranometer, plus a stuck pyranometer. **Zero hours over a hard limit in all 30 runs of every regime.** `export_r<k>/edge_cases_2024.csv/.png`.

- In regime 0, delivered energy during the event is identical for B0 and the DQN benchmark in every case (for example heat wave 11.7 kWh, rain/cloud 7.5 kWh); only shield hours differ (heat wave 35.1 h for B0 against 22.4 h for the DQN).
- **A dead or stuck pyranometer is caught.** O3's monitor flags 20 h (dead) and 48 h (stuck) in the window and forces B0, so the DQN arm collapses onto B0. This differs from Rajasthan, where a dead sun sensor is not caught by the fail-safe.
- A forecast that misses the event is simulated by leaving the forecast columns unedited.

## Sensor-fault confidence intervals (20 seeds, regime 0, 2024 window)

| Fault | Controller | Delivered [kWh] | Shield hours | Fail-safe hours | Hard-limit hours (max of 20) |
|---|---|---|---|---|---|
| healthy | B0 | 30.70 | 38.64 | 0 | 0 |
| healthy | DQN | 30.67 | 30.15 ± 0.24 | 0 | 0 |
| dead | B0 / DQN | 30.70 / 30.70 | 38.64 / 38.64 | 70 | 0 |
| stuck | B0 / DQN | 30.70 / 30.70 | 38.64 / 38.64 | 166 | 0 |

The healthy DQN's only measurable noise sensitivity is in shield hours. Under either fault the monitor puts the benchmark back on B0.

## Hold test

`export_r<k>/hold_test_2021.csv`, `hold_test_thresholds_2021.csv`: 12 start days, 18:00 start, sun off, no draw, 72 h cap, thresholds 30 / 40 / 45 / 50 °C, each arm from its own state. Mean hold time at 45 °C: plain 50.0 / 55.6 / 53.5 / 38.6 h, PCM 60.1 / 63.7 / 63.1 / 46.4 h (regimes 0 to 3), identical for B0 and DQN. Many start days are censored at the cap (for example 9 of 12 in regime 0), so these means are lower bounds on the true hold time. Hold times are model values.

## PCM swap (O1 top-3 × flow, geometry fixed)

`export_r<k>/pcm_swap_study.csv`, `results_campaign/pcm_swap_study_r<k>.png`, `ranking_check_r<k>.csv`. In every regime the PCM O2 chose, **n-Tricosane (C23), O1 rank 3**, holds longest of the three in this twin in all four regimes and delivers the most energy in regimes 0 to 2 (regime 0: 1466.7 kWh and 60.1 h against 1463.1 kWh / 58.8 h for the O1 rank-1 PCM; in regime 3 the O1 rank-1 PCM delivers 1401.5 against 1400.5 kWh), but the spread is small (about 1 to 3 kWh/yr and about 1 h) and the twin's order disagrees with O1's (Spearman -1.0 to +1.0 over three items). Three items cannot support a ranking claim; this is a sensitivity check, not a re-ranking. The DQN rows are out of distribution (trained on n-Tricosane at the design flow only).

## Benchmark against Amanowicz & Turski 2025

`results_campaign/benchmark_amanowicz_summary.csv/.png`, `export_r0/amanowicz_benchmark.json`. Tank-level cool-down of a 9.6 L RT44HC tank over 7200 s with the frozen O2 capsule constants and no recalibration. With the mapping that keeps the PCM mass and surface-to-volume ratio of the real cuboid capsules ("sv"), the twin loses **25.2 K** (a-priori loss coefficient) or **26.6 K** (loss coefficient fitted on the water-only case) against the paper's **26 K**, RMSE 1.06 K and 1.41 K. The cruder sphere mappings are 8 and 6 K RMSE and under-predict the drop (20 to 25 K). The water-only case needs the fitted loss coefficient (12.96 K against 14 K; the a-priori value gives 7.5 K), so the tank's own loss is the weaker part of the comparison. Only the paper's printed linear fits were used, not digitised curves. This is the error bar on the hold times above.

## Videos

`video/o4_three_arm_r<k>_day<d>_2021.mp4` (regimes 0 to 3, two days each, schematic only): the plain tank, PCM + B0 and PCM + DQN side by side with the 10 node temperatures, capsule melt state, pump (drawn running only when the loop actually circulated and collected heat) and the commanded action. Stills in `pictures/`.

## Risks and limitations

- **Software only.** The same physics the controller was trained on; not a hardware or field trial.
- **The arm-3 controller is a benchmark, not a release.** Do not read arm-3 numbers as a deployed controller.
- **Single training seed** (103 of O3's five); the 20-seed result is robustness to sensor noise, not to training variance.
- **2021 was a checkpoint-selection year.**
- **Forecast fields are supplied.** They come from O3's analog-ensemble forecaster (L12) as exported inputs; the twin does not re-run it, and a live forecaster would see more error. The scheduled demand profile is perfect knowledge, as in training.
- **Pyranometer dependence of a learned policy** is removed by the fail-safe here, but only because O3's monitor catches the fault; a fault the monitor misses (for example a stuck value at night, or a dead sensor while clear-sky is below 300 W/m²) is not covered.
- **Hold times are model values** and the benchmark shows the capsule model's error is not small for the water-only case.
- **Edge-case windows** start each arm from its own state with the previous kernel record rebuilt from that state, so the first hour's PCM observation is approximate (O3's M3 starts both from the B0 state).
- **Plain-tank sub-step gate fails** (0.06 to 0.09 %, gate 0.05 %); cause not identified.
- No Simulink model, generated C code, 3-D or story videos (see the scope document).
