function m = twin_metrics(L, K, f0)
%TWIN_METRICS  One definition of every per-run metric (same names as the other states where they exist).
%
% Target 45 C (primary service threshold of every state, plan R2). Window = Objective 2's 18:00 -> 09:00 (tes_metrics.WINDOW_HOURS).
% Shield hours = water-shield + PCM-shield seconds / 3600 (O2's definition, the one Objective 3 optimises). Hard-limit hours are seconds above
% 75 C water / 65 C PCM. Hygiene share is not modelled by the twin and is reported by Objective 3 only.
if nargin < 3 || isempty(f0), f0 = 0; end
win = L.in_window > 0.5;
m.E_del_kWh = sum(L.E_del_Wh) / 1000;
m.E_del_win_kWh = sum(L.E_del_Wh(win)) / 1000;
m.E_unmet_kWh = sum(L.E_unmet_Wh) / 1000;
m.Q_coll_kWh = sum(L.Q_coll_Wh) / 1000;
m.shield_h = sum(L.shield_w_s + L.shield_p_s) / 3600;
m.shield_activations = sum(L.n_sw + L.n_sp);
m.hard_h = sum(L.over_limit_s) / 3600;
m.hours_over_hard_limit = sum(L.over_limit_s > 0);
m.T_top_max_C = max(L.T_top_max);
pcm_mass = K.P(24) * sum(K.n_caps);
if pcm_mass > 0, m.T_pcm_max_C = max(L.T_pcm_max); else, m.T_pcm_max_C = NaN; end
if pcm_mass > 0
    f = L.f_melt;
    m.melt_cycles_per_year = sum(abs(diff([f0; f]))) / 2 * (8760 / numel(f));
    m.hours_f_0p1_to_0p9 = sum(f > 0.1 & f < 0.9);
else
    m.melt_cycles_per_year = 0; m.hours_f_0p1_to_0p9 = 0;
end
m.pcm_mass_kg = pcm_mass;
m.pump_run_h = sum(L.pump_frac);
m.bypass_hours = sum(L.a_cmd == 0);
m.failsafe_hours = sum(L.interlock >= 2);
m.switches = sum(abs(diff(L.a_cmd)) > 0);
m.hours = numel(L.T_top);
end
