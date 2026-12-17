function [T, TH] = hold_test(regime, year, startDays, holdHours, thresholds)
%HOLD_TEST  Retention / hold test for the three arms (plan item 6), Objective 2's definition (src/metrics/tes_metrics.py).
%
%   [T, TH] = hold_test(0);   % writes export_r0/hold_test_2021.csv and hold_test_thresholds_2021.csv
%
% From 18:00 local of each start day, in each arm's OWN state (full-year run with that arm's controller): sun off, no draw, real ambient
% temperature, followed for up to holdHours (72 h cap). tau_hold = hours the TOP layer stays at or above the threshold (linear inside the
% hour). Thresholds 30 / 40 / 45 / 50 C: 45 C is Assam's service target; the others allow comparison with published criteria. Values are MODEL
% values, censored at the cap: a mean near 72 h means the test ran out, not that the store is unlimited.
if nargin < 1 || isempty(regime), regime = 0; end
if nargin < 2 || isempty(year), year = 2021; end
if nargin < 3 || isempty(startDays), startDays = round(linspace(15, 345, 12)); end
if nargin < 4 || isempty(holdHours), holdHours = 72; end
if nargin < 5 || isempty(thresholds), thresholds = [30 40 45 50]; end
here = fileparts(mfilename('fullpath')); addpath(here, fullfile(here, '..', '..', 'Common'));
ed = twin_export_dir(regime); tw = load_twin_params(ed, year);
W = tw.wx.signals.values; Kp = tw.K; Kw = make_plain(tw.K); tgt = Kp.P(4);
arms = {'arm1_plain_B0', Kw, 1; 'arm2_pcm_B0', Kp, 1; 'arm3_pcm_DQN', Kp, 0};
rows17 = find(W(:, 4) == 17); rows = {}; hrows = {};
for a = 1:3
    L = simulate_hours(tw, W, arms{a, 2}, arms{a, 3}, 0, []);
    for d = startDays(:)'
        r17 = rows17(d);                                   % state after the 17:00-18:00 hour = 18:00 start
        R = run_hold_test(arms{a, 2}, W, L.Tnodes(r17, :)', L.hnodes(r17, :)', r17 + 1, holdHours, thresholds);
        j45 = find(thresholds == tgt, 1);
        k = @(hh) min(hh, holdHours) + 1;
        rows{end+1} = {arms{a, 1}, d, R.Ttop(1), R.fmelt(1), R.E_stored_kWh(1), R.tau(j45), R.censored(j45), R.E_rec_kWh(k(24)), R.E_rec_kWh(k(48)), R.fmelt(k(24)), R.fmelt(k(48)), R.Ttop(k(24)), R.Ttop(k(48))}; %#ok<AGROW>
        hrows{end+1} = [{arms{a, 1}, d}, num2cell(R.tau), num2cell(double(R.censored))]; %#ok<AGROW>
    end
end
T = cell2table(vertcat(rows{:}), 'VariableNames', {'arm', 'start_day', 'Ttop_start_C', 'f_melt_start', 'E_stored_start_kWh', 'tau_hold_target_h', 'censored_at_cap', ...
    'E_recoverable_24h_kWh', 'E_recoverable_48h_kWh', 'f_melt_24h', 'f_melt_48h', 'Ttop_24h_C', 'Ttop_48h_C'});
vn = [{'arm', 'start_day'}, compose('tau_%gC_h', thresholds), compose('cens_%gC', thresholds)];
TH = cell2table(vertcat(hrows{:}), 'VariableNames', vn);
writetable(T, fullfile(ed, sprintf('hold_test_%d.csv', year))); writetable(TH, fullfile(ed, sprintf('hold_test_thresholds_%d.csv', year)));
fprintf('\n=== hold test, regime %d, %d, %d start days, cap %d h; mean tau at %g C [h] (censored count) ===\n', regime, year, numel(startDays), holdHours, tgt);
for a = 1:3
    ia = strcmp(T.arm, arms{a, 1}); fprintf('  %-14s  %.1f h  (%d of %d censored)\n', arms{a, 1}, mean(T.tau_hold_target_h(ia)), sum(T.censored_at_cap(ia)), sum(ia));
end
end
