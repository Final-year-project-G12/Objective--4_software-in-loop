function T = one_day_cycle(regime, day, year)
%ONE_DAY_CYCLE  One full charge / idle / bypass cycle for the three arms (plan item 3), each arm from its own full-year state.
%
%   T = one_day_cycle(0);        % the day (of 12 spread through the year) on which the DQN arm bypasses most (shows the control action)
%   T = one_day_cycle(0, 165);   % any day
% Panels: sun, ambient and draw; top-layer water (solid) and PCM (dotted) temperature with the 45 C target and 72 C shield; melt fraction;
% collector heat; cumulative delivered energy; commanded action and the fraction of the hour the loop ran (background = DQN arm: green ENABLE, red BYPASS).
if nargin < 1 || isempty(regime), regime = 0; end
if nargin < 3 || isempty(year), year = 2021; end
here = fileparts(mfilename('fullpath')); addpath(here, fullfile(here, '..', '..', 'Common'));
ed = twin_export_dir(regime); tw = load_twin_params(ed, year);
W = tw.wx.signals.values; Kp = tw.K; Kw = make_plain(tw.K);
L = {simulate_hours(tw, W, Kw, 1, 0, []), simulate_hours(tw, W, Kp, 1, 0, []), simulate_hours(tw, W, Kp, 0, 0, [])};
rows17 = find(W(:, 4) == 17);
if nargin < 2 || isempty(day)
    sd = round(linspace(15, 345, 12)); nb = zeros(size(sd)); mf = zeros(size(sd));
    for i = 1:numel(sd), rr = rows17(sd(i)) - 17 + (0:23); nb(i) = sum(L{3}.a_cmd(rr) == 0); mf(i) = max(L{3}.f_melt(rr)); end
    [~, k] = max(nb + 0.01 * mf); day = sd(k);       % the day (of 12) on which the DQN arm bypasses most, melt fraction as tie-break
