function T = edge_cases(regime, year)
%EDGE_CASES  Edge cases for all three arms, using Objective 3's own M3 definitions (scripts/m3_export.py), on the report-only year 2024.
%
%   T = edge_cases(0);     % writes export_r0/edge_cases_2024.csv and edge_cases_2024.png
%
% One 7-day window (168 h) = the median window of the year by mean clear-sky index (as M3 picks it). The event edits hours 24-95:
%   clear (GHI = clear-sky)          no_sun (GHI = 0)             rain_cloud (GHI = 0.2 x clear-sky)
%   low_temp (T_amb -8 K, mains -3 K)  heat_wave (T_amb +8 K, GHI >= 0.95 x clear-sky, mains +3 K)
%   sensor_noise (GHI 20 % sd, temperature 1 K sd, whole window)   sensor_blackout (no GHI sample, hours 24-47)
%   dead_pyranometer (reads 0, hours 24-71)   stuck_pyranometer (frozen reading, hours 24-71)   baseline (no edit)
% The FORECAST columns are left unedited (a forecast that misses the event). Each arm starts the window from its own full-year state.
% The sensor monitor flags dead / stuck / missing data and forces B0 (ENABLE) for the fault plus 3 h; B0 and the plain tank are unaffected by it.
% Acceptance gate (plan M3): zero hours over a hard limit in every case, every arm.
if nargin < 1 || isempty(regime), regime = 0; end
if nargin < 2 || isempty(year), year = 2024; end
here = fileparts(mfilename('fullpath')); addpath(here, fullfile(here, '..', '..', 'Common'));
ed = twin_export_dir(regime); tw = load_twin_params(ed, year);
W = tw.wx.signals.values; n = size(W, 1); H = 168; Kp = tw.K; Kw = make_plain(tw.K);
arms = {'plain+B0', Kw, 1; 'PCM+B0', Kp, 1; 'PCM+DQN', Kp, 0};
% window choice exactly as scripts/m3_export.py::windows
st = 0:24:n - H - 1; kcm = zeros(numel(st), 1);
for i = 1:numel(st)
    g = W(st(i) + (1:H), 2); c = W(st(i) + (1:H), 5); d = c > 50; kcm(i) = mean(g(d) ./ c(d));
