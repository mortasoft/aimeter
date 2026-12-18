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

PlasmoidItem {
    id: root

    // Estado por proveedor: { loading, result, error, updated, request, startedAt }
    property var state: ({
        opencode: { loading: false, result: null, error: "", updated: 0, request: "", startedAt: 0 },
        claude: { loading: false, result: null, error: "", updated: 0, request: "", startedAt: 0 },
        antigravity: { loading: false, result: null, error: "", updated: 0, request: "", startedAt: 0 }
    })
    property double nowMs: Date.now()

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

        var order = [];
        if (wanted === "average") {
            var total = 0;
            var count = 0;
            var anyLimited = false;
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
                    var ams = agroups[ag].meters || [];
                    for (var am = 0; am < ams.length; ++am) {
                        all.push(ams[am]);
                        if (metric === "max" || ams[am].window === metric) {
                            matching.push(ams[am]);
                        }
                    }
                }
                var acands = matching.length > 0 ? matching : all;
                var providerBest = null;
                for (var ac = 0; ac < acands.length; ++ac) {
                    if (!providerBest || acands[ac].percent > providerBest.percent) {
                        providerBest = acands[ac];
                    }
                }
                if (!providerBest) {
                    continue;
                }
                total += providerBest.percent;
                count += 1;
                if (providerBest.limited || providerBest.percent >= 100) {
                    anyLimited = true;
                }
            }
            if (count === 0) {
                return null;
            }
            var average = total / count;
            return {
                providerId: "average",
                providerTitle: i18n("Promedio de todos"),
                percent: average,
                limited: anyLimited || average >= 100,
                window: metric,
                key: "average",
                providerCount: count
            };
        }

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
                var ms = groups[g].meters || [];
                for (var m = 0; m < ms.length; ++m) {
                    if (metric === "max" || ms[m].window === metric) {
                        candidates.push(ms[m]);
                    }
                }
            }
            if (candidates.length === 0 && metric !== "max") {
                // La ventana pedida no existe para este proveedor: usar la más consumida.
                for (var g2 = 0; g2 < groups.length; ++g2) {
                    var ms2 = groups[g2].meters || [];
                    for (var m2 = 0; m2 < ms2.length; ++m2) {
                        candidates.push(ms2[m2]);
                    }
                }
            }
            for (var c = 0; c < candidates.length; ++c) {
                var cand = candidates[c];
                if (!best || cand.percent > best.percent) {
                    best = {
                        providerId: id,
                        providerTitle: res.title || id,
                        percent: cand.percent,
                        limited: !!cand.limited || cand.percent >= 100,
                        window: cand.window,
                        key: cand.key
                    };
                }
            }
            if (best && wanted !== "max" && id === wanted) {
                break;
            }
        }
        return best;
    }

    preferredRepresentation: Plasmoid.formFactor === PlasmaCore.Types.Planar ? fullRepresentation : null

    Plasmoid.icon: "speedometer"
    Plasmoid.title: i18n("Cuotas de IA")
    Plasmoid.status: root.anyLimited ? PlasmaCore.Types.RequiresAttentionStatus : PlasmaCore.Types.ActiveStatus

    toolTipMainText: i18n("Cuotas de IA")
    toolTipSubText: {
        var lines = [];
        if (Plasmoid.configuration.enableOpencode) {
            lines = lines.concat(root.providerTooltipLines("opencode", i18n("OpenCode")));
        }
        if (Plasmoid.configuration.enableClaude) {
            lines = lines.concat(root.providerTooltipLines("claude", i18n("Claude")));
        }
        if (Plasmoid.configuration.enableAntigravity) {
            lines = lines.concat(root.providerTooltipLines("antigravity", i18n("Antigravity")));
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
        onRefreshRequested: root.fetchAll()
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

    function shellQuote(value) {
        return "'" + String(value).replace(/'/g, "'\\''") + "'";
    }

    function helperPath() {
        var url = Qt.resolvedUrl("../scripts/quotas.py").toString();
        if (url.indexOf("file://") === 0) {
            return decodeURIComponent(url.substring(7));
        }
        if (url.indexOf("file:") === 0) {
            return decodeURIComponent(url.substring(5));
        }
        return decodeURIComponent(url);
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
        var script = root.shellQuote(root.helperPath());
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
