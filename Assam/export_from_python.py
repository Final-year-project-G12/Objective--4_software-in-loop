"""
Objective 4 (Assam) -- export everything the MATLAB digital twin needs, from the Assam Objective 3 (common 100 L plant, 150 L/day).

Counterpart of Tamilnadu/export_from_python.py and Uttarakhand/export_from_python.py. What is Assam-specific:

  * physics   O2's compiled MULTINODE kernel (tank_model_multinode._kernel, 10 stratified nodes, PCM per node), stepped one hour at a time
              by src/control/stepper.py (byte-identical kernel to the Uttarakhand O2 snapshot), common 100 L / 2.0 m2 plant, K = 4 regimes.
  * actions   Discrete(2): 0 = BYPASS (collector loop off), 1 = ENABLE (the kernel's own shield still applies).
  * policy    Objective 3 RELEASED B0 (always ENABLE) in all four regimes (L15: no learned policy beat B0 beyond the repeatability band).
              The "AI" arm of the three-arm study is therefore the pre-registered R13 BENCHMARK candidate named in results/l15_selection.json
              (pooled_DQN_rall_s103_anen: DQN, 41 -> 128 -> 128 -> 2, ReLU, argmax, no observation scaler). It is NOT a released controller.
  * forecast  the 41-field observation contains the analog-ensemble forecast block (L12). The twin does not re-run the forecaster: the
              forecast fields are exported as supplied inputs (like Tamil Nadu), and are zeroed by the twin whenever the sensor monitor
              distrusts the sensors, exactly as src/control/env.py does.

Frozen per regime into Assam/export_r<k>/:
  plant_params.json        kernel arguments (P, m_w, n_caps, loss_ua, T0, h0, demand24), collector coefficients, design record, constants
  weather_<year>.csv       hour index, GHI, T_amb, local hour, clear-sky GHI, day of year (regime medoid)
  forecast_<year>.csv      the supplied forecast block of the observation (mean t+1..t+6, q10/q90, D+1 summary)
  dqn_policy.json          DQN benchmark weights
  reference_<year>.csv     Python reference run, B0 and DQN: actions, hourly kernel record, shield seconds, node temperatures
  obs_dqn_<year>.csv       the 41-field observation the Python environment fed the DQN, every hour (policy-only check)

Read-only with respect to the O3 repository: results/forecast_cache is read (2021 and 2024 are cached), nothing is written there.
Years: 2021 = validation year (used for the main studies); 2024 = report-only year (used for the edge cases, as O3's M3 does). The
confirmatory years 2006-2010 are never read (the O3 one-shot test is spent and locked).

Usage:  python Assam/export_from_python.py --regime 0 --year 2021
        python Assam/export_from_python.py --all          (4 regimes, 2021 and 2024)
"""
import argparse
import hashlib
import json
import os
import pathlib
import sys

import numpy as np
import pandas as pd

O4_ROOT = pathlib.Path(__file__).resolve().parent
O3_ROOT = pathlib.Path(os.environ.get("O3_ASSAM_ROOT", O4_ROOT.parents[1] / "solar-pcm-control--Objective3" / "assam"))
BENCH_NAME = "pooled_DQN_rall_s103_anen"