end
[~, ord] = sort(kcm); s = st(ord(floor(numel(ord) / 2) + 1));
fprintf('[edge_cases] regime %d: median window starts at hour %d (day %d)\n', regime, s, s / 24 + 1);
% each arm's own state at the window start (full-year run, states after hour s)
Lyr = cell(1, 3); for a = 1:3, Lyr{a} = simulate_hours(tw, W, arms{a, 2}, arms{a, 3}, 0, []); end
base = W(s + (1:H), :); ev = 25:96;
cases = {'baseline','clear','no_sun','rain_cloud','low_temp','heat_wave','sensor_noise','sensor_blackout','dead_pyranometer','stuck_pyranometer'};
rows = {}; traces = struct();
for c = 1:numel(cases)
    Wc = base; dm = 0; noise = 0; bo = false(H, 1); fault = []; opt = struct();
    switch cases{c}
        case 'clear', Wc(ev, 2) = Wc(ev, 5);
        case 'no_sun', Wc(ev, 2) = 0;
        case 'rain_cloud', Wc(ev, 2) = 0.2 * Wc(ev, 5);
        case 'low_temp', Wc(ev, 3) = Wc(ev, 3) - 8; dm = -3;
        case 'heat_wave', Wc(ev, 3) = Wc(ev, 3) + 8; Wc(ev, 2) = max(Wc(ev, 2), 0.95 * Wc(ev, 5)); dm = 3;
        case 'sensor_noise', noise = 1; opt.ghi_noise_sd = 0.20; opt.temp_noise_sd = 1.0;
        case 'sensor_blackout', bo(25:48) = true;
        case 'dead_pyranometer', fault = struct('kind', 'dead', 't0', 25, 't1', 73);
        case 'stuck_pyranometer', fault = struct('kind', 'stuck', 't0', 25, 't1', 73);
    end
    for a = 1:3
        K = arms{a, 2}; K.P(3) = K.P(3) + dm;
        o = opt; o.T0 = Lyr{a}.Tnodes(s, :)'; o.h0 = Lyr{a}.hnodes(s, :)'; o.prev = Lyr{a}.a_cmd(s);
        o.rec0 = initial_record(o.T0, o.h0, K); o.rec0 = [0 0 o.rec0(4) o.rec0(5) zeros(1, 10) o.rec0(1)]'; o.rec0(15) = o.rec0(3);
        if ~isempty(fault), o.fault = fault; end
        rng(7 + c);
        L = simulate_hours(tw, Wc, K, arms{a, 3}, noise, bo, o);
        m = twin_metrics(L, K, 0);
        e = ev;
        rows{end+1} = {cases{c}, arms{a, 1}, sum(L.E_del_Wh(e)) / 1000, sum(L.E_unmet_Wh(e)) / 1000, sum(L.shield_w_s(e) + L.shield_p_s(e)) / 3600, ...
            m.hard_h, min(L.T_top(e)), max(L.T_top), m.T_pcm_max_C, max(L.f_melt(e)), L.f_melt(e(end)), sum(L.interlock >= 2), sum(L.a_cmd == 0)}; %#ok<AGROW>
        traces.(cases{c}).(sprintf('a%d', a)) = struct('T_top', L.T_top, 'f', L.f_melt, 'a', L.a_cmd, 'GHI', Wc(:, 2), 'fs', L.interlock);
    end
end
T = cell2table(vertcat(rows{:}), 'VariableNames', {'case', 'arm', 'delivered_event_kWh', 'unmet_event_kWh', 'shield_event_h', 'hard_h_window', ...
    'Ttop_min_event_C', 'Ttop_max_C', 'Tpcm_max_C', 'f_melt_max_event', 'f_melt_end_event', 'failsafe_h', 'bypass_h'});
writetable(T, fullfile(ed, sprintf('edge_cases_%d.csv', year)));
fprintf('[edge_cases] regime %d: hours over a hard limit, max over all %d runs = %.4g (gate: 0)\n', regime, height(T), max(T.hard_h_window));
fig = figure('Visible', 'off', 'Position', [50 50 1500 1100], 'Color', 'w'); tl = tiledlayout(fig, 4, 3, 'TileSpacing', 'compact', 'Padding', 'compact');
title(tl, sprintf('Assam regime %d, %d, 7-day windows (event = days 2-4): plain+B0 (grey), PCM+B0 (orange, released), PCM+DQN (blue, benchmark)', regime, year), 'FontWeight', 'bold');
col = {[0.4 0.4 0.4], [0.85 0.33 0.1], [0 0.45 0.74]}; t = (1:H) / 24;
for c = 1:numel(cases)
    ax = nexttile(tl); hold(ax, 'on'); xregion(ax, 1, 4, 'FaceColor', [0.9 0.9 0.9], 'FaceAlpha', 0.5, 'HandleVisibility', 'off');
    for a = 1:3, plot(ax, t, traces.(cases{c}).(sprintf('a%d', a)).T_top, 'Color', col{a}, 'LineWidth', 1.1); end
    yline(ax, Kp.P(4), 'g:'); yline(ax, Kp.P(30), 'r:'); ylim(ax, [10 80]); title(ax, strrep(cases{c}, '_', ' ')); grid(ax, 'on');
    if c > 9, xlabel(ax, 'day'); end
    if mod(c, 3) == 1, ylabel(ax, 'top node [\circC]'); end
end
exportgraphics(fig, fullfile(ed, sprintf('edge_cases_%d.png', year)), 'Resolution', 110); close(fig);
end
