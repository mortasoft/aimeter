/*
    SPDX-FileCopyrightText: 2026 mortasoft
    SPDX-License-Identifier: MIT
*/

import QtQuick
import QtQuick.Layouts

import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.plasma5support as P5Support
import org.kde.kirigami as Kirigami
import org.kde.notification

import "historyUtils.js" as HistoryUtils

PlasmoidItem {
    id: root

    // Estado por proveedor: { loading, result, error, updated, request, startedAt }
    property var state: ({
        opencode: { loading: false, result: null, error: "", updated: 0, request: "", startedAt: 0 },
        claude: { loading: false, result: null, error: "", updated: 0, request: "", startedAt: 0 },
        antigravity: { loading: false, result: null, error: "", updated: 0, request: "", startedAt: 0 }
    })
    property double nowMs: Date.now()
    property var historySeries: ({})
    property bool historyLoading: false
    property bool historyReloadPending: false
    property var tokenStats: null
    property bool tokenStatsLoading: false
    property string tokenStatsError: ""
    property var notifiedMeters: ({})

    readonly property bool anyLoading: state.opencode.loading || state.claude.loading || state.antigravity.loading
    readonly property bool anyError: state.opencode.error.length > 0 || state.claude.error.length > 0 || state.antigravity.error.length > 0

    readonly property bool anyLimited: {
        var ids = ["opencode", "claude", "antigravity"];
        for (var i = 0; i < ids.length; ++i) {
            var st = root.state[ids[i]];
            var res = st ? st.result : null;
            if (!res) {
                continue;
            }
            var groups = res.groups || [];
            for (var g = 0; g < groups.length; ++g) {
                var meters = groups[g].meters || [];
                for (var m = 0; m < meters.length; ++m) {
                    if (meters[m].limited || meters[m].percent >= 100) {
                        return true;
                    }
                }
            }
            var budgets = res.budgets || [];
            for (var b = 0; b < budgets.length; ++b) {
                if (budgets[b].limited || budgets[b].percent >= 100) {
                    return true;
                }
            }
        }
        return false;
    }

    // Selecciona la métrica que se muestra en el indicador del panel.
    readonly property var compactSelection: {
        var wanted = Plasmoid.configuration.compactProvider || "max";
        var metric = wanted === "max" ? "max" : (Plasmoid.configuration.compactMetric || "max");

        var enabledIds = [];
        if (Plasmoid.configuration.enableOpencode) {
            enabledIds.push("opencode");
        }
        if (Plasmoid.configuration.enableClaude) {
            enabledIds.push("claude");
        }
        if (Plasmoid.configuration.enableAntigravity) {
            enabledIds.push("antigravity");
        }

        if (wanted === "average") {
            var total = 0;
            var count = 0;
            var anyLimited = false;
            var details = [];
            for (var a = 0; a < enabledIds.length; ++a) {
                var aid = enabledIds[a];
                var ast = root.state[aid];
                var ares = ast ? ast.result : null;
                if (!ares) {
                    continue;
                }
                var agroups = ares.groups || [];
                var matching = [];
                var all = [];
                for (var ag = 0; ag < agroups.length; ++ag) {
                    var agName = agroups[ag].name || "";
                    var ams = agroups[ag].meters || [];
                    for (var am = 0; am < ams.length; ++am) {
                        var item = { meter: ams[am], groupName: agName };
                        all.push(item);
                        if (metric === "max" || ams[am].window === metric) {
                            matching.push(item);
                        }
                    }
                }
                var acands = matching.length > 0 ? matching : all;
                var providerBest = null;
                for (var ac = 0; ac < acands.length; ++ac) {
                    if (!providerBest || acands[ac].meter.percent > providerBest.meter.percent) {
                        providerBest = acands[ac];
                    }
                }
                if (!providerBest) {
                    continue;
                }
                var pm = providerBest.meter;
                var ptitle = ares.title || aid;
                total += pm.percent;
                count += 1;
                var plimited = !!pm.limited || pm.percent >= 100;
                if (plimited) {
                    anyLimited = true;
                }
                details.push({
                    providerId: aid,
                    providerTitle: ptitle,
                    percent: pm.percent,
                    limited: plimited,
                    window: pm.window,
                    key: pm.key,
                    shortLabel: pm.shortLabel || "",
                    label: pm.label || "",
                    resetsAt: pm.resetsAt || 0,
                    historyKey: HistoryUtils.meterKey(aid, providerBest.groupName, pm.key || "")
                });
            }
            if (count === 0) {
                return null;
            }
            var average = total / count;
            return {
                mode: "average",
                providerId: "average",
                providerTitle: i18n("Promedio de todos"),
                percent: average,
                limited: anyLimited || average >= 100,
                window: metric,
                key: "average",
                providerCount: count,
                details: details
            };
        }

        var order = [];
        if (wanted !== "max" && enabledIds.indexOf(wanted) !== -1) {
            order.push(wanted);
        }
        for (var i = 0; i < enabledIds.length; ++i) {
            if (order.indexOf(enabledIds[i]) === -1) {
                order.push(enabledIds[i]);
            }
        }

        var best = null;
        for (var p = 0; p < order.length; ++p) {
            var id = order[p];
            var st = root.state[id];
            var res = st ? st.result : null;
            if (!res) {
                continue;
            }
            var groups = res.groups || [];
            var candidates = [];
            for (var g = 0; g < groups.length; ++g) {
                var gName = groups[g].name || "";
                var ms = groups[g].meters || [];
                for (var m = 0; m < ms.length; ++m) {
                    if (metric === "max" || ms[m].window === metric) {
                        candidates.push({ meter: ms[m], groupName: gName });
                    }
                }
            }
            if (candidates.length === 0 && metric !== "max") {
                // La ventana pedida no existe para este proveedor: usar la más consumida.
                for (var g2 = 0; g2 < groups.length; ++g2) {
                    var gName2 = groups[g2].name || "";
                    var ms2 = groups[g2].meters || [];
                    for (var m2 = 0; m2 < ms2.length; ++m2) {
                        candidates.push({ meter: ms2[m2], groupName: gName2 });
                    }
                }
            }
            for (var c = 0; c < candidates.length; ++c) {
                var cand = candidates[c].meter;
                if (!best || cand.percent > best.percent) {
                    best = {
                        mode: wanted === "max" ? "max" : "provider",
                        providerId: id,
                        providerTitle: res.title || id,
                        percent: cand.percent,
                        limited: !!cand.limited || cand.percent >= 100,
                        window: cand.window,
                        key: cand.key,
                        shortLabel: cand.shortLabel || "",
                        label: cand.label || "",
                        resetsAt: cand.resetsAt || 0,
                        historyKey: HistoryUtils.meterKey(id, candidates[c].groupName, cand.key || "")
                    };
                }
            }
            if (best && wanted !== "max" && id === wanted) {
                break;
            }
        }
        return best;
    }

    readonly property real compactTimePercent: {
        if (!Plasmoid.configuration.showTimeIndicator || !root.compactSelection) {
            return -1;
        }
        var sel = root.compactSelection;
        if (sel.mode === "average") {
            var details = sel.details || [];
            var total = 0;
            var count = 0;
            for (var i = 0; i < details.length; ++i) {
                var tpAvg = HistoryUtils.timeProgress(details[i].window, details[i].resetsAt || 0, root.nowMs);
                if (tpAvg) {
                    total += tpAvg.percent;
                    count += 1;
                }
            }
            return count > 0 ? total / count : -1;
        }
        var tp = HistoryUtils.timeProgress(sel.window, sel.resetsAt || 0, root.nowMs);
        return tp ? tp.percent : -1;
    }

    preferredRepresentation: Plasmoid.formFactor === PlasmaCore.Types.Planar ? fullRepresentation : null

    Plasmoid.icon: "speedometer"
    Plasmoid.title: i18n("Cuotas de IA")
    Plasmoid.status: root.anyLimited ? PlasmaCore.Types.RequiresAttentionStatus : PlasmaCore.Types.ActiveStatus

    toolTipMainText: i18n("Cuotas de IA")
    toolTipSubText: {
        var compactLines = root.compactTooltipLines();
        var providerLines = [];
        if (Plasmoid.configuration.enableOpencode) {
            providerLines = providerLines.concat(root.providerTooltipLines("opencode", i18n("OpenCode")));
        }
        if (Plasmoid.configuration.enableClaude) {
            providerLines = providerLines.concat(root.providerTooltipLines("claude", i18n("Claude")));
        }
        if (Plasmoid.configuration.enableAntigravity) {
            providerLines = providerLines.concat(root.providerTooltipLines("antigravity", i18n("Antigravity")));
        }
        var lines = [];
        if (compactLines.length > 0 && providerLines.length > 0) {
            lines = compactLines.concat([""]).concat(providerLines);
        } else if (providerLines.length > 0) {
            lines = providerLines;
        } else {
            lines = compactLines;
        }
        if (lines.length === 0) {
            if (root.anyLoading) {
                return i18n("Consultando cuotas…");
            }
            return i18n("Sin datos de cuota");
        }
        return lines.join("\n");
    }

    compactRepresentation: CompactRepresentation {
        percent: root.compactSelection ? root.compactSelection.percent : 0
        timePercent: root.compactTimePercent
        limited: root.compactSelection ? root.compactSelection.limited : false
        hasData: root.compactSelection !== null
        hasError: root.anyError
        loading: root.anyLoading
        showText: Plasmoid.configuration.showCompactText
        onActivated: root.expanded = !root.expanded
    }

    fullRepresentation: FullRepresentation {
        providerStates: root.state
        enableOpencode: Plasmoid.configuration.enableOpencode
        enableClaude: Plasmoid.configuration.enableClaude
        enableAntigravity: Plasmoid.configuration.enableAntigravity
        loadingAll: root.anyLoading
        nowMs: root.nowMs
        historySeries: root.historySeries
        showTimeIndicator: Plasmoid.configuration.showTimeIndicator
        showTokenStats: Plasmoid.configuration.showTokenStats
        tokenStats: root.tokenStats
        tokenStatsLoading: root.tokenStatsLoading
        tokenStatsError: root.tokenStatsError
        onRefreshRequested: root.fetchAll()
        onTokenStatsRequested: root.loadTokenStats()
    }

    Timer {
        id: refreshTimer
        interval: Math.max(15, Plasmoid.configuration.refreshInterval) * 1000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: root.fetchAll()
    }

    Timer {
        id: clockTimer
        interval: 15000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: root.nowMs = Date.now()
    }

    Timer {
        id: watchdogTimer
        interval: 5000
        running: true
        repeat: true
        onTriggered: root.checkTimeouts()
    }

    Timer {
        id: historyReloadTimer
        interval: 1500
        running: false
        repeat: false
        onTriggered: root.loadHistory()
    }

    Notification {
        id: quotaNotification
        componentName: "plasma_applet_org.mortasoft.opencodequota"
        eventId: "quotaThreshold"
        iconName: "speedometer"
        autoDelete: false
    }

    P5Support.DataSource {
        id: executable
        engine: "executable"
        connectedSources: []

        onNewData: function(source, data) {
            executable.disconnectSource(source);
            var id = root.providerForSource(source);
            if (!id) {
                return;
            }
            root.handleResult(id, data["stdout"] || "", data["stderr"] || "", data["exit code"]);
        }
    }

    P5Support.DataSource {
        id: historyExec
        engine: "executable"
        connectedSources: []

        onNewData: function(source, data) {
            historyExec.disconnectSource(source);
            root.historyLoading = false;
            var text = String(data["stdout"] || "").trim();
            if (text !== "") {
                try {
                    var parsed = JSON.parse(text);
                    if (parsed && parsed.ok && parsed.series && typeof parsed.series === "object") {
                        root.historySeries = parsed.series;
                    }
                } catch (e) {
                    // El historial es opcional; si falla se mantiene el anterior.
                }
            }
            if (root.historyReloadPending) {
                root.historyReloadPending = false;
                root.loadHistory();
            }
        }
    }

    P5Support.DataSource {
        id: tokenStatsExec
        engine: "executable"
        connectedSources: []

        onNewData: function(source, data) {
            tokenStatsExec.disconnectSource(source);
            root.tokenStatsLoading = false;
            var text = String(data["stdout"] || "").trim();
            if (text === "") {
                root.tokenStatsError = i18n("No se pudieron cargar las estadísticas de tokens.");
                return;
            }
            try {
                var parsed = JSON.parse(text);
                if (parsed && parsed.ok) {
                    root.tokenStats = parsed;
                    root.tokenStatsError = "";
                } else {
                    root.tokenStatsError = parsed && parsed.error
                        ? String(parsed.error)
                        : i18n("No se pudieron cargar las estadísticas de tokens.");
                }
            } catch (e) {
                root.tokenStatsError = i18n("Respuesta no válida de estadísticas de tokens.");
            }
        }
    }

    function shellQuote(value) {
        return "'" + String(value).replace(/'/g, "'\\''") + "'";
    }

    function helperPath(fileName) {
        var name = fileName || "quotas.py";
        var url = Qt.resolvedUrl("../scripts/" + name).toString();
        if (url.indexOf("file://") === 0) {
            return decodeURIComponent(url.substring(7));
        }
        if (url.indexOf("file:") === 0) {
            return decodeURIComponent(url.substring(5));
        }
        return decodeURIComponent(url);
    }

    function loadHistory() {
        if (root.historyLoading) {
            root.historyReloadPending = true;
            return;
        }
        root.historyLoading = true;
        var script = root.shellQuote(root.helperPath("quota_history.py"));
        historyExec.connectSource("timeout 20s python3 " + script + " read");
    }

    function loadTokenStats() {
        if (!Plasmoid.configuration.showTokenStats || root.tokenStatsLoading) {
            return;
        }
        root.tokenStatsLoading = true;
        var script = root.shellQuote(root.helperPath("token_stats.py"));
        tokenStatsExec.connectSource("timeout 20s python3 " + script);
    }

    function historyPoints(seriesKey, range) {
        if (!root.historySeries || !seriesKey) {
            return [];
        }
        var entry = root.historySeries[seriesKey];
        if (!entry) {
            return [];
        }
        var points = entry[range || "24h"];
        return points ? points : [];
    }

    function formatDuration(ms) {
        if (ms <= 0) {
            return i18n("ahora");
        }
        var mins = Math.ceil(ms / 60000);
        if (mins < 60) {
            return i18n("%1 min", mins);
        }
        var hours = Math.floor(mins / 60);
        var remMins = mins % 60;
        if (hours < 24) {
            return remMins > 0 ? i18n("%1 h %2 min", hours, remMins) : i18n("%1 h", hours);
        }
        var days = Math.floor(hours / 24);
        var remHours = hours % 24;
        return remHours > 0 ? i18n("%1 d %2 h", days, remHours) : i18n("%1 d", days);
    }

    function historyEtaText(seriesKey, percent, resetsAt) {
        var points = root.historyPoints(seriesKey, "24h");
        var eta = HistoryUtils.estimateEta(points, percent, resetsAt, root.nowMs);
        if (!eta) {
            return "";
        }
        if (eta.etaMs <= 0) {
            return i18n("Ritmo: +%1%/h · límite alcanzado", eta.rate.toFixed(1));
        }
        if (!eta.beforeReset) {
            return i18n("Ritmo: +%1%/h · no alcanzará el límite antes del reinicio", eta.rate.toFixed(1));
        }
        return i18n("Ritmo: +%1%/h · límite en ~%2", eta.rate.toFixed(1), root.formatDuration(eta.etaMs));
    }

    function compactTooltipLines() {
        var sel = root.compactSelection;
        if (!sel) {
            return [];
        }
        var lines = [];
        var meterRef = {
            window: sel.window,
            shortLabel: sel.shortLabel || "",
            label: sel.label || ""
        };
        if (sel.mode === "average") {
            var parts = [];
            var details = sel.details || [];
            for (var i = 0; i < details.length; ++i) {
                parts.push(details[i].providerTitle + " " + Math.round(details[i].percent) + "%");
            }
            var line = i18n("Global (promedio): %1%", Math.round(sel.percent));
            if (parts.length > 0) {
                line += " · " + parts.join(" · ");
            }
            lines.push(line);
        } else if (sel.mode === "max") {
            lines.push(i18n("Global (máx.): %1%", Math.round(sel.percent))
                + " · " + sel.providerTitle + " · " + root.windowShortLabel(meterRef));
        } else {
            lines.push(i18n("Panel: %1%", Math.round(sel.percent))
                + " · " + sel.providerTitle + " · " + root.windowShortLabel(meterRef));
        }
        if (sel.historyKey) {
            var eta = root.historyEtaText(sel.historyKey, sel.percent, sel.resetsAt || 0);
            if (eta.length > 0) {
                lines.push(eta);
            }
        }
        return lines;
    }

    function notificationsAllowed(id) {
        if (!Plasmoid.configuration.notificationsEnabled) {
            return false;
        }
        if (id === "opencode") {
            return Plasmoid.configuration.notifyOpencode !== false;
        }
        if (id === "claude") {
            return Plasmoid.configuration.notifyClaude !== false;
        }
        if (id === "antigravity") {
            return Plasmoid.configuration.notifyAntigravity !== false;
        }
        return false;
    }

    function notificationThreshold() {
        var value = Number(Plasmoid.configuration.notifyThreshold);
        if (!isFinite(value) || value <= 0) {
            value = 80;
        }
        return Math.max(1, Math.min(100, Math.round(value)));
    }

    function checkMeterNotification(map, key, label, percent, limited, resetsAt, threshold, triggered) {
        var value = Number(percent) || 0;
        var isLimit = !!limited || value >= 100;
        var level = isLimit ? 100 : (value >= threshold ? threshold : 0);
        var entry = map[key];
        if (entry) {
            var resetChanged = resetsAt > 0 && entry.resetsAt > 0
                && Math.abs(resetsAt - entry.resetsAt) > 1000;
            if (value < threshold || resetChanged) {
                delete map[key];
                entry = null;
            }
        }
        if (level <= 0) {
            return;
        }
        var text = isLimit
            ? i18n("%1: %2% (límite alcanzado)", label, Math.round(value))
            : i18n("%1: %2%", label, Math.round(value));
        if (!entry) {
            map[key] = { level: level, resetsAt: resetsAt || 0 };
            triggered.push({ limited: isLimit, text: text });
        } else if (level > entry.level) {
            entry.level = level;
            if (resetsAt > 0) {
                entry.resetsAt = resetsAt;
            }
            triggered.push({ limited: isLimit, text: text });
        } else if (entry.resetsAt <= 0 && resetsAt > 0) {
            entry.resetsAt = resetsAt;
        }
    }

    function evaluateNotifications(id, res) {
        if (!res || !res.ok || !root.notificationsAllowed(id)) {
            return;
        }
        var threshold = root.notificationThreshold();
        var map = root.notifiedMeters || {};
        var triggered = [];
        var currentKeys = {};
        var providerTitle = res.title || id;

        var groups = res.groups || [];
        for (var g = 0; g < groups.length; ++g) {
            var groupName = groups[g].name || "";
            var meters = groups[g].meters || [];
            for (var m = 0; m < meters.length; ++m) {
                var meter = meters[m];
                var key = "notify:" + id + ":" + groupName + ":" + (meter.key || "");
                currentKeys[key] = true;
                var label = root.windowShortLabel(meter);
                if (groupName.length > 0) {
                    label = root.shortGroupLabel(groupName) + " · " + label;
                }
                root.checkMeterNotification(
                    map, key, label, meter.percent, meter.limited,
                    meter.resetsAt || 0, threshold, triggered);
            }
        }

        var budgets = res.budgets || [];
        for (var b = 0; b < budgets.length; ++b) {
            var budget = budgets[b];
            var budgetKey = "notify:" + id + ":budget:" + (budget.key || "");
            currentKeys[budgetKey] = true;
            var budgetLabel = budget.index > 1
                ? i18n("Presupuesto de Console #%1", budget.index)
                : i18n("Presupuesto de Console");
            root.checkMeterNotification(
                map, budgetKey, budgetLabel, budget.percent, budget.limited,
                budget.resetsAt || 0, threshold, triggered);
        }

        var prefix = "notify:" + id + ":";
        for (var existing in map) {
            if (existing.indexOf(prefix) === 0 && !currentKeys[existing]) {
                delete map[existing];
            }
        }
        root.notifiedMeters = map;

        if (triggered.length === 0) {
            return;
        }
        var lines = [];
        var anyLimit = false;
        for (var t = 0; t < triggered.length; ++t) {
            if (triggered[t].limited) {
                anyLimit = true;
            }
            lines.push(triggered[t].text);
        }
        quotaNotification.title = anyLimit
            ? i18n("Límite de cuota alcanzado: %1", providerTitle)
            : i18n("Cuota alta: %1", providerTitle);
        quotaNotification.text = lines.join("\n");
        quotaNotification.sendEvent();
    }

    function isEnabled(id) {
        if (id === "opencode") {
            return !!Plasmoid.configuration.enableOpencode;
        }
        if (id === "claude") {
            return !!Plasmoid.configuration.enableClaude;
        }
        if (id === "antigravity") {
            return !!Plasmoid.configuration.enableAntigravity;
        }
        return false;
    }

    function providerCommand(id) {
        var script = root.shellQuote(root.helperPath("quotas.py"));
        if (id === "opencode") {
            var bin = (Plasmoid.configuration.opencodeBin || "opencode").trim() || "opencode";
            return "timeout 30s python3 " + script + " opencode --bin " + root.shellQuote(bin);
        }
        if (id === "claude") {
            var credentials = (Plasmoid.configuration.claudeCredentials || "~/.claude/.credentials.json").trim() || "~/.claude/.credentials.json";
            return "timeout 30s python3 " + script + " claude --credentials " + root.shellQuote(credentials);
        }
        if (id === "antigravity") {
            var agy = (Plasmoid.configuration.antigravityBin || "").trim();
            return "timeout 30s python3 " + script + " antigravity --bin " + root.shellQuote(agy);
        }
        return "";
    }

    function patchProvider(id, patch) {
        var next = {};
        for (var key in root.state) {
            if (key === id) {
                var merged = {};
                var current = root.state[key] || {};
                for (var ck in current) {
                    merged[ck] = current[ck];
                }
                for (var pk in patch) {
                    merged[pk] = patch[pk];
                }
                next[key] = merged;
            } else {
                next[key] = root.state[key];
            }
        }
        root.state = next;
    }

    function providerForSource(source) {
        var ids = ["opencode", "claude", "antigravity"];
        for (var i = 0; i < ids.length; ++i) {
            var st = root.state[ids[i]];
            if (st && st.loading && st.request === source) {
                return ids[i];
            }
        }
        return "";
    }

    function fetchProvider(id, force) {
        var current = root.state[id];
        if (!current || current.loading) {
            return;
        }
        if (!force && !root.isEnabled(id)) {
            return;
        }
        var cmd = root.providerCommand(id);
        if (!cmd) {
            return;
        }
        root.patchProvider(id, { loading: true, request: cmd, startedAt: Date.now(), error: "" });
        executable.connectSource(cmd);
    }

    function fetchAll() {
        root.fetchProvider("opencode");
        root.fetchProvider("claude");
        root.fetchProvider("antigravity");
        root.loadTokenStats();
    }

    function checkTimeouts() {
        var now = Date.now();
        var ids = ["opencode", "claude", "antigravity"];
        for (var i = 0; i < ids.length; ++i) {
            var id = ids[i];
            var st = root.state[id];
            if (!st || !st.loading || !(st.startedAt > 0)) {
                continue;
            }
            if (now - st.startedAt > 40000) {
                if (st.request) {
                    executable.disconnectSource(st.request);
                }
                root.patchProvider(id, {
                    loading: false,
                    request: "",
                    startedAt: 0,
                    error: i18n("La consulta de cuota tardó demasiado y se canceló.")
                });
            }
        }
    }

    function handleResult(id, stdout, stderr, exitCode) {
        var text = String(stdout || "").trim();
        var errText = String(stderr || "").trim();

        var parsed = null;
        if (text !== "") {
            try {
                parsed = JSON.parse(text);
            } catch (e) {
                parsed = null;
            }
        }

        if (parsed && typeof parsed === "object") {
            if (parsed.ok) {
                root.patchProvider(id, {
                    loading: false,
                    request: "",
                    startedAt: 0,
                    result: parsed,
                    error: parsed.error ? String(parsed.error) : "",
                    updated: Date.now()
                });
                root.evaluateNotifications(id, parsed);
                historyReloadTimer.restart();
            } else {
                root.patchProvider(id, {
                    loading: false,
                    request: "",
                    startedAt: 0,
                    error: parsed.error ? String(parsed.error) : i18n("No se pudo consultar la cuota.")
                });
            }
            return;
        }

        if (exitCode === 124) {
            root.patchProvider(id, {
                loading: false,
                request: "",
                startedAt: 0,
                error: i18n("Tiempo de espera agotado al consultar la cuota.")
            });
        } else if (text === "") {
            var detail = errText.length > 0 ? errText : i18n("código %1", exitCode);
            root.patchProvider(id, {
                loading: false,
                request: "",
                startedAt: 0,
                error: i18n("No se pudo consultar la cuota: %1", detail.slice(0, 300))
            });
        } else {
            root.patchProvider(id, {
                loading: false,
                request: "",
                startedAt: 0,
                error: i18n("Respuesta no válida: %1", (errText || text).slice(0, 200))
            });
        }
    }

    function windowShortLabel(meter) {
        if (meter.shortLabel) {
            return meter.shortLabel;
        }
        if (meter.window === "5h") {
            return i18n("5 h");
        }
        if (meter.window === "weekly") {
            return i18n("Semanal");
        }
        if (meter.window === "monthly") {
            return i18n("Mensual");
        }
        return meter.label || i18n("Cuota");
    }

    function shortGroupLabel(name) {
        if (name === "Gemini Models") {
            return i18n("Gemini");
        }
        if (name === "Claude and GPT models") {
            return i18n("Claude/GPT");
        }
        return name;
    }

    function providerTooltipLines(id, label) {
        var st = root.state[id];
        if (!st) {
            return [];
        }
        var res = st.result;
        if (res && res.groups && res.groups.length > 0) {
            var lines = [];
            var groups = res.groups;
            for (var g = 0; g < groups.length; ++g) {
                var grp = groups[g];
                var ms = grp.meters || [];
                var parts = [];
                for (var m = 0; m < ms.length; ++m) {
                    var meter = ms[m];
                    var s = root.windowShortLabel(meter) + ": " + Math.round(meter.percent) + "%";
                    if (meter.limited || meter.percent >= 100) {
                        s += " (" + i18n("límite alcanzado") + ")";
                    }
                    parts.push(s);
                }
                if (parts.length === 0) {
                    continue;
                }
                if (groups.length > 1) {
                    lines.push("  " + (root.shortGroupLabel(grp.name) || label) + " · " + parts.join(" · "));
                } else {
                    lines.push(label + ": " + parts.join(" · "));
                }
            }
            if (lines.length > 0) {
                return lines;
            }
        }
        if (st.loading) {
            return [label + ": " + i18n("consultando…")];
        }
        if (st.error && st.error.length > 0) {
            return [label + ": " + i18n("error")];
        }
        return [];
    }

    Component.onCompleted: {
        // Migración: las versiones anteriores guardaban OpenCode/Mensual como
        // selección inicial del panel, por lo que el indicador ignoraba al
        // resto de proveedores. Si siguen esos valores de fábrica, pasar al
        // máximo global entre todos los proveedores activos.
        if ((Plasmoid.configuration.compactSelectionVersion || 0) < 1) {
            var oldProvider = Plasmoid.configuration.compactProvider;
            var oldMetric = Plasmoid.configuration.compactMetric;
            if ((!oldProvider || oldProvider === "opencode")
                && (!oldMetric || oldMetric === "monthly")) {
                Plasmoid.configuration.compactProvider = "max";
                Plasmoid.configuration.compactMetric = "max";
            }
            Plasmoid.configuration.compactSelectionVersion = 1;
        }

        root.loadHistory();
        root.loadTokenStats();

        Plasmoid.configuration.valueChanged.connect(function(key, value) {
            if (key === "enableOpencode") {
                if (value) {
                    root.fetchProvider("opencode", true);
                }
            } else if (key === "enableClaude") {
                if (value) {
                    root.fetchProvider("claude", true);
                }
            } else if (key === "enableAntigravity") {
                if (value) {
                    root.fetchProvider("antigravity", true);
                }
            } else if (key === "opencodeBin") {
                root.fetchProvider("opencode");
            } else if (key === "claudeCredentials") {
                root.fetchProvider("claude");
            } else if (key === "antigravityBin") {
                root.fetchProvider("antigravity");
            }
        });
    }
}