end
r0 = rows17(day) - 17; r = r0:r0 + 23;
names = {'arm1_plain_B0', 'arm2_pcm_B0', 'arm3_pcm_DQN'};
T = table((0:23)', L{1}.GHI(r), L{1}.T_amb(r), L{1}.draw_kg(r), 'VariableNames', {'hour', 'GHI_Wm2', 'T_amb_C', 'draw_kg'});
for a = 1:3
    n = names{a}; La = L{a};
    T.([n '_Ttop_C']) = La.T_top(r); T.([n '_Tbottom_C']) = La.T_bottom(r); T.([n '_Tpcm_C']) = La.Tpcm(r); T.([n '_f_melt']) = La.f_melt(r);
    T.([n '_Qcoll_Wh']) = La.Q_coll_Wh(r); T.([n '_Edel_Wh']) = La.E_del_Wh(r); T.([n '_shield_s']) = La.shield_w_s(r) + La.shield_p_s(r);
    T.([n '_action_cmd']) = La.a_cmd(r); T.([n '_pump_frac']) = La.pump_frac(r); T.([n '_E_stored_kWh']) = La.E_stored_kWh(r);
end
writetable(T, fullfile(ed, sprintf('one_day_cycle_%d.csv', year)));
col = {[0.4 0.4 0.4], [0.85 0.33 0.1], [0 0.45 0.74]}; bg = [0.95 0.75 0.75; 0.75 0.92 0.75]; h = 0:23; act = L{3}.a_cmd(r);
fig = figure('Visible', 'off', 'Position', [50 50 1150 1000], 'Color', 'w');
tl = tiledlayout(fig, 6, 1, 'TileSpacing', 'compact', 'Padding', 'compact');
title(tl, sprintf('One-day cycle, Assam regime %d, day %d of %d: plain tank, PCM + B0 (released), PCM + DQN (benchmark)', regime, day, year), 'FontWeight', 'bold');
shade = @(ax) arrayfun(@(i) patch(ax, [h(i) h(i)+1 h(i)+1 h(i)], [ax.YLim(1) ax.YLim(1) ax.YLim(2) ax.YLim(2)], bg(act(i) + 1, :), 'EdgeColor', 'none', 'FaceAlpha', 0.35, 'HandleVisibility', 'off'), 1:24);
ax = nexttile(tl); yyaxis(ax, 'left'); bar(ax, h + 0.5, T.draw_kg, 1, 'FaceColor', [0.7 0.85 1], 'EdgeColor', 'none'); ylabel(ax, 'draw [kg/h]');
yyaxis(ax, 'right'); hold(ax, 'on'); plot(ax, h + 0.5, T.GHI_Wm2, 'Color', [0.9 0.7 0], 'LineWidth', 1.4); plot(ax, h + 0.5, 10 * T.T_amb_C, 'k-');
ylabel(ax, 'GHI [W/m^2]; ambient x10 [\circC]'); xlim(ax, [0 24]); grid(ax, 'on'); title(ax, 'Sun, ambient (x10) and hot-water draw');
ax = nexttile(tl); hold(ax, 'on');
for a = 1:3, plot(ax, h + 0.5, T.([names{a} '_Ttop_C']), 'Color', col{a}, 'LineWidth', 1.5); end
plot(ax, h + 0.5, T.arm2_pcm_B0_Tpcm_C, ':', 'Color', col{2}, 'LineWidth', 1.3); plot(ax, h + 0.5, T.arm3_pcm_DQN_Tpcm_C, ':', 'Color', col{3}, 'LineWidth', 1.3);
yline(ax, Kp.P(4), 'g--', '45 \circC target', 'LabelHorizontalAlignment', 'left'); yline(ax, Kp.P(30), 'r--', '72 \circC shield');
ylabel(ax, 'T [\circC]'); xlim(ax, [0 24]); grid(ax, 'on'); shade(ax);
legend(ax, {'plain top', 'PCM + B0 top', 'PCM + DQN top', 'PCM T (B0)', 'PCM T (DQN)'}, 'Orientation', 'horizontal', 'Location', 'northoutside');
ax = nexttile(tl); hold(ax, 'on'); plot(ax, h + 0.5, T.arm2_pcm_B0_f_melt, 'Color', col{2}, 'LineWidth', 1.5); plot(ax, h + 0.5, T.arm3_pcm_DQN_f_melt, 'Color', col{3}, 'LineWidth', 1.5);
ylabel(ax, 'PCM melt fraction'); ylim(ax, [0 1.05]); xlim(ax, [0 24]); grid(ax, 'on'); shade(ax); title(ax, 'The plain tank has no PCM');
ax = nexttile(tl); hold(ax, 'on'); for a = 1:3, plot(ax, h + 0.5, T.([names{a} '_Qcoll_Wh']), 'Color', col{a}, 'LineWidth', 1.4); end
ylabel(ax, 'collector heat [Wh/h]'); xlim(ax, [0 24]); grid(ax, 'on'); shade(ax);
ax = nexttile(tl); hold(ax, 'on'); for a = 1:3, plot(ax, h + 0.5, cumsum(T.([names{a} '_Edel_Wh'])) / 1000, 'Color', col{a}, 'LineWidth', 1.4); end
ylabel(ax, 'delivered (45 \circC), cum. [kWh]'); xlim(ax, [0 24]); grid(ax, 'on'); shade(ax);
ax = nexttile(tl); hold(ax, 'on');
for a = 1:3, stairs(ax, h, T.([names{a} '_action_cmd']) + 0.04 * (a - 2), 'Color', col{a}, 'LineWidth', 1.3); end
for a = 1:3, stairs(ax, h, T.([names{a} '_pump_frac']) * 0.8 + 0.1, ':', 'Color', col{a}, 'LineWidth', 1.1); end
yticks(ax, [0 1]); yticklabels(ax, {'BYPASS', 'ENABLE'}); ylim(ax, [-0.2 1.25]); xlim(ax, [0 24]); xlabel(ax, 'hour of day (local)'); grid(ax, 'on'); shade(ax);
title(ax, 'commanded action (solid) and fraction of the hour the loop ran (dotted); background = DQN arm');
exportgraphics(fig, fullfile(ed, sprintf('one_day_cycle_%d.png', year)), 'Resolution', 110); close(fig);
fprintf('[one_day_cycle] regime %d day %d delivered plain %.2f  B0 %.2f  DQN %.2f kWh | peak melt B0 %.2f DQN %.2f | DQN bypass hours %d\n', regime, day, ...
    sum(T.arm1_plain_B0_Edel_Wh) / 1000, sum(T.arm2_pcm_B0_Edel_Wh) / 1000, sum(T.arm3_pcm_DQN_Edel_Wh) / 1000, max(T.arm2_pcm_B0_f_melt), max(T.arm3_pcm_DQN_f_melt), sum(T.arm3_pcm_DQN_action_cmd == 0));
end
