function R = validate_against_python(regime, year)
%VALIDATE_AGAINST_PYTHON  Gate 1: does the MATLAB twin reproduce the Python simulator of Objective 3? (run this before anything else)
%
%   R = validate_against_python(0, 2021)
%
% Three levels, B0 (released) and the DQN benchmark, ideal sensors, the full year:
%   open-loop    the PYTHON action sequence is applied to the MATLAB plant: kernel record (21 columns) and node temperatures must agree
%   policy-only  the PYTHON observation is fed to the MATLAB DQN: actions must agree wherever the monitor trusted the sensors
%   closed-loop  MATLAB builds its own observation, runs its own policy and plant: actions, observation and temperatures vs Python
% Writes export_r<k>/validation_report_<year>.json.
if nargin < 1 || isempty(regime), regime = 0; end
if nargin < 2 || isempty(year), year = 2021; end
here = fileparts(mfilename('fullpath')); addpath(here);
ed = twin_export_dir(regime);
tw = load_twin_params(ed, year);
Wm = tw.wx.signals.values; n = size(Wm, 1); K = tw.K;
ref = tw.ref;
R = struct('regime', regime, 'year', year, 'hours', n);
for pol = {'B0', 'DQN'}
    nm = pol{1};
    act = ref.([nm '_action']);
    % ---- open loop
    T = tw.T0; h = tw.h0; maxrec = 0; maxT = 0;
    for t = 1:n
        [T, h, rec] = pcm_plant_hour(Wm(t, 2), Wm(t, 3), round(Wm(t, 4)), act(t), T, h, K);
        pr = zeros(1, 21); for j = 1:21, pr(j) = ref.(sprintf('%s_hr%d', nm, j))(t); end
        maxrec = max(maxrec, max(abs(rec(:)' - pr)));
        pT = zeros(1, K.N); for j = 1:K.N, pT(j) = ref.(sprintf('%s_T%d', nm, j))(t); end
        maxT = max(maxT, max(abs(T(:)' - pT)));
    end
    R.(nm).open_loop = struct('max_abs_record_diff', maxrec, 'max_abs_nodeT_diff_C', maxT);
    % ---- closed loop
    pm = double(strcmp(nm, 'B0'));
    L = simulate_hours(tw, Wm, K, pm, 0, [], struct('keep_obs', true));
    agree = mean(L.a_cmd == act);
    dT = max(abs(L.T_top - ref.([nm '_hr1'])));
    dEd = abs(sum(L.E_del_Wh) - sum(ref.([nm '_hr12']))) / 1000;
    R.(nm).closed_loop = struct('action_agreement_pct', 100 * agree, 'max_abs_Ttop_diff_C', dT, 'delivered_kWh_matlab', sum(L.E_del_Wh) / 1000, ...
        'delivered_kWh_python', sum(ref.([nm '_hr12'])) / 1000, 'abs_delivered_diff_kWh', dEd, ...
        'shield_h_matlab', sum(L.shield_w_s + L.shield_p_s) / 3600, 'shield_h_python', sum(ref.([nm '_shield_w_s']) + ref.([nm '_shield_p_s'])) / 3600, ...
        'hard_h_matlab', sum(L.over_limit_s) / 3600, 'failsafe_hours_matlab', sum(L.interlock >= 2), 'bypass_h_matlab', sum(L.a_cmd == 0), ...
        'bypass_h_python', sum(act == 0));
    if strcmp(nm, 'DQN')
        R.DQN.closed_loop.max_abs_obs_diff = max(abs(double(L.obs(:)) - tw.obs_ref(:)));
        % ---- policy only: Python observation -> MATLAB policy
        ok = ref.DQN_failsafe == 0; ap = zeros(n, 1);
        for t = 1:n, ap(t) = dqn_policy(tw.obs_ref(t, :)', tw, 0); end
        R.DQN.policy_only = struct('action_agreement_pct', 100 * mean(ap(ok) == act(ok)), 'hours_compared', sum(ok));
    end
end
R.pass = R.B0.open_loop.max_abs_nodeT_diff_C < 1e-6 && R.DQN.open_loop.max_abs_nodeT_diff_C < 1e-6 && ...
         R.B0.closed_loop.action_agreement_pct == 100 && R.DQN.closed_loop.action_agreement_pct > 99.9 && ...
         R.DQN.policy_only.action_agreement_pct > 99.9 && R.B0.closed_loop.hard_h_matlab == 0 && R.DQN.closed_loop.hard_h_matlab == 0;
fid = fopen(fullfile(ed, sprintf('validation_report_%d.json', year)), 'w'); fwrite(fid, jsonencode(R, 'PrettyPrint', true)); fclose(fid);
fprintf('regime %d, %d: B0 open-loop dT %.2e C | DQN open-loop dT %.2e C | DQN closed-loop actions %.3f %% | policy-only %.3f %% | obs diff %.2e | PASS=%d\n', ...
    regime, year, R.B0.open_loop.max_abs_nodeT_diff_C, R.DQN.open_loop.max_abs_nodeT_diff_C, R.DQN.closed_loop.action_agreement_pct, ...
    R.DQN.policy_only.action_agreement_pct, R.DQN.closed_loop.max_abs_obs_diff, R.pass);
end
