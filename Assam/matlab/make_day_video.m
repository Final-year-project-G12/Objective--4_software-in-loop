function make_day_video(regime, day, nDays, year)
%MAKE_DAY_VIDEO  Three-arm animated schematic of a few days of 2021: plain tank, PCM + B0 (released), PCM + DQN (benchmark), same weather,
% each arm from its own full-year state. Writes ../video/o4_three_arm_r<k>_day<d>_<year>.mp4. Schematic only: nothing is solved in 2-D or 3-D.
%   make_day_video(0)            the day on which the DQN arm bypasses most (as one_day_cycle), 2 days
%   make_day_video(0, 165, 2)
if nargin < 1 || isempty(regime), regime = 0; end
if nargin < 3 || isempty(nDays), nDays = 2; end
if nargin < 4 || isempty(year), year = 2021; end
here = fileparts(mfilename('fullpath')); addpath(here, fullfile(here, '..', '..', 'Common'));
tw = load_twin_params(twin_export_dir(regime), year); W = tw.wx.signals.values; Kp = tw.K; Kw = make_plain(tw.K);
Ls = {simulate_hours(tw, W, Kw, 1, 0, []), simulate_hours(tw, W, Kp, 1, 0, []), simulate_hours(tw, W, Kp, 0, 0, [])};
rows17 = find(W(:, 4) == 17);
if nargin < 2 || isempty(day)
    sd = round(linspace(15, 345, 12)); nb = zeros(size(sd));
    for i = 1:numel(sd), rr = rows17(sd(i)) - 17 + (0:23); nb(i) = sum(Ls{3}.a_cmd(rr) == 0); end
    [~, k] = max(nb); day = sd(k);
end
r0 = rows17(day) - 17; r = r0:r0 + 24 * nDays - 1;
S = cell(1, 3);
for a = 1:3
    f = fieldnames(Ls{a}); S{a} = struct();
    for j = 1:numel(f)
        v = Ls{a}.(f{j}); if isnumeric(v) && size(v, 1) == size(W, 1), S{a}.(f{j}) = v(r, :); end
    end
end
vdir = fullfile(here, '..', 'video'); if ~isfolder(vdir), mkdir(vdir); end
file = fullfile(vdir, sprintf('o4_three_arm_r%d_day%d_%d.mp4', regime, day, year));
animate_three_arm(S, file, sprintf('Assam regime %d, days %d-%d of %d: plain tank | PCM + B0 (released) | PCM + DQN (benchmark)', regime, day, day + nDays - 1, year), 3);
fprintf('[make_day_video] wrote %s\n', file);
end
