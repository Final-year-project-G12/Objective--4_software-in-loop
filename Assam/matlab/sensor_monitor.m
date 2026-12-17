function [trusted, s] = sensor_monitor(s, hour_index, ghi, cs)
%SENSOR_MONITOR  Plausibility / stale-data monitor of Objective 3 (src/control/safety.py::SensorMonitor), line for line.
%
%   s = [] on the first call. hour_index is 0-based (episode-relative), ghi = NaN means no data, cs = clear-sky GHI.
%   Flags: missing/NaN (stale), out of range (< -5 or > 1500), stuck (same non-zero reading, > 20 W/m2, for 3 hours),
%   dead (reading <= 1 W/m2 for 2 hours while clear-sky > 300 W/m2). After a flag the monitor stays in fail-safe for 3 hours
%   (HOLD_H) after the last bad sample. In fail-safe the controller returns B0 = ENABLE; the in-kernel shield still applies.
%   trusted = true when the sample stream may be used.
GHI_MAX = 1500; STUCK_H = 3; DEAD_H = 2; HOLD_H = 3;
if isempty(s), s = struct('hist', [], 'cs', [], 'fail_until', -1, 'reason', ''); end
bad = '';
if ~isfinite(ghi)
    bad = 'stale_or_missing';
elseif ghi < -5 || ghi > GHI_MAX
    bad = 'out_of_range';
end
if ~isempty(bad), s.hist(end + 1) = NaN; else, s.hist(end + 1) = ghi; end
h = s.hist;
if isempty(bad) && numel(h) >= STUCK_H && ghi > 20 && all(abs(h(end - STUCK_H + 1:end) - ghi) < 1e-9)
    bad = 'stuck';
end
s.cs(end + 1) = cs;
if isempty(bad) && numel(s.cs) >= DEAD_H
    if all(s.cs(end - DEAD_H + 1:end) > 300) && all(h(end - DEAD_H + 1:end) <= 1.0)
        bad = 'dead';
    end
end
if ~isempty(bad)
    s.fail_until = hour_index + HOLD_H; s.reason = bad;
end
trusted = hour_index >= s.fail_until;
end
