function R = run_checks(regime)
%RUN_CHECKS  Numerical checks of the twin (plan items 5 and 7.1): restart correctness, energy closure, plain-tank exponential, zero input,
% sub-step independence. Writes export_r<k>/checks_report.json. Nothing here changes the physics; a failing gate is reported, never relaxed.
%   1 restart A   stop a closed-loop run, carry (T, h, previous action, last kernel record, sensor-monitor memory) and continue: must be identical
%   2 restart B   run_hold_test from a stored state must reproduce an independent full run (sun off, no draw) exactly
%   3 closure     collector heat - net draw heat - wall loss = change of stored energy, within 0.1 % of the collector heat (B0 and DQN)
%   4 plain hold  plain tank with uniform loss cools as the exponential (implicit-Euler solution exactly)
%   5 zero input  no sun, no draw, ambient = tank temperature: nothing changes
%   6 sub-step    halving the 150 s step moves annual delivered energy < 0.05 % (Objective 2's gate; reported, NOT relaxed)
if nargin < 1 || isempty(regime), regime = 0; end
here = fileparts(mfilename('fullpath')); addpath(here, fullfile(here, '..', '..', 'Common'));
ed = twin_export_dir(regime); tw = load_twin_params(ed, 2021);
W = tw.wx.signals.values; K = tw.K; R = struct();
fprintf('\n=== run_checks, Assam regime %d, 2021 ===\n', regime);
% ---- 1 restart A
n1 = 600; t0 = 245;                                    % hour 245 = a daytime hour mid-run
Lc = simulate_hours(tw, W, K, 0, 0, [], struct('n', n1));
L1 = simulate_hours(tw, W, K, 0, 0, [], struct('n', t0));
o = struct('T0', L1.T_end, 'h0', L1.h_end, 'prev', L1.prev_end, 'rec0', L1.rec_end, 'mon0', L1.mon, 'hour0', t0);
L2 = simulate_hours(tw, W(t0 + 1:n1, :), K, 0, 0, [], o);
R.restart_A_max_dT_C = max(max(abs(L2.Tnodes - Lc.Tnodes(t0 + 1:n1, :))));
R.restart_A_max_dh_Jkg = max(max(abs(L2.hnodes - Lc.hnodes(t0 + 1:n1, :))));
R.restart_A_actions_equal = isequal(L2.a_cmd, Lc.a_cmd(t0 + 1:n1));
R.restart_A_pass = R.restart_A_max_dT_C == 0 && R.restart_A_max_dh_Jkg == 0 && R.restart_A_actions_equal;
report('restart A (closed loop, full state carried)', R.restart_A_pass, sprintf('max dT %.2e C, max dh %.2e J/kg, actions equal %d', R.restart_A_max_dT_C, R.restart_A_max_dh_Jkg, R.restart_A_actions_equal));
% ---- 2 restart B
rows17 = find(W(:, 4) == 17); t0 = rows17(find(rows17 > 150 * 24, 1)); H = 72;
Lpre = simulate_hours(tw, W, K, 1, 0, [], struct('n', t0));                         % normal operation up to 18:00 of a summer day
Rh = run_hold_test(K, W, Lpre.Tnodes(t0, :)', Lpre.hnodes(t0, :)', t0 + 1, H);     % the hold test from that stored state
K0 = K; K0.demand24 = zeros(24, 1); Wh = W(t0 + 1:t0 + H, :); Wh(:, 2) = 0;         % the same hours as a closed-loop run, sun off, no draw
Lh = simulate_hours(tw, Wh, K0, 1, 0, [], struct('T0', Lpre.T_end, 'h0', Lpre.h_end, 'prev', Lpre.prev_end, 'rec0', Lpre.rec_end, 'mon0', Lpre.mon, 'hour0', t0));
R.restart_B_max_dTtop_C = max(abs(Rh.Ttop(2:end) - Lh.T_top)); R.restart_B_max_dEstored_kWh = max(abs(Rh.E_stored_kWh(2:end) - Lh.E_stored_kWh));
R.restart_B_melt_fraction_at_start = Lpre.f_melt(t0);
R.restart_B_pass = R.restart_B_max_dTtop_C == 0 && R.restart_B_max_dEstored_kWh == 0;
report('restart B (run_hold_test vs closed loop, sun off)', R.restart_B_pass, sprintf('max dTtop %.2e C, dE %.2e kWh, melt fraction at start %.2f', R.restart_B_max_dTtop_C, R.restart_B_max_dEstored_kWh, R.restart_B_melt_fraction_at_start));
% ---- 3 closure
nC = 4800; nm = {'B0', 'DQN'};
r0 = initial_record(tw.T0, tw.h0, K);
for pm = [1 0]
    Lq = simulate_hours(tw, W, K, pm, 0, [], struct('n', nC)); key = nm{2 - pm};
    dE = diff([r0(7); Lq.E_stored_kWh]) * 1000; flux = Lq.Q_coll_Wh - Lq.Q_load_net_Wh - Lq.Q_loss_Wh;
    R.(['closure_' key '_total_residual_pct']) = abs(sum(flux) - sum(dE)) / sum(Lq.Q_coll_Wh) * 100;
    R.(['closure_' key '_max_hourly_residual_Wh']) = max(abs(dE - flux));
    R.(['closure_' key '_pass']) = R.(['closure_' key '_total_residual_pct']) < 0.1;
    report(sprintf('closure %s (%d h)', key, nC), R.(['closure_' key '_pass']), sprintf('residual %.2e %% of collector heat (limit 0.1 %%), worst hour %.2e Wh', R.(['closure_' key '_total_residual_pct']), R.(['closure_' key '_max_hourly_residual_Wh'])));
end
% ---- 4 plain-tank hold = exponential
Kp = make_plain(K); Ku = Kp; Ku.loss_ua(:) = mean(Kp.loss_ua); Ku.m_w(:) = mean(Kp.m_w);
Tamb = 20; Tst = 60; Wc = [(1:120)', zeros(120, 1), Tamb * ones(120, 1), mod((0:119)' + 5, 24)];
Rp = run_hold_test(Ku, Wc, Tst * ones(Ku.N, 1), zeros(Ku.N, 1), 1, 72);
UA = sum(Ku.loss_ua); M = sum(Ku.m_w) * Ku.P(1); tau_c = M / UA; t_h = (0:72)' * 3600; T_exact = Tamb + (Tst - Tamb) * exp(-t_h / tau_c);
nst = round(3600 / Ku.P(6)); T_disc = Tamb + (Tst - Tamb) * (1 + Ku.P(6) / tau_c) .^ (-nst * (0:72)');
R.exp_hold_max_dev_vs_discrete_K = max(abs(Rp.Tmean - T_disc)); R.exp_hold_max_dev_vs_exact_K = max(abs(Rp.Tmean - T_exact)); R.exp_hold_time_constant_h = tau_c / 3600;
R.exp_hold_pass = R.exp_hold_max_dev_vs_discrete_K < 1e-6 && R.exp_hold_max_dev_vs_exact_K < 0.02;
report('plain-tank hold is an exponential', R.exp_hold_pass, sprintf('time constant %.1f h, deviation %.1e K from implicit Euler, %.1e K from exp(-t/tau)', tau_c / 3600, R.exp_hold_max_dev_vs_discrete_K, R.exp_hold_max_dev_vs_exact_K));
% ---- 5 zero input
Ta = 25; Wz = [(1:100)', zeros(100, 1), Ta * ones(100, 1), mod((0:99)' + 5, 24)]; T = Ta * ones(K.N, 1); h = (K.P(12) + K.P(14)) * Ta * ones(K.N, 1);
Rz = run_hold_test(K, Wz, T, h, 1, 72); capn = K.n_caps > 0;
R.zero_input_max_drift_C = max(abs([Rz.Ttop; Rz.Tbot; Rz.Tmean] - Ta)); R.zero_input_max_dh_Jkg = max(abs(Rz.h_end(capn) - h(capn)));
R.zero_input_pass = R.zero_input_max_drift_C < 1e-9 && R.zero_input_max_dh_Jkg < 1e-6;
report('zero input stays put', R.zero_input_pass, sprintf('max drift %.2e C, max dh %.2e J/kg', R.zero_input_max_drift_C, R.zero_input_max_dh_Jkg));
% ---- 6 sub-step gate (B0, PCM and plain tank)
gate = 0.05; R.substep = struct();
for arm = {'pcm', 'plain'}
    if strcmp(arm{1}, 'pcm'), Ka = K; else, Ka = make_plain(K); end
    dts = [Ka.P(6), Ka.P(6) / 2]; E = zeros(1, 2);
    for k = 1:2, Kk = Ka; Kk.P(6) = dts(k); Lk = simulate_hours(tw, W, Kk, 1, 0, []); E(k) = sum(Lk.E_del_Wh); end
    chg = (E(2) - E(1)) / E(1) * 100; R.substep.(arm{1}) = struct('change_pct', chg, 'gate_pct', gate, 'gate_met', abs(chg) < gate);
    report(sprintf('sub-step 150 s -> 75 s, %s tank', arm{1}), abs(chg) < gate, sprintf('annual delivered energy moves %.4f %% (gate %.2f %%)', chg, gate));
end
R.pass_all_except_substep = R.restart_A_pass && R.restart_B_pass && R.closure_B0_pass && R.closure_DQN_pass && R.exp_hold_pass && R.zero_input_pass;
fid = fopen(fullfile(ed, 'checks_report.json'), 'w'); fwrite(fid, jsonencode(R, 'PrettyPrint', true)); fclose(fid);
end

function report(name, ok, msg)
fprintf('  [%s] %s: %s\n', ternary(ok), name, msg);
end
function s = ternary(ok)
if ok, s = 'PASS'; else, s = 'FAIL'; end
end
