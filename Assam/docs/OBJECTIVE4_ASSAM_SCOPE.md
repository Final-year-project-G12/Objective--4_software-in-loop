# Objective 4: software-in-the-loop digital twin (Assam), scope and decisions

## Goal

Test, in simulation, what Objectives 1 to 3 produced for Assam. O1 picked the PCM, O2 optimised the tank design (common 100 L tank, 2.0 m² collector, 150 L/day, four climate regimes), and O3 asked whether a learned controller can beat the fixed always-charge rule B0. We check how much each stage contributes and how long the PCM tank holds heat. Emulated validation only, no physical rig.

## The one thing that is different from every other state

**Objective 3 released B0 (always ENABLE) in all four Assam regimes.** The pre-registered rule (L15) was not met: no learned policy beat B0 beyond the repeatability band with at least 95 % useful delivery and the hygiene guardrail. That is a valid negative result and it is kept as it stands.

So the "AI" arm of the three-arm study is **not a released controller**. It is the pre-registered R13 benchmark candidate named in `results/l15_selection.json`, `pooled_DQN_rall_s103_anen` (DQN, 41 → 128 → 128 → 2, ReLU, argmax), the same network O3's own MATLAB checkpoints M2 and M3 display as "benchmark". Every table, figure and sentence in this folder labels arm 3 that way. Arm 2 (PCM + B0) is what Objective 3 actually released.

## Why this twin follows Uttarakhand's structure, and where it follows Tamil Nadu

The request was to use Tamil Nadu as the main reference. The Tamil Nadu O4 twin is a single water node plus one PCM node with three actions (CHARGE, IDLE, BYPASS) and a SAC controller. Assam's Objective 3 is built differently, and a twin must replay the controller's own training code:

| | Tamil Nadu O4 | Assam O3 / this twin |
|---|---|---|
| Plant | single water node + PCM node | **10-node stratified tank**, PCM per node (O2 multinode kernel, stepped hourly) |
| Actions | CHARGE / IDLE / BYPASS | **ENABLE / BYPASS** (`Discrete(2)`, flow is a frozen design value) |
| Controller | SAC (released) | **B0 released**; DQN benchmark for arm 3 |
| Observation | 15 fields, frozen normaliser | **41 fields**, fixed physical scalings, includes an analog-ensemble forecast block |
| Fail-safe | BYPASS | **B0 (ENABLE)** under the in-kernel shield (O3 `SensorMonitor`) |
| Regimes | 0 (1 and 2 exported) | **4** (K = 4), all four run |

The Assam kernel is byte-identical to the Uttarakhand O2 snapshot (0 differing lines), so the MATLAB plant port (`pcm_plant_hour.m`) is Uttarakhand's, validated again here against Assam's own Python run. The deliverable list, report layout, hold-test definition, arm definitions and thresholds follow Tamil Nadu and the joint plan (`../../Tamilnadu/docs/plan_O4.md`). The shared three-arm helpers in `../../Common/` (`make_plain`) are reused.

## What we do (same items as Tamil Nadu)

1. **Export and validate the twin** against the Python simulator (open-loop, policy-only, closed-loop), full year, all four regimes, 2021 and 2024.
2. **Three-arm comparison**, full year 2021: plain tank + B0, PCM + B0, PCM + DQN benchmark.
3. **One-day cycle** plots with all three arms.
4. **Edge cases** with O3's own M3 definitions (2024, median 7-day window, event on days 2 to 4): clear, no sun, rain/cloud, low temperature, heat wave, sensor noise, sensor blackout, dead pyranometer, plus a stuck pyranometer.
5. **Checks**: restart correctness (difference must be 0), energy closure, plain-tank exponential cool-down, zero-input stability, sub-step independence.
6. **Hold test**: 12 start days at 18:00, 72 h cap, thresholds 30, 40, 45, 50 °C, all three arms.
7. **PCM swap**: Objective 1's top three PCMs of each cluster in the O2 geometry at flow ×0.7, ×1.0, ×1.3, built by O2's own setup.
8. **Benchmark** against Amanowicz and Turski 2025 (RT44HC cool-down); diagnose, do not recalibrate.
9. **Sensor-fault confidence intervals** (20 seeds): healthy, dead and stuck pyranometer, B0 against the DQN benchmark.
10. **Three-arm day video** per regime.

## Decisions made without asking (change them if you disagree)

- **Regimes:** all four, not only regime 0 (O3 is K = 4 and the cost is small).
- **Years:** 2021 (validation year) for the main studies, 2024 (report-only year) for the edge cases, as O3's M3 does. The confirmatory years 2006 to 2010 are never read (the O3 one-shot test is spent and locked).
- **Target:** 45 °C, Assam's primary service threshold. The 50 °C report is optional in the plan and appears only as a hold-test threshold.
- **Window:** O2's 18:00 to 09:00 (`tes_metrics.WINDOW_HOURS`).
- **No extra hard-limit latch** in the twin. O3 has none, and adding one would break the 100 % action match with Python.
- **Not done:** Simulink model and generated C code (Tamil Nadu dropped them for the retrained controller, and there is no released learned controller here), and the 3-D cutaway and "story" videos of Uttarakhand.

## Known limitations (stated in the report)

- Software only, no hardware validation.
- Single training seed (the benchmark is seed 103 of O3's five).
- 2021 is a validation year used for checkpoint selection, so arm-3 numbers are a fidelity check, not an unbiased performance figure.
- Forecast fields are supplied by the Python forecaster (analog ensemble, L12), not sensed or re-run in MATLAB.
- Next-hour demand and the scheduled draw profile are perfect knowledge, as in training.
- Hold times are model values; the Amanowicz benchmark gives the error bar.
- The DQN benchmark is out of distribution on every PCM except O2's and at every flow except the design flow.
- Edge-case windows start each arm from its own state with the previous kernel record rebuilt from that state, so the first hour's PCM observation is approximate (O3's M3 starts from the B0 state for both).
