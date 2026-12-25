/*
    SPDX-FileCopyrightText: 2026 mortasoft
    SPDX-License-Identifier: MIT
*/

import QtQuick
import QtQuick.Controls as QQC

import org.kde.kirigami as Kirigami

Item {
    id: chart

    property var buckets: []
    property color barColor: Kirigami.Theme.highlightColor
    property int hoveredIndex: -1

    readonly property int labelHeight: Math.round(Kirigami.Theme.smallFont.pixelSize > 0 ? Kirigami.Theme.smallFont.pixelSize * 1.4 : 13)
    readonly property string tooltipText: {
        if (hoveredIndex < 0 || !buckets || hoveredIndex >= buckets.length) {
            return "";
        }
        var b = buckets[hoveredIndex];
        if (!b) {
            return "";
        }
        var cost = Number(b.cost) || 0;
        var costStr = cost <= 0 ? "$0.00" : (cost < 0.01 ? "<$0.01" : "$" + cost.toFixed(2));
        return i18n("%1 · %2 tokens · ~%3", b.label || "", chart.formatTokens(b.total || 0), costStr);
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

    implicitHeight: Math.round(Kirigami.Units.gridUnit * 3.8)

    onBucketsChanged: canvas.requestPaint()
    onBarColorChanged: canvas.requestPaint()
    onHoveredIndexChanged: canvas.requestPaint()
    onWidthChanged: canvas.requestPaint()
    onHeightChanged: canvas.requestPaint()

    Canvas {
        id: canvas
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.bottom: labelsRow.top
        anchors.bottomMargin: 2
        antialiasing: true

        onPaint: {
            var ctx = getContext("2d");
            ctx.clearRect(0, 0, width, height);

            var data = chart.buckets || [];
            var count = data.length;
            if (count === 0 || width <= 0 || height <= 0) {
                return;
            }

            var maxVal = 0;
            for (var i = 0; i < count; ++i) {
                var val = Number(data[i].total) || 0;
                if (val > maxVal) {
                    maxVal = val;
                }
            }

            var gap = count > 18 ? 2 : 3;
            var totalGap = gap * Math.max(0, count - 1);
            var barW = Math.max(2, (width - totalGap) / count);
            var step = (width - barW) / Math.max(1, count - 1);

            for (var j = 0; j < count; ++j) {
                var v = Number(data[j].total) || 0;
                var x = count === 1 ? (width - barW) / 2 : j * step;
                var isHovered = (j === chart.hoveredIndex);

                // Track tenue para cada barra
                ctx.fillStyle = Qt.rgba(
                    Kirigami.Theme.textColor.r,
                    Kirigami.Theme.textColor.g,
                    Kirigami.Theme.textColor.b,
                    isHovered ? 0.16 : 0.08
                );
                ctx.fillRect(x, 0, barW, height);

                if (v > 0 && maxVal > 0) {
                    var h = Math.max(2, (v / maxVal) * height);
                    var y = height - h;
                    ctx.fillStyle = isHovered
                        ? chart.barColor
                        : Qt.rgba(chart.barColor.r, chart.barColor.g, chart.barColor.b, 0.78);
                    ctx.fillRect(x, y, barW, h);
                }
            }
        }
    }

    Item {
        id: labelsRow
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        height: chart.labelHeight
        visible: chart.buckets && chart.buckets.length > 0

        Text {
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            text: (chart.buckets && chart.buckets.length > 0) ? (chart.buckets[0].label || "") : ""
            font: Kirigami.Theme.smallFont
            color: Kirigami.Theme.textColor
            opacity: 0.6
        }

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.verticalCenter: parent.verticalCenter
            visible: chart.buckets && chart.buckets.length >= 3
            text: (chart.buckets && chart.buckets.length >= 3)
                ? (chart.buckets[Math.floor((chart.buckets.length - 1) / 2)].label || "")
                : ""
            font: Kirigami.Theme.smallFont
            color: Kirigami.Theme.textColor
            opacity: 0.6
        }

        Text {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            visible: chart.buckets && chart.buckets.length >= 2
            text: (chart.buckets && chart.buckets.length >= 2)
                ? (chart.buckets[chart.buckets.length - 1].label || "")
                : ""
            font: Kirigami.Theme.smallFont
            color: Kirigami.Theme.textColor
            opacity: 0.6
        }
    }

    MouseArea {
        id: hoverArea
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.NoButton

        onPositionChanged: function(mouse) {
            var count = chart.buckets ? chart.buckets.length : 0;
            if (count === 0 || width <= 0) {
                chart.hoveredIndex = -1;
                return;
            }
            var idx = Math.floor((mouse.x / width) * count);
            chart.hoveredIndex = Math.max(0, Math.min(count - 1, idx));
        }

        onExited: {
            chart.hoveredIndex = -1;
        }

        QQC.ToolTip {
            text: chart.tooltipText
            visible: hoverArea.containsMouse && chart.hoveredIndex >= 0 && chart.tooltipText.length > 0
            delay: 150
        }
    }
}
