"""
Objective 4 (Assam) -- export the tanks of the PCM-swap / flow study (plan item 7) for every regime.

Counterpart of Uttarakhand/export_campaign.py. Every tank is built by Objective 2's OWN setup path (src/simulation/run_case on the
regime's validation-year weather, kernel arguments captured exactly as src/control/stepper.py::build_stepper does), so nothing about
capsule mass, wall heat capacity, node layout, displaced water or flow is re-derived here:

  water_only         O2's water-only twin of the chosen design at the same flow (no capsules; the volume they took is water)
  <pcm>_f<mult>      the chosen geometry (capsule count, size, arrangement, fraction) with each of Objective 1's top-3 PCMs of the
                     cluster (consensus rank), at flow x0.7, x1.0 and x1.3; <O2 pcm>_f1.0 is exactly the twin's own plant

Output: Assam/export_r<k>/campaign_cases.json. Read-only with respect to the O3 repository.
Usage:  python Assam/export_campaign.py --all
"""
import argparse
import json
import os
import pathlib
import sys

import numpy as np
import pandas as pd

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import export_from_python as X                                      # noqa: E402

FLOWS = (0.7, 1.0, 1.3)
YEAR = 2021


def capture(regime, pcm, flow_mult):
    import src.simulation.tank_model_multinode as tm
    from src.design.space import geometry_bounds, to_design
    from src.simulation.run_case import run_case
    from src.weather import roles
    from src.weather.inventory import CURRENT_MEDOIDS
    from src.io_utils import load_system_config
    ch = json.loads(pathlib.Path(f"results/g10_selection_r{regime}.json").read_text(encoding="utf-8"))["chosen"]
    w = roles.load_point_year("assam", regime, CURRENT_MEDOIDS[regime], YEAR, purpose="select")
    flow = ch["flow"] * flow_mult
    dv = to_design(ch["R_in_m"], ch["fraction"], flow, ch["arrangement"])
    orig, cap = tm._kernel, {}

    def spy(*a):
        r = orig(*a)
        if len(a[1]) > 1000:
            cap["a"] = a
        return r
    tm._kernel = spy
    try:
        r = run_case("assam", regime, pcm, dv, design_bounds=geometry_bounds(), weather=w, tank_model="multinode", n_nodes=10,
                     stack_anchor="center", compute_tes_metrics=False)
    finally:
        tm._kernel = orig
    if not r["valid"]:
        return {"valid": False, "reason": str(r.get("reason")), "flow_kg_s": flow, "flow_mult": flow_mult, "pcm": pcm}
    (_g, tamb, hod, a, b, circ, demand24, m_w, n_caps, loss_ua, P, T0, h0, _u) = cap["a"]
    col = load_system_config()["collector"]
    nz = b > 0
    fr_ul = float(b[nz][0] / col["area_m2"])
    ghi = w["GHI_Wm2"].to_numpy(float)
    fr_ta = float((a[nz][0] - b[nz][0] * tamb[nz][0]) / (col["area_m2"] * ghi[nz][0]))
    return {"valid": True, "pcm": pcm, "flow_mult": flow_mult, "flow_kg_s": float(flow), "water_only": pcm is None,
            "P": [float(v) for v in P], "m_w_kg": [float(v) for v in m_w], "n_caps": [float(v) for v in n_caps],
            "loss_ua_W_K": [float(v) for v in loss_ua], "T0_C": [float(v) for v in T0], "h0_J_kg": [float(v) for v in h0],
            "demand_kg_by_hour": [float(v) for v in demand24],
            "collector": {"area_m2": float(col["area_m2"]), "fr_tau_alpha": fr_ta, "fr_ul_W_m2K": fr_ul, "I_cutoff_Wm2": float(col["min_irradiance_cutoff_Wm2"])},
            "pcm_mass_kg": float(P[23] * np.sum(n_caps))}


def build(regime):
    top = pd.read_csv("data/objective1/mcdm_topk_by_cluster.csv")
    top = top[top.cluster_id == regime].sort_values("consensus_rank")
    ch = json.loads(pathlib.Path(f"results/g10_selection_r{regime}.json").read_text(encoding="utf-8"))["chosen"]
    names = list(top["name"])
    if ch["pcm"] not in names:
        names.append(ch["pcm"])
    cases = {"water_only": capture(regime, None, 1.0)}
    for nm in names:
        for fm in FLOWS:
            cases[f"{nm}_f{fm}"] = capture(regime, nm, fm)
    o1 = [{"name": r["name"], "consensus_rank": int(r["consensus_rank"]), "Tm_C": float(r["Tm_C"]),
           "latent_heat_kJ_kg": float(r["latent_heat_kJ_kg"]), "TC_W_mK": float(r["TC_W_mK"])} for _, r in top.iterrows()]
    out = X.O4_ROOT / f"export_r{regime}"
    (out / "campaign_cases.json").write_text(json.dumps({"state": "assam", "regime": regime, "year": YEAR, "chosen_pcm": ch["pcm"],
                                                         "design": ch, "o1_top3": o1, "cases": cases}), encoding="utf-8")
    print("regime", regime, "cases", len(cases), "valid", sum(c["valid"] for c in cases.values()), "| O1 top-3:", [o["name"] for o in o1], flush=True)


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--regime", type=int, default=0)
    ap.add_argument("--all", action="store_true")
    a = ap.parse_args()
    X.setup_o3()
    for r in (range(4) if a.all else [a.regime]):
        build(r)
