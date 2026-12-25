/*
    SPDX-FileCopyrightText: 2026 mortasoft
    SPDX-License-Identifier: MIT
*/

import QtQuick
import QtQuick.Layouts

import org.kde.plasma.components as PlasmaComponents3
import org.kde.kirigami as Kirigami

ColumnLayout {
    id: view

    property var tokenStats: null
    property bool loading: false
    property string error: ""
    property bool enableOpencode: true
    property bool enableClaude: true
    property bool enableAntigravity: true
    property string selectedRange: "7d"

    readonly property var rangeData: {
        if (!tokenStats || !tokenStats.ranges) {
            return null;
        }
        return tokenStats.ranges[selectedRange] || null;
    }

    readonly property var opencodeData: {
        if (!enableOpencode || !rangeData || !rangeData.providers) {
            return null;
        }
        return rangeData.providers.opencode || null;
    }

    readonly property var claudeData: {
        if (!enableClaude || !rangeData || !rangeData.providers) {
            return null;
        }
        return rangeData.providers.claude || null;
    }

    readonly property var activeProviders: {
        var list = [];
        if (opencodeData) {
            list.push({ id: "opencode", title: "OpenCode Go", icon: "speedometer", data: opencodeData });
        }
        if (claudeData) {
            list.push({ id: "claude", title: "Claude", icon: "utilities-terminal", data: claudeData });
        }
        return list;
    }

    readonly property var combinedTotals: {
        var out = {
            total: 0,
            input: 0,
            output: 0,
            reasoning: 0,
            cache: 0,
            cost: 0,
            messages: 0,
            sessions: 0
        };
        for (var i = 0; i < activeProviders.length; ++i) {
            var t = activeProviders[i].data.totals;
            if (!t) {
                continue;
            }
            out.total += Number(t.total) || 0;
            out.input += Number(t.input) || 0;
            out.output += (Number(t.output) || 0) + (Number(t.reasoning) || 0);
            out.reasoning += Number(t.reasoning) || 0;
            out.cache += Number(t.cache) || 0;
            out.cost += Number(t.cost) || 0;
            out.messages += Number(t.messages) || 0;
            out.sessions += Number(t.sessions) || 0;
        }
        return out;
    }

    readonly property var combinedBuckets: {
        if (activeProviders.length === 0) {
            return [];
        }
        var first = activeProviders[0].data.buckets || [];
        var merged = [];
        for (var i = 0; i < first.length; ++i) {
            var item = {
                label: first[i].label || "",
                total: 0,
                input: 0,
                output: 0,
                cache: 0,
                cost: 0
            };
            for (var p = 0; p < activeProviders.length; ++p) {
                var bs = activeProviders[p].data.buckets || [];
                var b = bs[i];
                if (!b) {
                    continue;
                }
                item.total += Number(b.total) || 0;
                item.input += Number(b.input) || 0;
                item.output += Number(b.output) || 0;
                item.cache += Number(b.cache) || 0;
                item.cost += Number(b.cost) || 0;
            }
            merged.push(item);
        }
        return merged;
    }

    function formatTokens(n) {
        var v = Number(n) || 0;
        if (v >= 1e9) {
            return (v / 1e9).toFixed(2) + "B";
        }
        if (v >= 1e6) {
            return (v / 1e6).toFixed(1) + "M";
        }
        if (v >= 1e3) {
            return (v / 1e3).toFixed(1) + "k";
        }
        return String(Math.round(v));
    }

    function formatCost(c) {
        var v = Number(c) || 0;
        if (v <= 0) {
            return "$0.00";
        }
        if (v < 0.01) {
            return "<$0.01";
        }
        return "$" + v.toFixed(2);
    }

    function formatUpdated(ms) {
        if (!ms) {
            return "";
        }
        return Qt.formatTime(new Date(ms), "HH:mm:ss");
    }

    spacing: Kirigami.Units.smallSpacing

    // Selector de periodo
    RowLayout {
        Layout.fillWidth: true
        spacing: Math.max(2, Math.round(Kirigami.Units.smallSpacing / 2))

        PlasmaComponents3.ToolButton {
            Layout.fillWidth: true
            text: i18n("Hoy")
            checkable: true
            checked: view.selectedRange === "today"
            onClicked: view.selectedRange = "today"
        }

        PlasmaComponents3.ToolButton {
            Layout.fillWidth: true
            text: i18n("7 días")
            checkable: true
            checked: view.selectedRange === "7d"
            onClicked: view.selectedRange = "7d"
        }

        PlasmaComponents3.ToolButton {
            Layout.fillWidth: true
            text: i18n("30 días")
            checkable: true
            checked: view.selectedRange === "30d"
            onClicked: view.selectedRange = "30d"
        }
    }

    Kirigami.InlineMessage {
        Layout.fillWidth: true
        visible: view.error.length > 0
        type: view.rangeData ? Kirigami.MessageType.Warning : Kirigami.MessageType.Error
        text: view.error
        showCloseButton: false
    }

    RowLayout {
        Layout.fillWidth: true
        spacing: Kirigami.Units.smallSpacing
        visible: view.loading && !view.rangeData

        PlasmaComponents3.BusyIndicator {
            Layout.preferredWidth: Kirigami.Units.iconSizes.small
            Layout.preferredHeight: Kirigami.Units.iconSizes.small
            running: parent.visible
        }

        PlasmaComponents3.Label {
            Layout.fillWidth: true
            text: i18n("Calculando estadísticas de tokens…")
            opacity: 0.8
        }
    }

    // Resumen global combinado
    ColumnLayout {
        Layout.fillWidth: true
        visible: view.rangeData !== null && view.activeProviders.length > 0
        spacing: 2

        RowLayout {
            Layout.fillWidth: true
            spacing: Kirigami.Units.smallSpacing

            PlasmaComponents3.Label {
                Layout.fillWidth: true
                text: i18n("%1 tokens", view.formatTokens(view.combinedTotals.total))
                font.bold: true
                font.pointSize: Kirigami.Theme.defaultFont.pointSize + 2
                elide: Text.ElideRight
            }

            PlasmaComponents3.Label {
                text: "~" + view.formatCost(view.combinedTotals.cost)
                font.bold: true
                color: Kirigami.Theme.highlightColor
            }
        }

        PlasmaComponents3.Label {
            Layout.fillWidth: true
            text: i18n(
                "Entrada: %1  ·  Salida: %2  ·  Caché: %3",
                view.formatTokens(view.combinedTotals.input),
                view.formatTokens(view.combinedTotals.output),
                view.formatTokens(view.combinedTotals.cache)
            )
            font: Kirigami.Theme.smallFont
            opacity: 0.78
            wrapMode: Text.Wrap
        }

        PlasmaComponents3.Label {
            Layout.fillWidth: true
            text: i18n(
                "%1 sesiones  ·  %2 mensajes",
                view.combinedTotals.sessions,
                view.combinedTotals.messages
            )
            font: Kirigami.Theme.smallFont
            opacity: 0.65
        }
    }

    TokenBarChart {
        Layout.fillWidth: true
        Layout.preferredHeight: Math.round(Kirigami.Units.gridUnit * 3.8)
        visible: view.rangeData !== null && view.combinedBuckets.length > 0
        buckets: view.combinedBuckets
        barColor: Kirigami.Theme.highlightColor
    }

    // Desglose por proveedor
    Repeater {
        model: view.activeProviders
        delegate: ColumnLayout {
            id: providerBlock

            readonly property var pData: modelData.data
            readonly property var pTotals: pData.totals || {}
            readonly property var pModels: pData.models || []
            readonly property real pOut: (Number(pTotals.output) || 0) + (Number(pTotals.reasoning) || 0)
            readonly property real pTotal: Number(pTotals.total) || 0

            Layout.fillWidth: true
            spacing: Math.max(2, Math.round(Kirigami.Units.smallSpacing / 2))

            Rectangle {
                Layout.fillWidth: true
                Layout.topMargin: Kirigami.Units.smallSpacing / 2
                Layout.bottomMargin: Kirigami.Units.smallSpacing / 2
                implicitHeight: 1
                color: Qt.rgba(Kirigami.Theme.textColor.r, Kirigami.Theme.textColor.g, Kirigami.Theme.textColor.b, 0.15)
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: Kirigami.Units.smallSpacing

                Kirigami.Icon {
                    Layout.preferredWidth: Kirigami.Units.iconSizes.small
                    Layout.preferredHeight: Kirigami.Units.iconSizes.small
                    source: modelData.icon
                }

                PlasmaComponents3.Label {
                    Layout.fillWidth: true
                    text: modelData.title
                    font.bold: true
                    elide: Text.ElideRight
                }

                PlasmaComponents3.Label {
                    text: view.formatTokens(providerBlock.pTotal) + " · ~" + view.formatCost(providerBlock.pTotals.cost || 0)
                    font.pointSize: Kirigami.Theme.smallFont.pointSize
                    font.bold: true
                }
            }

            PlasmaComponents3.Label {
                Layout.fillWidth: true
                visible: providerBlock.pTotal > 0
                text: i18n(
                    "E: %1 · S: %2 · C: %3 · %4 ses. · %5 msg.",
                    view.formatTokens(providerBlock.pTotals.input || 0),
                    view.formatTokens(providerBlock.pOut),
                    view.formatTokens(providerBlock.pTotals.cache || 0),
                    providerBlock.pTotals.sessions || 0,
                    providerBlock.pTotals.messages || 0
                )
                font: Kirigami.Theme.smallFont
                opacity: 0.7
                wrapMode: Text.Wrap
            }

            PlasmaComponents3.Label {
                Layout.fillWidth: true
                visible: providerBlock.pTotal <= 0
                text: i18n("Sin uso registrado en este periodo.")
                font: Kirigami.Theme.smallFont
                opacity: 0.6
            }

            Repeater {
                model: providerBlock.pModels
                delegate: ColumnLayout {
                    readonly property real modelTotal: Number(modelData.total) || 0
                    readonly property real share: providerBlock.pTotal > 0 ? Math.min(1, modelTotal / providerBlock.pTotal) : 0

                    Layout.fillWidth: true
                    spacing: 1

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Kirigami.Units.smallSpacing

                        PlasmaComponents3.Label {
                            Layout.fillWidth: true
                            text: modelData.model || ""
                            font: Kirigami.Theme.smallFont
                            elide: Text.ElideRight
                            opacity: 0.9
                        }

                        PlasmaComponents3.Label {
                            text: view.formatTokens(modelTotal) + " (" + Math.round(share * 100) + "%)"
                            font: Kirigami.Theme.smallFont
                            opacity: 0.75
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: Math.max(4, Math.round(Kirigami.Units.gridUnit * 0.22))
                        radius: height / 2
                        color: Qt.rgba(Kirigami.Theme.textColor.r, Kirigami.Theme.textColor.g, Kirigami.Theme.textColor.b, 0.12)

                        Rectangle {
                            anchors.left: parent.left
                            anchors.top: parent.top
                            anchors.bottom: parent.bottom
                            width: parent.width * share
                            radius: parent.radius
                            color: Kirigami.Theme.highlightColor
                        }
                    }
                }
            }
        }
    }

    PlasmaComponents3.Label {
        Layout.fillWidth: true
        Layout.topMargin: Kirigami.Units.smallSpacing / 2
        visible: view.enableAntigravity
        text: i18n("Antigravity no expone estadísticas de tokens.")
        font: Kirigami.Theme.smallFont
        opacity: 0.65
        wrapMode: Text.Wrap
    }

    PlasmaComponents3.Label {
        Layout.fillWidth: true
        visible: view.rangeData !== null && view.activeProviders.length === 0 && !view.enableAntigravity
        text: i18n("No hay proveedores compatibles activados para mostrar tokens.")
        font: Kirigami.Theme.smallFont
        opacity: 0.7
        wrapMode: Text.Wrap
    }

    PlasmaComponents3.Label {
        Layout.fillWidth: true
        visible: !!view.tokenStats && !!view.tokenStats.updatedAt
        text: view.loading
            ? i18n("Actualizando…")
            : i18n("Actualizado: %1 · Estimación API local", view.formatUpdated(view.tokenStats ? view.tokenStats.updatedAt : 0))
        font: Kirigami.Theme.smallFont
        opacity: 0.6
        elide: Text.ElideRight
    }
}
