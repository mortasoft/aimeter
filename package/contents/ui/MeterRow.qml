/*
    SPDX-FileCopyrightText: 2026 mortasoft
    SPDX-License-Identifier: MIT
*/

import QtQuick
import QtQuick.Layouts

import org.kde.plasma.components as PlasmaComponents3
import org.kde.kirigami as Kirigami

ColumnLayout {
    id: row

    property string label: ""
    property real percent: 0
    property bool limited: false
    property string resetText: ""
    property string valueText: ""
    property string extraText: ""

    readonly property real clampedPercent: Math.max(0, Math.min(100, percent))
    readonly property int remaining: Math.max(0, Math.round(100 - clampedPercent))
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
        return parts.join("  ·  ");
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

    Rectangle {
        Layout.fillWidth: true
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

    PlasmaComponents3.Label {
        Layout.fillWidth: true
        visible: text.length > 0
        text: row.detailText
        font: Kirigami.Theme.smallFont
        opacity: 0.7
        wrapMode: Text.Wrap
    }
}
