function obs = build_obs(w, tw, K, gm, trusted, prev, Tn, rec, nz)
%BUILD_OBS  The 41-field observation of Objective 3 (src/control/env.py::AssamO3Env._obs, o3_config.OBS_FIELDS), same order.
%
%   w        the weather row of the hour about to be decided (tw.wx.signals.values layout)
%   gm       GHI as the controller sees it (noisy / faulted; NaN = no data)      trusted   sensor monitor verdict
%   prev     action applied the previous hour                                    Tn        node temperatures after the previous hour
%   rec      kernel record of the previous hour ([] before the first hour)       nz        struct of temperature-sensor noise draws
% Fixed physical scalings, no fitted scaler. PCM temperature and melt fraction are the simulator state ("estimated", not sensed).
% With an untrusted sensor stream the forecast block and the D+1 terms are zero and the validity flag is 0 (as in env.py).
lh = w(4); doy = w(6); cs = w(5); tamb = w(3);
top = Tn(end); bot = Tn(1); tmean = sum(Tn(:) .* K.m_w(:)) / sum(K.m_w);
if isempty(rec), tp = top; fm = 0; tpmax = top; else, tp = rec(3); fm = rec(4); tpmax = rec(15); end
if trusted
    fmean = w(7:12)'; q10_3 = w(13); q90_3 = w(14); q10_6 = w(15); q90_6 = w(16);
    dpl = w(17); dpl_ghi = w(18) / 10; dpl_unc = tw.params.obs_constants.dplus1_unc; valid = 1;
else
    fmean = zeros(6, 1); q10_3 = 0; q90_3 = 0; q10_6 = 0; q90_6 = 0; dpl = 0; dpl_ghi = 0; dpl_unc = 0; valid = 0;
end
dem = tw.sched; h1 = mod(round(lh), 24);
d_next = dem(mod(h1 + 1, 24) + 1);
d_6 = mean(dem(mod(h1 + (1:6), 24) + 1));
if ~isfinite(gm), gm_obs = 0; else, gm_obs = gm; end
if cs > 50, kc = gm_obs / max(cs, 1e-9); else, kc = 0; end
oh = zeros(4, 1); oh(tw.regime + 1) = 1;
P = K.P;
v = [sin(2*pi*lh/24); cos(2*pi*lh/24); sin(2*pi*doy/365); cos(2*pi*doy/365); ...
     gm_obs/1000; cs/1000; kc; (tamb + nz.tamb)/40; ...
     (top + nz.top)/80; (bot + nz.bot)/80; (tmean + nz.mean)/80; tp/80; fm; ...
     double(prev); (72 - top)/10; (62 - tpmax)/10; P(3)/40; ...
     d_next; d_6; ...
     fmean/1000; q10_3/1000; q90_3/1000; q10_6/1000; q90_6/1000; ...
     dpl; dpl_ghi; dpl_unc; valid; double(trusted); ...
     oh; P(9)/100; sum(K.n_caps)/1000; 0.030/0.05];
obs = single(min(max(v, -10), 10));
end
