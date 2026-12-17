function L = simulate_hours(tw, W, K, policy_mode, noise_on, blackout, opts)
%SIMULATE_HOURS  Closed-loop software-in-the-loop run of the Assam twin, one decision per hour.
%
% Signal chain (Objective 3 src/control/env.py, no hardware):
%   weather -> pyranometer / temperature sensors (noise, faults) -> sensor monitor (fail-safe to B0) -> 41-field observation
%   -> DQN benchmark or B0 -> collector-loop pump (ENABLE / BYPASS) -> O2 multinode PCM tank with its in-kernel shield -> outlet.
%
%   tw           from load_twin_params                 W   rows of tw.wx.signals.values (a window or the whole year)
%   K            plant struct (tw.K, make_plain(tw.K), or an edited copy, e.g. K.P(3) shifted for a cold-mains case)
%   policy_mode  0 = DQN benchmark (pooled_DQN_rall_s103_anen), 1 = B0 always ENABLE (the controller Objective 3 released)
%   noise_on     0 ideal sensors, 1 noisy (GHI relative sd opts.ghi_noise_sd, default 0.05; temperature sd opts.temp_noise_sd, default 0.5 K)
%   blackout     [n x 1] logical, true = no GHI sample that hour (stale)
%   opts         .fault  struct('kind','dead'|'stuck'|'dropout','t0',row,'t1',row)  GHI-sensor fault on rows [t0, t1)
%                .T0, .h0  start state (default K.T0/K.h0 if present, else tw.T0/tw.h0)
%                .prev   previous action at the start (default 1)        .n  hours to run (default size(W,1))
%                .rec0, .mon0  restart state: kernel record of the previous hour and sensor-monitor memory (L.rec_end, L.mon of an earlier run)
%                .hour0  number of hours already run before this call (restart)
%                .keep_obs  true = store the observation of every hour in L.obs
% The plant always sees the TRUE weather; only the controller sees the sensor chain. In fail-safe the applied action is ENABLE (B0); the
% shield inside the kernel is never bypassed. There is no extra hard-limit latch (Objective 3 has none), so the twin matches Python.
if nargin < 7 || isempty(opts), opts = struct(); end
n = size(W, 1); if isfield(opts, 'n') && ~isempty(opts.n), n = opts.n; end
if nargin < 6 || isempty(blackout), blackout = false(n, 1); end
gsd = 0.05; if isfield(opts, 'ghi_noise_sd'), gsd = opts.ghi_noise_sd; end
tsd = 0.5;  if isfield(opts, 'temp_noise_sd'), tsd = opts.temp_noise_sd; end
N = K.N;
if isfield(opts, 'T0'), T = opts.T0(:); h = opts.h0(:); elseif isfield(K, 'T0'), T = K.T0(:); h = K.h0(:); else, T = tw.T0; h = tw.h0; end
prev = 1; if isfield(opts, 'prev'), prev = opts.prev; end
keep = isfield(opts, 'keep_obs') && opts.keep_obs;
names = {'T_top','T_bottom','T_mean','Tpcm','f_melt','E_del_Wh','Q_load_Wh','E_unmet_Wh','Q_coll_Wh','E_stored_kWh','T_top_max','T_pcm_max', ...
         'shield_w_s','shield_p_s','over_limit_s','n_sw','n_sp','n_viol','pump_frac','a_policy','a_cmd','margin','interlock','draw_kg', ...
         'GHI','T_amb','hod','sensors_ok','in_window','GHI_meas','Q_loss_Wh','Q_load_net_Wh','E_rec_kWh','Q_coll_J'};
for k = 1:numel(names), L.(names{k}) = zeros(n, 1); end
L.Tnodes = zeros(n, N); L.hnodes = zeros(n, N);
if keep, L.obs = zeros(n, 41, 'single'); end
win = ismember((0:23)', tw.window_hours);
mon = []; rec = []; stuckv = NaN; h0off = 0;
if isfield(opts, 'hour0'), h0off = opts.hour0; end      % restart: hours already run (keeps the monitor's clock continuous)
if isfield(opts, 'rec0'), rec = opts.rec0; end          % restart: kernel record of the hour before the start
if isfield(opts, 'mon0'), mon = opts.mon0; end          % restart: sensor-monitor memory
for t = 1:n
    w = W(t, :); I = w(2); Ta = w(3); hod = round(w(4));
    % ---- sensor chain (what the controller sees)
    gm = I;
    if noise_on > 0.5, gm = I * (1 + gsd * randn()); end
    if isfield(opts, 'fault') && ~isempty(opts.fault) && t >= opts.fault.t0 && t < opts.fault.t1
        switch opts.fault.kind
            case 'dead', gm = 0;
            case 'stuck'
                if isnan(stuckv), if gm > 20, stuckv = gm; else, stuckv = 650; end, end
                gm = stuckv;
            otherwise, gm = NaN;
        end
    else
        stuckv = NaN;
    end
    if blackout(t), gm = NaN; end
    nz = struct('tamb', 0, 'top', 0, 'bot', 0, 'mean', 0);
    if noise_on > 0.5
        nz.tamb = tsd * randn(); nz.top = tsd * randn(); nz.bot = tsd * randn(); nz.mean = tsd * randn();
    end
    [trusted, mon] = sensor_monitor(mon, t - 1 + h0off, gm, w(5));
    obs = build_obs(w, tw, K, gm, trusted, prev, T, rec, nz);
    [ap, mg] = dqn_policy(obs, tw, policy_mode);
    a = ap; if ~trusted, a = 1; end                       % fail-safe: B0 = ENABLE (shield still applies)
    [T, h, rec, sc] = pcm_plant_hour(I, Ta, hod, a, T, h, K);
    prev = a;
    L.T_top(t) = rec(1); L.T_bottom(t) = rec(20); L.T_mean(t) = rec(2); L.Tpcm(t) = rec(3); L.f_melt(t) = rec(4);
    L.E_del_Wh(t) = rec(12); L.Q_load_Wh(t) = rec(6); L.E_unmet_Wh(t) = rec(9); L.Q_coll_Wh(t) = rec(5);
    L.E_stored_kWh(t) = rec(18); L.T_top_max(t) = rec(14); L.T_pcm_max(t) = rec(15);
    L.shield_w_s(t) = sc(1); L.shield_p_s(t) = sc(2); L.over_limit_s(t) = sc(3);
    L.n_sw(t) = sc(4); L.n_sp(t) = sc(5); L.n_viol(t) = sc(6); L.pump_frac(t) = sc(7) / 3600; L.Q_coll_J(t) = sc(8);
    L.a_policy(t) = ap; L.a_cmd(t) = a; L.margin(t) = mg; L.interlock(t) = 2 * (~trusted);
    L.draw_kg(t) = rec(10); L.GHI(t) = I; L.T_amb(t) = Ta; L.hod(t) = hod; L.sensors_ok(t) = trusted;
    L.in_window(t) = win(hod + 1); L.GHI_meas(t) = gm;
    L.Q_loss_Wh(t) = rec(8); L.Q_load_net_Wh(t) = rec(21); L.E_rec_kWh(t) = rec(19);
    L.Tnodes(t, :) = T(:)'; L.hnodes(t, :) = h(:)';
    if keep, L.obs(t, :) = obs'; end
end
L.mon = mon; L.rec_end = rec; L.T_end = T; L.h_end = h; L.prev_end = prev;
end
