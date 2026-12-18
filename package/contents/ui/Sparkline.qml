/*
    SPDX-FileCopyrightText: 2026 mortasoft
    SPDX-License-Identifier: MIT
*/

import QtQuick

import org.kde.kirigami as Kirigami

Item {
    id: spark

    property var points: []
    property color lineColor: Kirigami.Theme.highlightColor
    property real spanMs: 24 * 60 * 60 * 1000

    implicitWidth: Math.round(Kirigami.Units.gridUnit * 3)
    implicitHeight: Math.round(Kirigami.Units.gridUnit * 1.1)

    onPointsChanged: canvas.requestPaint()
    onLineColorChanged: canvas.requestPaint()
    onSpanMsChanged: canvas.requestPaint()
    onWidthChanged: canvas.requestPaint()
    onHeightChanged: canvas.requestPaint()

    Canvas {
        id: canvas
        anchors.fill: parent
        antialiasing: true

        onPaint: {
            var ctx = getContext("2d");
            ctx.clearRect(0, 0, width, height);

            var pts = spark.points || [];
            if (pts.length < 2 || width <= 0 || height <= 0) {
                return;
            }

            var span = Number(spark.spanMs) || 24 * 60 * 60 * 1000;
            var last = pts[pts.length - 1];
            var endT = Number(last[0]);
            if (!isFinite(endT)) {
                return;
            }
            var startT = endT - span;
            var pad = 2;

            ctx.lineWidth = 1.5;
            ctx.lineJoin = "round";
            ctx.lineCap = "round";
            ctx.strokeStyle = spark.lineColor;

            var started = false;
            var lastX = 0;
            var lastY = 0;
            ctx.beginPath();
            for (var i = 0; i < pts.length; ++i) {
                var t = Number(pts[i][0]);
                var p = Number(pts[i][1]);
                if (!isFinite(t) || !isFinite(p)) {
                    continue;
                }
                var clamped = Math.max(0, Math.min(100, p));
                var x = width * ((t - startT) / span);
                var y = (height - pad) - ((height - pad * 2) * (clamped / 100));
                x = Math.max(0, Math.min(width, x));
                if (!started) {
                    ctx.moveTo(x, y);
                    started = true;
                } else {
                    ctx.lineTo(x, y);
                }
                lastX = x;
                lastY = y;
            }
            if (started) {
                ctx.stroke();
                ctx.beginPath();
                ctx.fillStyle = spark.lineColor;
                ctx.arc(lastX, lastY, 1.8, 0, Math.PI * 2);
                ctx.fill();
            }
        }
    }
}
