.pragma library

function meterKey(providerId, groupName, meterKey) {
    return String(providerId || "") + ":" + String(groupName || "") + ":" + String(meterKey || "");
}

function budgetKey(providerId, key) {
    return String(providerId || "") + "::budget:" + String(key || "");
}

function estimateEta(points, currentPercent, resetsAt, nowMs) {
    if (!points || points.length < 2) {
        return null;
    }

    var last = points[points.length - 1];
    var lastT = Number(last[0]);
    var lastP = Number(last[1]);
    if (!isFinite(lastT) || !isFinite(lastP)) {
        return null;
    }

    var minLookback = 10 * 60 * 1000;
    var maxLookback = 3 * 60 * 60 * 1000;
    var ref = null;
    for (var i = 0; i < points.length - 1; ++i) {
        var t = Number(points[i][0]);
        var dt = lastT - t;
        if (dt < minLookback || dt > maxLookback) {
            continue;
        }
        if (!ref || t < Number(ref[0])) {
            ref = points[i];
        }
    }

    if (!ref) {
        var first = points[0];
        var firstT = Number(first[0]);
        var span = lastT - firstT;
        if (span >= 2 * 60 * 1000 && span <= maxLookback) {
            ref = first;
        } else {
            return null;
        }
    }

    var spanMs = lastT - Number(ref[0]);
    if (spanMs <= 0) {
        return null;
    }
    var delta = lastP - Number(ref[1]);
    if (delta <= 0.2) {
        return null;
    }
    var ratePerHour = delta / (spanMs / 3600000);
    if (!(ratePerHour > 0.05)) {
        return null;
    }

    var current = currentPercent;
    if (current === undefined || current === null) {
        current = lastP;
    }
    current = Number(current);
    if (!isFinite(current)) {
        current = lastP;
    }

    var remaining = Math.max(0, 100 - current);
    if (remaining <= 0.0001) {
        return { rate: ratePerHour, etaMs: 0, beforeReset: true };
    }

    var etaMs = (remaining / ratePerHour) * 3600000;
    var now = nowMs !== undefined && nowMs !== null ? Number(nowMs) : Date.now();
    var resetMs = Number(resetsAt) || 0;
    var beforeReset = resetMs <= 0 || (now + etaMs) < resetMs;
    return { rate: ratePerHour, etaMs: etaMs, beforeReset: beforeReset };
}

function windowDurationMs(windowType, resetsAt) {
    if (windowType === "5h") {
        return 5 * 60 * 60 * 1000;
    }
    if (windowType === "weekly") {
        return 7 * 24 * 60 * 60 * 1000;
    }
    if (windowType === "monthly") {
        var resetMs = Number(resetsAt) || 0;
        if (resetMs > 0) {
            var resetDate = new Date(resetMs);
            var year = resetDate.getUTCFullYear();
            var month = resetDate.getUTCMonth();
            var targetYear = month === 0 ? year - 1 : year;
            var targetMonth = month === 0 ? 11 : month - 1;
            var daysInPrevMonth = new Date(Date.UTC(targetYear, targetMonth + 1, 0)).getUTCDate();
            var clampedDay = Math.min(resetDate.getUTCDate(), daysInPrevMonth);
            var startMs = Date.UTC(
                targetYear,
                targetMonth,
                clampedDay,
                resetDate.getUTCHours(),
                resetDate.getUTCMinutes(),
                resetDate.getUTCSeconds(),
                resetDate.getUTCMilliseconds()
            );
            var span = resetMs - startMs;
            if (span > 0) {
                return span;
            }
        }
        return 30 * 24 * 60 * 60 * 1000;
    }
    return 0;
}

function timeProgress(windowType, resetsAt, nowMs) {
    var resetMs = Number(resetsAt) || 0;
    if (resetMs <= 0) {
        return null;
    }
    var durationMs = windowDurationMs(windowType, resetMs);
    if (durationMs <= 0) {
        return null;
    }
    var now = (nowMs !== undefined && nowMs !== null) ? Number(nowMs) : Date.now();
    var remainingMs = Math.max(0, resetMs - now);
    var elapsedMs = Math.max(0, Math.min(durationMs, durationMs - (resetMs - now)));
    var percent = Math.max(0, Math.min(100, (elapsedMs / durationMs) * 100));
    return {
        percent: percent,
        elapsedMs: elapsedMs,
        durationMs: durationMs,
        remainingMs: remainingMs
    };
}
