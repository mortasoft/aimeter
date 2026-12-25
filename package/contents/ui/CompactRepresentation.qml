/*
    SPDX-FileCopyrightText: 2026 mortasoft
    SPDX-License-Identifier: MIT
*/

import QtQuick
import QtQuick.Layouts

import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.components as PlasmaComponents3
import org.kde.kirigami as Kirigami

Item {
    id: compact

    property real percent: 0
    property real timePercent: -1
    property bool limited: false
    property bool hasData: false
    property bool hasError: false
    property bool loading: false
    property bool showText: true

    signal activated()

    readonly property bool vertical: Plasmoid.formFactor === PlasmaCore.Types.Vertical

    readonly property color accentColor: {
        if (hasError && !hasData) {
            return Kirigami.Theme.negativeTextColor;
        }
        if (limited || percent >= 85) {
            return Kirigami.Theme.negativeTextColor;
        }
        if (percent >= 60) {
            return Kirigami.Theme.neutralTextColor;
        }
        return Kirigami.Theme.positiveTextColor;
    }

    readonly property string displayText: {
        if (hasData) {
            return Math.round(percent) + "%";
        }
        if (loading) {
            return "…";
        }
        return hasError ? "!" : "--";
    }

    readonly property int gaugeSize: Math.round(Kirigami.Units.gridUnit * 1.3)

    implicitWidth: grid.implicitWidth
    implicitHeight: grid.implicitHeight
    Layout.minimumWidth: implicitWidth
    Layout.preferredWidth: implicitWidth
    Layout.minimumHeight: implicitHeight
    Layout.preferredHeight: implicitHeight

    GridLayout {
        id: grid
        anchors.centerIn: parent
        columns: compact.vertical ? 1 : (compact.showText ? 2 : 1)
        columnSpacing: Kirigami.Units.smallSpacing
        rowSpacing: 0

        RingGauge {
            Layout.alignment: Qt.AlignCenter
            Layout.preferredWidth: compact.gaugeSize
            Layout.preferredHeight: compact.gaugeSize
            value: compact.percent
            markerValue: compact.timePercent
            markerColor: Kirigami.Theme.textColor
            color: compact.accentColor
            trackColor: Qt.rgba(Kirigami.Theme.textColor.r, Kirigami.Theme.textColor.g, Kirigami.Theme.textColor.b, 0.22)
        }

        PlasmaComponents3.Label {
            visible: compact.showText
            Layout.alignment: Qt.AlignCenter
            text: compact.displayText
            color: compact.hasData ? compact.accentColor : (compact.hasError ? Kirigami.Theme.negativeTextColor : Kirigami.Theme.textColor)
            font.weight: Font.DemiBold
            font.pixelSize: compact.vertical
                ? Math.max(8, Math.round(Kirigami.Units.gridUnit * 0.58))
                : Math.round(Kirigami.Units.gridUnit * 0.78)
            opacity: compact.hasData ? 1.0 : 0.8
        }
    }

    MouseArea {
        anchors.fill: parent
        onClicked: compact.activated()
    }
}
