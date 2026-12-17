function T = three_arm(regime, year)
%THREE_ARM  Three-arm comparison over a full year at 1-hour steps (plan item 2).
%
%   T = three_arm(0, 2021);   % writes export_r0/three_arm_2021.csv, .json, .png
%
% Arm 1 plain water tank, same total volume (Common/make_plain) + B0       -> the conventional floor
% Arm 2 PCM tank (O1 material, O2 geometry and flow) + B0 (always ENABLE)  -> O1 + O2 = what Objective 3 RELEASED for every regime
% Arm 3 same PCM tank + the DQN R13 benchmark (NOT released: it did not beat B0 beyond the repeatability band)
% 2021 is an Objective 3 validation year (checkpoint selection used it): a fidelity check, not an unbiased performance figure.
%   thermal_efficiency_pct = delivered at 45 C / incident solar on the collector      demand_coverage_pct = delivered / (delivered + unmet)
if nargin < 1 || isempty(regime), regime = 0; end
if nargin < 2 || isempty(year), year = 2021; end
here = fileparts(mfilename('fullpath')); addpath(here, fullfile(here, '..', '..', 'Common'));
ed = twin_export_dir(regime); tw = load_twin_params(ed, year);
W = tw.wx.signals.values; Kp = tw.K; Kw = make_plain(tw.K);
arms = {'arm1_plain_B0', Kw, 1; 'arm2_pcm_B0', Kp, 1; 'arm3_pcm_DQN', Kp, 0};
solar_kWh = sum(W(:, 2)) * Kp.coll(1) / 1000;
rows = cell(3, 1); Ms = cell(1, 3);
for a = 1:3
    L = simulate_hours(tw, W, arms{a, 2}, arms{a, 3}, 0, []);
    m = twin_metrics(L, arms{a, 2}); Ms{a} = m;
    rows{a} = {arms{a, 1}, m.E_del_kWh, m.E_unmet_kWh, m.E_del_win_kWh, m.shield_h, m.shield_activations, m.hours_over_hard_limit, ...
        100 * m.E_del_kWh / solar_kWh, 100 * m.E_del_kWh / (m.E_del_kWh + m.E_unmet_kWh), m.Q_coll_kWh, m.melt_cycles_per_year, ...
        m.pump_run_h, m.bypass_hours, m.switches, m.T_top_max_C};
end
T = cell2table(vertcat(rows{:}), 'VariableNames', {'arm', 'delivered_kWh', 'unmet_kWh', 'window_kWh', 'shield_h', 'shield_activations', ...
    'hours_over_hard_limit', 'thermal_efficiency_pct', 'demand_coverage_pct', 'collector_kWh', 'melt_cycles', 'pump_run_h', 'bypass_hours', ...
    'switches', 'T_top_max_C'});
writetable(T, fullfile(ed, sprintf('three_arm_%d.csv', year)));
J = struct('year', year, 'regime', regime, 'target_C', Kp.P(4), 'incident_solar_kWh', solar_kWh, 'collector_m2', Kp.coll(1), ...
    'pcm', tw.params.pcm_selection, 'pcm_mass_kg', Kp.P(24) * sum(Kp.n_caps), 'arms', table2struct(T), ...
    'note', 'arm 3 is the pre-registered R13 benchmark candidate, not a released controller; B0 is the released controller');
fid = fopen(fullfile(ed, sprintf('three_arm_%d.json', year)), 'w'); fwrite(fid, jsonencode(J, 'PrettyPrint', true)); fclose(fid);
disp(T(:, 1:9));
fig = figure('Visible', 'off', 'Position', [50 50 1300 420], 'Color', 'w');
tl = tiledlayout(fig, 1, 4, 'TileSpacing', 'compact', 'Padding', 'compact');
title(tl, sprintf('Three arms, %d, Assam regime %d (100 L, %.1f m^2, %s): plain tank, PCM + B0 (released), PCM + DQN (benchmark)', year, regime, Kp.coll(1), tw.params.pcm_selection), 'FontWeight', 'bold');
lab = {'plain+B0', 'PCM+B0', 'PCM+DQN'}; cols = [0.5 0.5 0.5; 0.85 0.33 0.1; 0 0.45 0.74];
vars = {'delivered_kWh', 'window_kWh', 'shield_h', 'thermal_efficiency_pct'};
ttl = {'delivered to 45 \circC [kWh]', 'window 18-09 h [kWh]', 'shield hours', 'thermal efficiency [%]'};
for k = 1:4
    ax = nexttile(tl); b = bar(ax, categorical(lab, lab), T.(vars{k}), 'FaceColor', 'flat'); b.CData = cols; title(ax, ttl{k}); grid(ax, 'on');
    text(ax, 1:3, T.(vars{k}), compose('%.1f', T.(vars{k})), 'HorizontalAlignment', 'center', 'VerticalAlignment', 'bottom');
end
exportgraphics(fig, fullfile(ed, sprintf('three_arm_%d.png', year)), 'Resolution', 120); close(fig);
end
