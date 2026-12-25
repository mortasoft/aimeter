/*
    SPDX-FileCopyrightText: 2026 mortasoft
    SPDX-License-Identifier: MIT
*/

import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC

import org.kde.plasma.components as PlasmaComponents3
import org.kde.kirigami as Kirigami

import "historyUtils.js" as HistoryUtils

ColumnLayout {
    id: row

    property string label: ""
    property real percent: 0
    property bool limited: false
    property string resetText: ""
    property string valueText: ""
    property string extraText: ""
    property var history24: []
    property var history7d: []
    property string historyRange: "24h"
    property string window: ""
    property bool showTimeIndicator: true
    property double resetsAt: 0
    property double nowMs: Date.now()

    readonly property real clampedPercent: Math.max(0, Math.min(100, percent))
    readonly property int remaining: Math.max(0, Math.round(100 - clampedPercent))
    readonly property var timeInfo: showTimeIndicator ? HistoryUtils.timeProgress(window, resetsAt, nowMs) : null
    readonly property bool hasTimeIndicator: timeInfo !== null
    readonly property real timePercent: hasTimeIndicator ? timeInfo.percent : -1
    readonly property string timeTooltipText: {
        if (!row.hasTimeIndicator) {
            return "";
        }
        var timePct = Math.round(row.timePercent);
        var usagePct = Math.round(row.clampedPercent);
        var delta = usagePct - timePct;
        var paceStr = delta > 0
            ? i18n("+%1% sobre ritmo", delta)
            : (delta < 0 ? i18n("%1% bajo ritmo", delta) : i18n("en ritmo"));
        return i18n(
            "Tiempo transcurrido: %1% (%2 / %3) · Uso: %4% (%5)",
            timePct,
            row.formatElapsed(row.timeInfo.elapsedMs),
            row.formatDuration(row.timeInfo.durationMs),
            usagePct,
            paceStr
        );
    }
    readonly property var sparkPoints: historyRange === "7d" ? history7d : history24
    readonly property var eta: HistoryUtils.estimateEta(history24, percent, resetsAt, nowMs)
    readonly property string etaText: {
        if (row.limited || row.percent >= 100 || !row.eta) {
            return "";
        }
        if (!row.eta.beforeReset) {
            return i18n("No alcanzará el límite antes del reinicio");
        }
        return i18n("Al ritmo actual, límite en ~%1", row.formatDuration(row.eta.etaMs));
    }
    readonly property color barColor: {
        if (limited || clampedPercent >= 100 || clampedPercent >= 85) {
            return Kirigami.Theme.negativeTextColor;
        }
        if (clampedPercent >= 60) {
            return Kirigami.Theme.neutralTextColor;
        }
        return Kirigami.Theme.positiveTextColor;
    }
    readonly property string detailText: {
        var parts = [];
        if (extraText.length > 0) {
            parts.push(extraText);
        } else if (!limited && clampedPercent < 100) {
            parts.push(i18n("Disponible: %1%", remaining));
        }
        if (resetText.length > 0) {
            parts.push(resetText);
        }
        if (row.etaText.length > 0) {
            parts.push(row.etaText);
        }
        return parts.join("  ·  ");
    }

    function formatElapsed(ms) {
        if (ms <= 0) {
            return i18n("0 min");
        }
        if (ms < 60000) {
            return i18n("<1 min");
        }
        return row.formatDuration(ms);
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

    spacing: Math.max(2, Math.round(Kirigami.Units.smallSpacing / 2))

    RowLayout {
        Layout.fillWidth: true
        spacing: Kirigami.Units.smallSpacing

        PlasmaComponents3.Label {
            Layout.fillWidth: true
            text: row.label
            font.bold: true
            elide: Text.ElideRight
        }

        Sparkline {
            visible: row.sparkPoints && row.sparkPoints.length >= 2
            Layout.preferredWidth: Math.round(Kirigami.Units.gridUnit * 3)
            Layout.preferredHeight: Math.round(Kirigami.Units.gridUnit * 1.1)
            points: row.sparkPoints
            lineColor: row.barColor
            spanMs: row.historyRange === "7d"
                ? 7 * 24 * 60 * 60 * 1000
                : 24 * 60 * 60 * 1000
        }

        PlasmaComponents3.Label {
            text: {
                if (row.valueText.length > 0) {
                    return row.valueText;
                }
                if (row.limited || row.clampedPercent >= 100) {
                    return i18n("Límite alcanzado");
                }
                return i18n("%1% usado", Math.round(row.clampedPercent));
            }
            color: row.barColor
            font.bold: true
        }
    }

    Item {
        Layout.fillWidth: true
        implicitHeight: track.implicitHeight + 6

        Rectangle {
            id: track
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            implicitHeight: Math.max(6, Math.round(Kirigami.Units.gridUnit * 0.4))
            radius: height / 2
            color: Qt.rgba(Kirigami.Theme.textColor.r, Kirigami.Theme.textColor.g, Kirigami.Theme.textColor.b, 0.14)

            Rectangle {
                anchors.left: parent.left
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                width: parent.width * (row.clampedPercent / 100)
                radius: parent.radius
                color: row.barColor

                Behavior on width {
                    NumberAnimation {
                        duration: 250
                        easing.type: Easing.OutCubic
                    }
                }
            }
        }

        Rectangle {
            visible: row.hasTimeIndicator
            width: 4
            height: track.height + 6
            radius: 1.5
            anchors.verticalCenter: track.verticalCenter
            x: Math.max(0, Math.min(parent.width - width, parent.width * (row.timePercent / 100) - width / 2))
            color: Qt.rgba(Kirigami.Theme.backgroundColor.r, Kirigami.Theme.backgroundColor.g, Kirigami.Theme.backgroundColor.b, 0.75)

            Behavior on x {
                NumberAnimation {
                    duration: 250
                    easing.type: Easing.OutCubic
                }
            }

            Rectangle {
                anchors.centerIn: parent
                width: 2
                height: parent.height - 2
                radius: 1
                color: Kirigami.Theme.textColor
                opacity: 0.95
            }
        }

        MouseArea {
            id: barHover
            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.NoButton

            QQC.ToolTip {
                text: row.timeTooltipText
                visible: barHover.containsMouse && row.hasTimeIndicator && row.timeTooltipText.length > 0
                delay: 250
            }
        }
    }

    PlasmaComponents3.Label {
        Layout.fillWidth: true
        visible: text.length > 0
        text: row.detailText
        font: Kirigami.Theme.smallFont
        opacity: 0.7
        wrapMode: Text.Wrap
    }
}
