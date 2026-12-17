function T = pcm_swap_study(regime, year)
%PCM_SWAP_STUDY  PCM swap with a flow axis (plan item 7): Objective 1's top-3 PCMs of the cluster (geometry held at the Objective 2 design),
% each at flow x0.7, x1.0, x1.3, with B0 (released) and the DQN benchmark, full year plus the 12-start hold test.
%
%   T = pcm_swap_study(0);   % writes export_r0/pcm_swap_study.csv/.json and results_campaign/ranking_check_r0.csv, pcm_swap_study_r0.png
%
% Every tank is built by Objective 2's own setup (export_campaign.py), so nothing about the swap is re-derived here. The water-only twin (x1.0) is the
% reference for the PCM gain. The DQN benchmark was trained on the O2 PCM only; on the other PCMs (and at other flows) it runs outside the plant it was
% trained on: its context inputs and its PCM temperature / melt inputs change meaning, so those DQN rows are an out-of-distribution evaluation.
if nargin < 1 || isempty(regime), regime = 0; end
if nargin < 2 || isempty(year), year = 2021; end
here = fileparts(mfilename('fullpath')); addpath(here);
tw = load_twin_params(twin_export_dir(regime), year); C = load_campaign(regime);
W = tw.wx.signals.values; rows17 = find(W(:, 4) == 17); startDays = round(linspace(15, 345, 12)); thr = [30 40 45 50];
runs = [struct('key', 'water_only', 'pcm', 'water only', 'flow_mult', 1, 'rank', 0, 'chosen', false, 'K', C.water_only, 'pcm_mass_kg', 0), C.cases];
rows = {};
for i = 1:numel(runs)
    c = runs(i); pms = [1 0]; if c.rank == 0, pms = 1; end
    for pm = pms
        L = simulate_hours(tw, W, c.K, pm, 0, []); m = twin_metrics(L, c.K, 0);
        tau = zeros(numel(startDays), numel(thr)); cens = false(size(tau));
        for s = 1:numel(startDays)
            t = rows17(startDays(s));
            R = run_hold_test(c.K, W, L.Tnodes(t, :)', L.hnodes(t, :)', t + 1, 72, thr); tau(s, :) = R.tau; cens(s, :) = R.censored;
        end
        pmass = c.pcm_mass_kg; kwhkg = NaN; if pmass > 0, kwhkg = m.E_del_kWh / pmass; end
        rows(end+1, :) = {c.pcm, c.rank, c.chosen, c.flow_mult, pm, m.E_del_kWh, m.E_del_win_kWh, m.E_unmet_kWh, m.shield_h, m.hours_over_hard_limit, pmass, kwhkg, ...
            m.melt_cycles_per_year, m.pump_run_h, mean(tau(:, 3)), sum(cens(:, 3)), mean(tau(:, 4)), sum(cens(:, 4)), mean(tau(:, 2)), mean(tau(:, 1))}; %#ok<AGROW>
        fprintf('[swap] %-22s flow x%.1f %-3s  delivered %.1f  window %.1f kWh  shield %.1f h  tau45 %.1f h\n', c.pcm, c.flow_mult, ternary(pm == 1, 'B0', 'DQN'), m.E_del_kWh, m.E_del_win_kWh, m.shield_h, mean(tau(:, 3)));
    end
end
T = cell2table(rows, 'VariableNames', {'pcm', 'o1_rank', 'chosen_by_O2', 'flow_mult', 'policy_mode', 'delivered_kWh', 'window_kWh', 'unmet_kWh', 'shield_h', 'hours_over_hard_limit', ...
    'm_pcm_kg', 'kWh_per_kg_pcm', 'melt_cycles', 'pump_run_h', 'tau_hold45_mean_h', 'tau_hold45_n_censored', 'tau_hold50_mean_h', 'tau_hold50_n_censored', 'tau_hold40_mean_h', 'tau_hold30_mean_h'});
