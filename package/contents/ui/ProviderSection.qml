/*
    SPDX-FileCopyrightText: 2026 mortasoft
    SPDX-License-Identifier: MIT
*/

import QtQuick
import QtQuick.Layouts

import org.kde.plasma.components as PlasmaComponents3
import org.kde.kirigami as Kirigami

import "historyUtils.js" as HistoryUtils

ColumnLayout {
    id: section

    property string providerId: ""
    property string title: ""
    property string iconSource: "speedometer"
    property var providerState: null
    property double nowMs: Date.now()
    property var historySeries: null
    property string historyRange: "24h"
    property bool showTimeIndicator: true

    readonly property var result: providerState && providerState.result ? providerState.result : null
    readonly property bool loading: providerState ? !!providerState.loading : false
    readonly property string error: providerState ? (providerState.error || "") : ""
    readonly property double updated: providerState ? (providerState.updated || 0) : 0
    readonly property var groups: result && result.groups ? result.groups : []
    readonly property var budgets: result && result.budgets ? result.budgets : []

    readonly property int meterCount: {
        var total = 0;
        for (var i = 0; i < groups.length; ++i) {
            total += (groups[i].meters || []).length;
        }
        return total;
    }
    readonly property bool hasData: meterCount > 0 || budgets.length > 0

    readonly property string accountLine: {
        if (!result) {
            return "";
        }
        var parts = [];
        if (result.account) {
            parts.push(result.account);
        }
        if (result.plan) {
            parts.push(result.plan);
        }
        return parts.join("  ·  ");
    }

    spacing: Kirigami.Units.smallSpacing

    function meterLabel(meter) {
        if (meter.label) {
            return meter.label;
        }
        if (meter.window === "5h") {
            return i18n("Límite de 5 horas");
        }
        if (meter.window === "weekly") {
            return i18n("Límite semanal");
        }
        if (meter.window === "monthly") {
            return i18n("Límite mensual");
        }
        return i18n("Cuota");
    }

    function groupLabel(name) {
        if (!name) {
            return "";
        }
        if (name === "Gemini Models") {
            return i18n("Modelos Gemini");
        }
        if (name === "Claude and GPT models") {
            return i18n("Modelos Claude y GPT");
        }
        return name;
    }

    function formatReset(ms) {
        if (!ms) {
            return "";
        }
        var diff = ms - nowMs;
        if (diff <= 0) {
            return i18n("ahora");
        }
        var mins = Math.ceil(diff / 60000);
        var days = Math.floor(mins / 1440);
        var hours = Math.floor((mins % 1440) / 60);
        var minutes = mins % 60;
        if (days > 0) {
            return i18n("%1 d %2 h", days, hours);
        }
        if (hours > 0) {
            return i18n("%1 h %2 min", hours, minutes);
        }
        return i18n("%1 min", minutes);
    }

    function formatDateTime(ms) {
        if (!ms) {
            return "";
        }
        return Qt.formatDateTime(new Date(ms), "dd MMM, HH:mm");
    }

    function formatUpdated(ms) {
        if (!ms) {
            return "";
        }
        return Qt.formatTime(new Date(ms), "HH:mm:ss");
    }

    function historyFor(key, range) {
        if (!section.historySeries || !key) {
            return [];
        }
        var entry = section.historySeries[key];
        if (!entry) {
            return [];
        }
        var points = entry[range];
        return points ? points : [];
    }

    function meterHistory(meter, groupName, range) {
        return historyFor(HistoryUtils.meterKey(section.providerId, groupName, meter.key || ""), range);
    }

    function budgetHistory(budget, range) {
        return historyFor(HistoryUtils.budgetKey(section.providerId, budget.key || ""), range);
    }

    function usageButtonText() {
        return providerId === "opencode" ? i18n("Abrir consola") : i18n("Ver uso");
    }

    // Cabecera del proveedor
    RowLayout {
        Layout.fillWidth: true
        spacing: Kirigami.Units.smallSpacing

        Kirigami.Icon {
            Layout.alignment: Qt.AlignTop
            Layout.preferredWidth: Kirigami.Units.iconSizes.smallMedium
            Layout.preferredHeight: Kirigami.Units.iconSizes.smallMedium
            source: section.iconSource
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 0

            PlasmaComponents3.Label {
                Layout.fillWidth: true
                text: section.title
                font.bold: true
                elide: Text.ElideRight
            }

            PlasmaComponents3.Label {
                Layout.fillWidth: true
                visible: text.length > 0
                text: section.accountLine
                font: Kirigami.Theme.smallFont
                opacity: 0.7
                elide: Text.ElideRight
            }
        }
    }

    Kirigami.InlineMessage {
        Layout.fillWidth: true
        visible: section.error.length > 0
        type: section.hasData ? Kirigami.MessageType.Warning : Kirigami.MessageType.Error
        text: section.error
        showCloseButton: false
    }

    RowLayout {
        Layout.fillWidth: true
        spacing: Kirigami.Units.smallSpacing
        visible: section.loading && !section.hasData && section.error.length === 0

        PlasmaComponents3.BusyIndicator {
            Layout.preferredWidth: Kirigami.Units.iconSizes.small
            Layout.preferredHeight: Kirigami.Units.iconSizes.small
            running: parent.visible
        }

        PlasmaComponents3.Label {
            Layout.fillWidth: true
            text: i18n("Consultando cuota…")
            opacity: 0.8
        }
    }

    // Grupos y ventanas de cuota
    Repeater {
        model: section.groups
        delegate: ColumnLayout {
            id: groupColumn

            readonly property string groupName: modelData.name || ""
            readonly property var groupMeters: modelData.meters || []

            Layout.fillWidth: true
            spacing: Math.max(2, Math.round(Kirigami.Units.smallSpacing / 2))
            visible: groupMeters.length > 0

            PlasmaComponents3.Label {
                Layout.fillWidth: true
                visible: text.length > 0
                text: section.groupLabel(groupColumn.groupName)
                font.bold: true
                opacity: 0.85
                elide: Text.ElideRight
            }

            Repeater {
                model: groupColumn.groupMeters
                delegate: MeterRow {
                    Layout.fillWidth: true
                    label: section.meterLabel(modelData)
                    window: modelData.window || ""
                    showTimeIndicator: section.showTimeIndicator
                    percent: modelData.percent
                    limited: modelData.limited
                    resetsAt: modelData.resetsAt || 0
                    nowMs: section.nowMs
                    historyRange: section.historyRange
                    history24: section.meterHistory(modelData, groupColumn.groupName, "24h")
                    history7d: section.meterHistory(modelData, groupColumn.groupName, "7d")
                    resetText: modelData.resetsAt > 0
                        ? i18n("Se reinicia en %1 (%2)", section.formatReset(modelData.resetsAt), section.formatDateTime(modelData.resetsAt))
                        : ""
                }
            }
        }
    }

    // Presupuestos de Console (solo OpenCode Go)
    Rectangle {
        Layout.fillWidth: true
        Layout.topMargin: Kirigami.Units.smallSpacing
        Layout.bottomMargin: Kirigami.Units.smallSpacing / 2
        implicitHeight: 1
        visible: section.budgets.length > 0
        color: Qt.rgba(Kirigami.Theme.textColor.r, Kirigami.Theme.textColor.g, Kirigami.Theme.textColor.b, 0.15)
    }

    PlasmaComponents3.Label {
        Layout.fillWidth: true
        visible: section.budgets.length > 0
        text: i18n("Presupuestos de OpenCode Console")
        font.bold: true
        opacity: 0.85
    }

    Repeater {
        model: section.budgets
        delegate: MeterRow {
            Layout.fillWidth: true
            label: modelData.index > 1
                ? i18n("Presupuesto de Console #%1", modelData.index)
                : i18n("Presupuesto de Console")
            window: "monthly"
            showTimeIndicator: section.showTimeIndicator
            percent: modelData.percent
            limited: modelData.limited
            resetsAt: modelData.resetsAt || 0
            nowMs: section.nowMs
            historyRange: section.historyRange
            history24: section.budgetHistory(modelData, "24h")
            history7d: section.budgetHistory(modelData, "7d")
            valueText: "$" + modelData.spent.toFixed(2) + " / $" + modelData.limit.toFixed(2)
            extraText: modelData.limited || modelData.percent >= 100
                ? i18n("Límite alcanzado")
                : i18n("%1% usado", Math.round(modelData.percent))
            resetText: modelData.resetsAt > 0
                ? i18n("Se renueva en %1 (%2)", section.formatReset(modelData.resetsAt), section.formatDateTime(modelData.resetsAt))
                : ""
        }
    }

    // Pie del proveedor
    RowLayout {
        Layout.fillWidth: true
        Layout.topMargin: Kirigami.Units.smallSpacing / 2
        spacing: Kirigami.Units.smallSpacing
        visible: section.hasData

        PlasmaComponents3.Label {
            Layout.fillWidth: true
            text: section.loading
                ? i18n("Actualizando…")
                : (section.updated > 0 ? i18n("Última actualización: %1", section.formatUpdated(section.updated)) : "")
            font: Kirigami.Theme.smallFont
            opacity: 0.65
            elide: Text.ElideRight
        }

        PlasmaComponents3.Button {
            visible: !!section.result && !!section.result.usageUrl && section.result.usageUrl.length > 0
            text: section.usageButtonText()
            icon.name: "external-link"
            onClicked: Qt.openUrlExternally(section.result.usageUrl)
        }
    }
}
