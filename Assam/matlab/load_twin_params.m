function tw = load_twin_params(exportDir, year)
%LOAD_TWIN_PARAMS  Read the Python exports of one Assam regime into the structures the twin needs.
%
%   tw = load_twin_params('../export_r0', 2021)
%
% tw.K        plant struct for pcm_plant_hour (P, m_w, n_caps, loss_ua, demand24, coll [area fr_ta fr_ul I_cut], N)
% tw.T0, h0   reset state of the O2 design (node vectors, bottom -> top)
% tw.wx.signals.values   [n x 18] columns
%       1 hour index | 2 GHI | 3 T_amb | 4 local hour | 5 clear-sky GHI | 6 day of year |
%       7..12 forecast mean GHI t+1..t+6 | 13 q10 t+3 | 14 q90 t+3 | 15 q10 t+6 | 16 q90 t+6 | 17 D+1 clear-sky-index summary | 18 D+1 GHI [kWh/m2]
%   the forecast columns are SUPPLIED inputs (analog ensemble of Objective 3, L12); the twin does not re-run the forecaster
% tw.dqn      DQN benchmark weights W1..W3, b1..b3          tw.sched  scheduled draw profile / its maximum
% tw.params   plant_params.json                              tw.ref    Python reference run (B0 and DQN), if exported
% tw.obs_ref  the observation the Python environment fed the DQN (policy-only check)
here = fileparts(mfilename('fullpath'));
if nargin < 1 || isempty(exportDir), exportDir = fullfile(here, '..', 'export_r0'); end
if nargin < 2 || isempty(year), year = 2021; end
pp = jsondecode(fileread(fullfile(exportDir, 'plant_params.json')));
tw.params = pp; tw.year = year; tw.regime = pp.regime_id;
K.P = pp.P(:); K.m_w = pp.m_w_kg(:); K.n_caps = pp.n_caps(:); K.loss_ua = pp.loss_ua_W_K(:);
K.demand24 = pp.demand_kg_by_hour(:);
K.coll = [pp.collector.area_m2; pp.collector.fr_tau_alpha; pp.collector.fr_ul_W_m2K; pp.collector.I_cutoff_Wm2];
K.N = numel(K.m_w);
tw.K = K; tw.T0 = pp.T0_C(:); tw.h0 = pp.h0_J_kg(:);
tw.window_hours = [18:23, 0:8]';             % O2 tes_metrics.WINDOW_HOURS (18:00 -> 09:00)
tw.evening_hours = (18:23)';
tw.sched = K.demand24 / max(K.demand24);
Wt = readtable(fullfile(exportDir, sprintf('weather_%d.csv', year)));
Ft = readtable(fullfile(exportDir, sprintf('forecast_%d.csv', year)));
n = height(Wt); tw.N = n;
F = [Ft.f1 Ft.f2 Ft.f3 Ft.f4 Ft.f5 Ft.f6 Ft.q10_3 Ft.q90_3 Ft.q10_6 Ft.q90_6 Ft.dplus1 Ft.dplus1_ghi_kwh];
tw.wx.time = (0:n - 1)' * 3600;
tw.wx.signals.values = [Wt.hour_idx Wt.GHI_Wm2 Wt.T_amb_C Wt.local_hour Wt.GHI_cs_Wm2 Wt.doy F];
tw.wx.signals.dimensions = 18;
A = jsondecode(fileread(fullfile(exportDir, 'dqn_policy.json')));
tw.dqn = struct('W1', A.W1, 'b1', A.b1(:), 'W2', A.W2, 'b2', A.b2(:), 'W3', A.W3, 'b3', A.b3(:), 'name', A.name);
refFile = fullfile(exportDir, sprintf('reference_%d.csv', year));
if isfile(refFile), tw.ref = readtable(refFile); else, tw.ref = []; end
obsFile = fullfile(exportDir, sprintf('obs_dqn_%d.csv', year));
if isfile(obsFile), tw.obs_ref = readmatrix(obsFile); else, tw.obs_ref = []; end
end
