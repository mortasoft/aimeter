/*
    SPDX-FileCopyrightText: 2026 mortasoft
    SPDX-License-Identifier: MIT
*/

import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC

import org.kde.plasma.plasmoid
import org.kde.plasma.components as PlasmaComponents3
import org.kde.kirigami as Kirigami

Item {
    id: full

    property var providerStates: null
    property bool enableOpencode: true
    property bool enableClaude: true
    property bool enableAntigravity: true
    property bool loadingAll: false
    property double nowMs: Date.now()
    property var historySeries: null
    property string historyRange: "24h"
    property bool showTimeIndicator: true
    property bool showTokenStats: true
    property var tokenStats: null
    property bool tokenStatsLoading: false
    property string tokenStatsError: ""
    property string activeTab: "quotas"

    signal refreshRequested()
    signal tokenStatsRequested()

    readonly property bool showingTokens: showTokenStats && activeTab === "tokens"

    readonly property int padding: Kirigami.Units.largeSpacing
    readonly property var opencodeState: providerStates ? providerStates.opencode : null
    readonly property var claudeState: providerStates ? providerStates.claude : null
    readonly property var antigravityState: providerStates ? providerStates.antigravity : null

    readonly property bool anyEnabled: enableOpencode || enableClaude || enableAntigravity
    readonly property string enabledProviderNames: {
        var names = [];
        if (enableOpencode) {
            names.push("OpenCode Go");
        }
        if (enableClaude) {
            names.push("Claude");
        }
        if (enableAntigravity) {
            names.push("Antigravity");
        }
        return names.join("  ·  ");
    }

    implicitWidth: Math.round(Kirigami.Units.gridUnit * 21)
    implicitHeight: layout.implicitHeight + padding * 2
    Layout.minimumWidth: Math.round(Kirigami.Units.gridUnit * 21)
    Layout.preferredWidth: Math.round(Kirigami.Units.gridUnit * 21)
    Layout.minimumHeight: layout.implicitHeight + padding * 2
    Layout.preferredHeight: layout.implicitHeight + padding * 2

    ColumnLayout {
        id: layout
        anchors.fill: parent
        anchors.margins: full.padding
        spacing: Kirigami.Units.smallSpacing

        // Cabecera general
        RowLayout {
            Layout.fillWidth: true
            spacing: Kirigami.Units.smallSpacing

            Kirigami.Icon {
                Layout.alignment: Qt.AlignTop
                Layout.preferredWidth: Kirigami.Units.iconSizes.medium
                Layout.preferredHeight: Kirigami.Units.iconSizes.medium
                source: "speedometer"
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0

                PlasmaComponents3.Label {
                    Layout.fillWidth: true
                    text: i18n("Cuotas de IA")
                    font.bold: true
                    elide: Text.ElideRight
                }

                PlasmaComponents3.Label {
                    Layout.fillWidth: true
                    visible: text.length > 0
                    text: full.enabledProviderNames
                    font: Kirigami.Theme.smallFont
                    opacity: 0.7
                    elide: Text.ElideRight
                }
            }

            PlasmaComponents3.ToolButton {
                Layout.alignment: Qt.AlignTop
                visible: !full.showingTokens
                display: QQC.AbstractButton.TextBesideIcon
                icon.name: "view-history"
                text: full.historyRange === "7d" ? i18n("7 días") : i18n("24 h")
                hoverEnabled: true
                onClicked: full.historyRange = full.historyRange === "7d" ? "24h" : "7d"

                QQC.ToolTip {
                    text: i18n("Rango del historial (clic para cambiar)")
                    visible: parent.hovered
                    delay: 400
                }
            }

            PlasmaComponents3.ToolButton {
                id: refreshButton
                Layout.alignment: Qt.AlignTop
                icon.name: "view-refresh"
                display: QQC.AbstractButton.IconOnly
                enabled: full.showingTokens ? !full.tokenStatsLoading : (!full.loadingAll && full.anyEnabled)
                hoverEnabled: true
                onClicked: {
                    if (full.showingTokens) {
                        full.tokenStatsRequested();
                    } else {
                        full.refreshRequested();
                    }
                }

                QQC.ToolTip {
                    text: (full.showingTokens ? full.tokenStatsLoading : full.loadingAll) ? i18n("Actualizando…") : i18n("Actualizar ahora")
                    visible: refreshButton.hovered
                    delay: 400
                }
            }
        }

        // Selector de pestaña (Cuotas / Tokens)
        RowLayout {
            Layout.fillWidth: true
            visible: full.showTokenStats
            spacing: Math.max(2, Math.round(Kirigami.Units.smallSpacing / 2))

            PlasmaComponents3.ToolButton {
                Layout.fillWidth: true
                text: i18n("Cuotas")
                checkable: true
                checked: !full.showingTokens
                onClicked: full.activeTab = "quotas"
            }

            PlasmaComponents3.ToolButton {
                Layout.fillWidth: true
                text: i18n("Tokens")
                checkable: true
                checked: full.showingTokens
                onClicked: {
                    full.activeTab = "tokens";
                    if (!full.tokenStats && !full.tokenStatsLoading) {
                        full.tokenStatsRequested();
                    }
                }
            }
        }

        PlasmaComponents3.Label {
            Layout.fillWidth: true
            Layout.topMargin: Kirigami.Units.smallSpacing
            visible: !full.showingTokens && !full.anyEnabled
            text: i18n("No hay proveedores activados. Actívalos en la configuración del widget.")
            wrapMode: Text.Wrap
            opacity: 0.75
        }

        // OpenCode Go
        ProviderSection {
            Layout.fillWidth: true
            visible: !full.showingTokens && full.enableOpencode
            providerId: "opencode"
            title: "OpenCode Go"
            iconSource: "speedometer"
            providerState: full.opencodeState
            nowMs: full.nowMs
            historySeries: full.historySeries
            historyRange: full.historyRange
            showTimeIndicator: full.showTimeIndicator
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.topMargin: Kirigami.Units.smallSpacing
            Layout.bottomMargin: Kirigami.Units.smallSpacing
            implicitHeight: 1
            visible: !full.showingTokens && full.enableOpencode && (full.enableClaude || full.enableAntigravity)
            color: Qt.rgba(Kirigami.Theme.textColor.r, Kirigami.Theme.textColor.g, Kirigami.Theme.textColor.b, 0.15)
        }

        // Claude Code
        ProviderSection {
            Layout.fillWidth: true
            visible: !full.showingTokens && full.enableClaude
            providerId: "claude"
            title: "Claude"
            iconSource: "utilities-terminal"
            providerState: full.claudeState
            nowMs: full.nowMs
            historySeries: full.historySeries
            historyRange: full.historyRange
            showTimeIndicator: full.showTimeIndicator
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.topMargin: Kirigami.Units.smallSpacing
            Layout.bottomMargin: Kirigami.Units.smallSpacing
            implicitHeight: 1
            visible: !full.showingTokens && full.enableClaude && full.enableAntigravity
            color: Qt.rgba(Kirigami.Theme.textColor.r, Kirigami.Theme.textColor.g, Kirigami.Theme.textColor.b, 0.15)
        }

        // Antigravity
        ProviderSection {
            Layout.fillWidth: true
            visible: !full.showingTokens && full.enableAntigravity
            providerId: "antigravity"
            title: "Antigravity"
            iconSource: "antigravity"
            providerState: full.antigravityState
            nowMs: full.nowMs
            historySeries: full.historySeries
            historyRange: full.historyRange
            showTimeIndicator: full.showTimeIndicator
        }

        // Estadísticas de tokens
        TokenStatsView {
            Layout.fillWidth: true
            visible: full.showingTokens
            tokenStats: full.tokenStats
            loading: full.tokenStatsLoading
            error: full.tokenStatsError
            enableOpencode: full.enableOpencode
            enableClaude: full.enableClaude
            enableAntigravity: full.enableAntigravity
        }
    }
}
