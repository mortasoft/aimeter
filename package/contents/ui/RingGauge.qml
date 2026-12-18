/*
    SPDX-FileCopyrightText: 2026 mortasoft
    SPDX-License-Identifier: MIT
*/

import QtQuick

import org.kde.kirigami as Kirigami

Item {
    id: gauge

    property real value: 0
    property color color: Kirigami.Theme.highlightColor
    property color trackColor: Qt.rgba(0.5, 0.5, 0.5, 0.25)

    onValueChanged: canvas.requestPaint()
    onColorChanged: canvas.requestPaint()
    onTrackColorChanged: canvas.requestPaint()
    onWidthChanged: canvas.requestPaint()
    onHeightChanged: canvas.requestPaint()

    Canvas {
        id: canvas
        anchors.fill: parent
        antialiasing: true

        onPaint: {
            var ctx = getContext("2d");
            ctx.clearRect(0, 0, width, height);

            var size = Math.min(width, height);
            if (size <= 0) {
                return;
            }

            var lineWidth = Math.max(2, size * 0.14);
            var radius = size / 2 - lineWidth / 2 - 0.5;
            var cx = width / 2;
            var cy = height / 2;

            ctx.beginPath();
            ctx.lineWidth = lineWidth;
            ctx.strokeStyle = gauge.trackColor;
            ctx.arc(cx, cy, radius, 0, Math.PI * 2);
            ctx.stroke();

            var fraction = Math.max(0, Math.min(100, gauge.value)) / 100;
            if (fraction > 0.001) {
                ctx.beginPath();
                ctx.lineWidth = lineWidth;
                ctx.lineCap = "round";
                ctx.strokeStyle = gauge.color;
                ctx.arc(cx, cy, radius, -Math.PI / 2, -Math.PI / 2 + Math.PI * 2 * fraction);
                ctx.stroke();
            }
        }
    }
}