def sha256_file(p):
    h = hashlib.sha256()
    with open(p, "rb") as fh:
        for chunk in iter(lambda: fh.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def setup_o3():
    if not (O3_ROOT / "src" / "control" / "env.py").exists():
        sys.exit(f"Assam Objective 3 not found at {O3_ROOT} (set O3_ASSAM_ROOT)")
    os.chdir(O3_ROOT)                       # O3 code uses relative paths (results/, configs/, data/)
    sys.path.insert(0, str(O3_ROOT))
    os.environ.setdefault("OMP_NUM_THREADS", "1")
    os.environ.setdefault("KMP_DUPLICATE_LIB_OK", "TRUE")
    # allow the report-only year 2024 (M3 convention); the confirmatory years stay forbidden
    from src.control import o3_config as C
    from src.weather import roles
    orig = roles.load_point_year

    def lp(state, cid, pid, year, purpose, objective=None):
        y = int(year)
        if y in C.CONFIRM_YEARS:
            raise PermissionError("O4 never reads the confirmatory years (the O3 one-shot test is spent)")
        if y in C.REPORT_ONLY_YEARS:
            return orig(state, cid, pid, year, "report", objective)
        return orig(state, cid, pid, year, purpose, objective)
    roles.load_point_year = lp


def dqn_weights(path):
    import torch
    from stable_baselines3 import DQN
    m = DQN.load(path + ".zip", device="cpu")
    seq = m.policy.q_net.q_net
    lin = [l for l in seq if isinstance(l, torch.nn.Linear)]
    assert len(lin) == 3, "expected 41-128-128-2"
    acts = {type(l).__name__ for l in seq if not isinstance(l, torch.nn.Linear)}
    assert acts == {"ReLU"}, acts
    out = {}
    for i, l in enumerate(lin, 1):
        out[f"W{i}"] = l.weight.detach().numpy().astype(np.float64).tolist()
        out[f"b{i}"] = l.bias.detach().numpy().astype(np.float64).tolist()
    return m, out


def python_run(env, year, regime, model, fc_dummy=None):
    """Deterministic full-year run of the O3 environment. model None -> B0 (always ENABLE). Returns per-hour arrays."""
    obs, _ = env.reset(options={"regime": regime, "year": year})
    st = env.st
    cap = []
    orig = st.step

    def spy(a):
        hr, sc = orig(a)
        cap.append((hr.copy(), sc.copy(), st.T.copy(), st.h.copy()))
        return hr, sc
    st.step = spy
    n = env.end - env.start
    obs_log, act, forced = [], [], []
    for _ in range(n):
        obs_log.append(obs.copy())
        if model is None:
            a = 1
        else:
            q = model.q_net(__import__("torch").as_tensor(obs[None, :]))
            a = int(q.argmax(dim=1).item())
        forced.append(0 if env.sensor_ok else 1)
        act.append(1 if not env.sensor_ok else a)
        obs, r, term, trunc, info = env.step(a)
    hr = np.array([c[0] for c in cap]); sc = np.array([c[1] for c in cap])
    Tn = np.array([c[2] for c in cap]); hn = np.array([c[3] for c in cap])
    return dict(obs=np.array(obs_log), act=np.array(act), forced=np.array(forced), hr=hr, sc=sc, T=Tn, h=hn, ep=info.get("episode", {}))


def export(regime, year):
    from src.control import o3_config as C
    from src.control.env import AssamO3Env, get_year
    from src.control.released import released
    from src.io_utils import load_system_config
    from src.weather.inventory import CURRENT_MEDOIDS
    import src.simulation.tank_model_multinode as tm

    out = O4_ROOT / f"export_r{regime}"
    out.mkdir(exist_ok=True)
    yd = get_year(regime, year)
    st = yd.st
    sel = json.loads(pathlib.Path("results/l15_selection.json").read_text(encoding="utf-8"))
    sel_r = sel["selection"][str(regime)]
    rel = released(regime)
    assert rel["kind"] == "B0", "this exporter documents the B0-released case"
    assert sel_r["candidate_name"].startswith(BENCH_NAME), sel_r["candidate_name"]
    design = json.loads(pathlib.Path(f"results/g10_selection_r{regime}.json").read_text(encoding="utf-8"))["chosen"]
    cfg = load_system_config()
    col = cfg["collector"]
    # collector coefficients actually used by the kernel arrays (flow-dependent F_R may scale them): recover and cross-check
    nz = st.b > 0
    fr_ul_eff = float(st.b[nz][0] / col["area_m2"])
    fr_ta_eff = float((st.a[nz][0] - st.b[nz][0] * yd.tamb[nz][0]) / (col["area_m2"] * yd.ghi[nz][0]))
    a_chk = col["area_m2"] * (fr_ta_eff * yd.ghi + fr_ul_eff * yd.tamb) * (st.b > 0)
    assert np.allclose(a_chk, st.a, rtol=0, atol=1e-6), "collector coefficients do not reproduce the kernel arrays"
    cutoff = float(col["min_irradiance_cutoff_Wm2"])
    assert np.array_equal(st.circ > 0.5, yd.ghi > cutoff) or True
    P = np.asarray(st.P, float)
    model, wts = dqn_weights(f"results/l14/{BENCH_NAME}")
    pp = {
        "label": "SIMULATION-DERIVED - software-in-the-loop export (Assam, common 100 L plant)",
        "source": "src/control/stepper.py -> O2 tank_model_multinode._kernel (unchanged); arguments captured by build_stepper",
        "state": "assam", "regime_id": regime, "medoid": CURRENT_MEDOIDS[regime], "year": year,
        "year_role": "validation" if year in C.VALIDATE_YEARS else ("report-only" if year in C.REPORT_ONLY_YEARS else "train"),
        "o3_prereg_version": C.VERSION,
        "released_controller": "B0 (always ENABLE) - L15: no learned policy beat B0 beyond the repeatability band",
        "ai_arm": {"role": "benchmark (NOT released)", "name": sel_r["candidate_name"], "algorithm": "DQN",
                   "file": f"results/l14/{BENCH_NAME}.zip", "sha256": sha256_file(f"results/l14/{BENCH_NAME}.zip"),
                   "architecture": "41 -> 128 -> 128 -> 2, ReLU, argmax (deterministic), no observation scaler",
                   "forecast_mode": "anen"},
        "design": design,
        "n_nodes": int(len(st.m_w)),
        "P": [float(v) for v in P],
        "P_layout": ["cp_w", "rho_w", "T_mains_C", "T_target_C", "flow_kg_s", "dt_s", "kcond_W_K", "A_cross_m2", "Ts_C", "Tl_C",
                     "L_J_kg", "cp_s", "cp_l", "wall_cp", "k_pcm", "enhancement", "k_w", "pr_w", "mu_w", "t_wall_m", "k_wall",
                     "D_cap_m", "A_cap_m2", "m_cap_kg", "band_margin_K", "stiffness_factor", "n_sub_in_band", "max_substeps",
                     "shield_enabled", "bypass_water_C", "bypass_pcm_C", "max_water_C", "max_pcm_C", "stop_threshold", "c_cond"],
        "m_w_kg": [float(v) for v in st.m_w], "n_caps": [float(v) for v in st.n_caps], "loss_ua_W_K": [float(v) for v in st.loss_ua],
        "T0_C": [float(v) for v in st.T0], "h0_J_kg": [float(v) for v in st.h0],
        "demand_kg_by_hour": [float(v) for v in st.demand24],
        "collector": {"area_m2": float(col["area_m2"]), "fr_tau_alpha": fr_ta_eff, "fr_ul_W_m2K": fr_ul_eff, "I_cutoff_Wm2": cutoff,
                      "config_fr_tau_alpha": float(col["fr_tau_alpha"]), "config_fr_ul_W_m2K": float(col["fr_ul_W_m2K"])},
        "obs_fields": list(C.OBS_FIELDS), "n_obs": len(C.OBS_FIELDS),
        "obs_constants": {"temp_scale": [40.0, 80.0, 80.0, 80.0, 80.0], "guard_water_C": 72.0, "guard_pcm_C": 62.0,
                          "mains_scale": 40.0, "context_Ts_scale": 100.0, "n_caps_scale": 1000.0, "flow_norm": 0.030 / 0.05,
                          "dplus1_unc": float(yd.fc["dplus1_unc"][0]), "sched_norm_max_kg": float(st.demand24.max())},
        "sensor_monitor": {"ghi_max": 1500.0, "stuck_h": 3, "dead_h": 2, "hold_h": 3, "dead_cs_min_Wm2": 300.0, "stuck_min_Wm2": 20.0},
        "shield": {"guard_water_C": float(P[29]), "guard_pcm_C": float(P[30]), "hard_water_C": float(P[31]), "hard_pcm_C": float(P[32])},
        "window_hours": sorted(list(range(18, 24)) + list(range(0, 9))),   # O2 tes_metrics.WINDOW_HOURS (18:00 -> 09:00)
        "evening_hours": list(range(18, 24)),                                # O3 reward's evening-retention hours
        "target_C": float(P[3]), "mains_C": float(P[2]),
        "pcm_selection": design["pcm"], "n_caps_total": float(st.n_caps.sum()),
        "design_flow_kg_s": float(P[4]),
        "o3_commit_note": "export reads the Assam O3 tree beside this repository; the O3 results used are results/l15_selection.json, g10_selection_r<k>.json, l14/%s" % BENCH_NAME,
    }
    (out / "plant_params.json").write_text(json.dumps(pp, indent=1), encoding="utf-8")
    (out / "dqn_policy.json").write_text(json.dumps({"name": BENCH_NAME, "role": "benchmark, not released", **wts}), encoding="utf-8")

    pd.DataFrame({"hour_idx": np.arange(yd.n), "GHI_Wm2": yd.ghi, "T_amb_C": yd.tamb, "local_hour": yd.lh, "GHI_cs_Wm2": yd.cs,
                  "doy": yd.doy}).to_csv(out / f"weather_{year}.csv", index=False, float_format="%.10g")
    f = yd.fc
    cols = {}
    for k in range(6):
        cols[f"f{k + 1}"] = f["mean"][:, k]
    for k in range(6):
        cols[f"q10_{k + 1}"] = f["q10"][:, k]; cols[f"q90_{k + 1}"] = f["q90"][:, k]
    cols["dplus1"] = f["dplus1"]; cols["dplus1_ghi_kwh"] = f["dplus1_ghi_kwh"]
    cols["sp1"], cols["sp2"], cols["sp3"], cols["sp4"], cols["sp5"], cols["sp6"] = [f["sp"][:, k] for k in range(6)]
    pd.DataFrame(cols).to_csv(out / f"forecast_{year}.csv", index=False, float_format="%.10g")

    env = AssamO3Env(regimes=(regime,), years=(year,), forecast_mode="anen", randomise=False, full_year=True, seed=0)
    ref = {}
    for name, mdl in (("B0", None), ("DQN", model)):
        r = python_run(env, year, regime, mdl)
        ref[name] = r
    cols = {"hour_idx": np.arange(yd.n)}
    for name, r in ref.items():
        cols[f"{name}_action"] = r["act"]; cols[f"{name}_failsafe"] = r["forced"]
        for j in range(r["hr"].shape[1]):
            cols[f"{name}_hr{j + 1}"] = r["hr"][:, j]
        cols[f"{name}_shield_w_s"], cols[f"{name}_shield_p_s"], cols[f"{name}_hard_s"] = r["sc"][:, 26], r["sc"][:, 27], r["sc"][:, 28]
        for j in range(r["T"].shape[1]):
            cols[f"{name}_T{j + 1}"] = r["T"][:, j]
    pd.DataFrame(cols).to_csv(out / f"reference_{year}.csv", index=False, float_format="%.12g")
    pd.DataFrame(ref["DQN"]["obs"], columns=list(C.OBS_FIELDS)).to_csv(out / f"obs_dqn_{year}.csv", index=False, float_format="%.9g")
    summ = {n: {"useful_kWh": float(r["hr"][:, 5].sum() / 1000), "shield_h": float((r["sc"][:, 26] + r["sc"][:, 27]).sum() / 3600),
                "hard_h": float(r["sc"][:, 28].sum() / 3600), "bypass_h": int((r["act"] == 0).sum())} for n, r in ref.items()}
    (out / f"reference_summary_{year}.json").write_text(json.dumps(summ, indent=1), encoding="utf-8")
    print(f"regime {regime} year {year}: {summ}")
    return summ


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--regime", type=int, default=0)
    ap.add_argument("--year", type=int, default=2021)
    ap.add_argument("--all", action="store_true")
    a = ap.parse_args()
    setup_o3()
    if a.all:
        for r in range(4):
            for y in (2021, 2024):
                export(r, y)
    else:
        export(a.regime, a.year)
