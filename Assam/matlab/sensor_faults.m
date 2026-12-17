function S = sensor_faults(regime, year, nSeeds)
%SENSOR_FAULTS  20-seed confidence intervals for a dead and a stuck pyranometer (plan item H), PCM tank, B0 vs the DQN benchmark.
%
%   S = sensor_faults(0);   % writes export_r0/sensor_fault_20seed_ci_2024.csv
% One 7-day window of 2024 (median window, as in edge_cases), whole window scored. Sensor noise on (GHI 5 % sd, temperature 0.5 K sd; Objective 3's
% training noise) and a different noise draw per seed. Healthy = no fault; dead = pyranometer reads 0 for the whole window; stuck = frozen at the first
% daytime reading. Objective 3's SensorMonitor sees "dead" after 2 h of near-zero readings while clear-sky exceeds 300 W/m2 and "stuck" after 3 equal
% readings above 20 W/m2, and then forces B0: the table shows whether that actually happens and what it costs.
if nargin < 1 || isempty(regime), regime = 0; end
if nargin < 2 || isempty(year), year = 2024; end
if nargin < 3 || isempty(nSeeds), nSeeds = 20; end
here = fileparts(mfilename('fullpath')); addpath(here);
ed = twin_export_dir(regime); tw = load_twin_params(ed, year);
W = tw.wx.signals.values; n = size(W, 1); H = 168; Kp = tw.K;
st = 0:24:n - H - 1; kcm = zeros(numel(st), 1);
for i = 1:numel(st), g = W(st(i) + (1:H), 2); c = W(st(i) + (1:H), 5); d = c > 50; kcm(i) = mean(g(d) ./ c(d)); end
[~, ord] = sort(kcm); s = st(ord(floor(numel(ord) / 2) + 1));
Lb = simulate_hours(tw, W, Kp, 1, 0, []); Ld = simulate_hours(tw, W, Kp, 0, 0, []);
base = W(s + (1:H), :); faults = {'healthy', []; 'dead', struct('kind', 'dead', 't0', 1, 't1', H + 1); 'stuck', struct('kind', 'stuck', 't0', 1, 't1', H + 1)};
pol = {'PCM+B0', 1, Lb; 'PCM+DQN', 0, Ld}; rows = {};
for f = 1:3
    for p = 1:2
        v = zeros(nSeeds, 5);
        for sd = 1:nSeeds
            rng(1000 * f + sd);
            o = struct(); o.T0 = pol{p, 3}.Tnodes(s, :)'; o.h0 = pol{p, 3}.hnodes(s, :)'; o.prev = pol{p, 3}.a_cmd(s);
            if ~isempty(faults{f, 2}), o.fault = faults{f, 2}; end
            L = simulate_hours(tw, base, Kp, pol{p, 2}, 1, [], o);
            v(sd, :) = [sum(L.E_del_Wh) / 1000, sum(L.shield_w_s + L.shield_p_s) / 3600, sum(L.over_limit_s) / 3600, sum(L.interlock >= 2), sum(L.a_cmd == 0)];
        end
        mu = mean(v, 1); se = std(v, 0, 1) / sqrt(nSeeds);
        rows{end+1} = {faults{f, 1}, pol{p, 1}, mu(1), se(1), mu(2), se(2), max(v(:, 3)), mu(4), mu(5)}; %#ok<AGROW>
    end
end
S = cell2table(vertcat(rows{:}), 'VariableNames', {'fault', 'controller', 'delivered_kWh_mean', 'delivered_kWh_se', 'shield_h_mean', 'shield_h_se', 'hard_h_max_over_seeds', 'failsafe_h_mean', 'bypass_h_mean'});
writetable(S, fullfile(ed, sprintf('sensor_fault_20seed_ci_%d.csv', year))); disp(S);
end