T = sortrows(T, {'o1_rank', 'flow_mult', 'policy_mode'});
outDir = twin_export_dir(regime); writetable(T, fullfile(outDir, 'pcm_swap_study.csv'));
J = struct('year', year, 'regime', regime, 'note', 'policy_mode 0 = DQN benchmark (trained on the O2 PCM only), 1 = B0 (released); o1_rank 0 = water-only twin; shield_h = shield hours', 'rows', table2struct(T));
fid = fopen(fullfile(outDir, 'pcm_swap_study.json'), 'w'); fwrite(fid, jsonencode(J, 'PrettyPrint', true)); fclose(fid);
% ranking check (three items cannot support a ranking claim), flow x1.0, B0 only (the DQN is out of distribution off its own PCM)
rk = {}; o1r = [C.o1.consensus_rank];
s = T(T.flow_mult == 1 & T.policy_mode == 1 & T.o1_rank > 0, :); s = sortrows(s, 'o1_rank');
for metric = {'tau_hold45_mean_h', 'tau_hold50_mean_h', 'window_kWh', 'delivered_kWh'}
    v = s.(metric{1}); [~, ord] = sort(-v); twinRank = zeros(size(v)); twinRank(ord) = 1:numel(v);
    nn = numel(v); rho = 1 - 6 * sum((o1r(:) - twinRank(:)).^2) / (nn * (nn^2 - 1));
    rk(end+1, :) = {'B0', metric{1}, strjoin(s.pcm', ' > '), mat2str(twinRank'), rho, max(v) - min(v)}; %#ok<AGROW>
end
RK = cell2table(rk, 'VariableNames', {'controller', 'metric', 'o1_order', 'twin_rank_of_o1_order', 'spearman_vs_o1', 'spread'});
rdir = fullfile(here, '..', 'results_campaign'); if ~isfolder(rdir), mkdir(rdir); end
writetable(RK, fullfile(rdir, sprintf('ranking_check_r%d.csv', regime))); disp(RK);
fig = figure('Visible', 'off', 'Position', [50 50 1300 440], 'Color', 'w'); tl = tiledlayout(fig, 1, 3, 'TileSpacing', 'compact', 'Padding', 'compact');
title(tl, sprintf('PCM swap (O1 top-3, O2 geometry) x flow, Assam regime %d, %d; dashed = water-only twin', regime, year), 'FontWeight', 'bold');
vars = {'window_kWh', 'tau_hold45_mean_h', 'shield_h'}; ttl = {'window 18-09 h [kWh]', 'hold at 45 \circC, mean of 12 [h]', 'shield hours'};
names = {C.o1.name}; mk = {'o-', 's-', '^-'};
for v = 1:3
    ax = nexttile(tl); hold(ax, 'on');
    for p = 1:numel(names)
        for pm = [1 0]
            q = T(strcmp(T.pcm, names{p}) & T.policy_mode == pm, :);
            plot(ax, q.flow_mult, q.(vars{v}), mk{p}, 'LineStyle', ternary(pm == 1, '-', ':'), 'LineWidth', 1.3, 'DisplayName', sprintf('%s %s', names{p}, ternary(pm == 1, 'B0', 'DQN')));
        end
    end
    wo = T(T.o1_rank == 0, :); yline(ax, wo.(vars{v}), 'k--', 'HandleVisibility', 'off'); xlabel(ax, 'flow multiplier'); title(ax, ttl{v}); grid(ax, 'on'); xticks(ax, [0.7 1 1.3]);
    if v == 1, legend(ax, 'Location', 'southoutside', 'NumColumns', 2, 'FontSize', 7); end
end
exportgraphics(fig, fullfile(rdir, sprintf('pcm_swap_study_r%d.png', regime)), 'Resolution', 120); close(fig);
end

function v = ternary(c, a, b)
if c, v = a; else, v = b; end
end
