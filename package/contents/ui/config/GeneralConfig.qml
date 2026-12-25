/*
    SPDX-FileCopyrightText: 2026 mortasoft
    SPDX-License-Identifier: MIT
*/

import QtQuick
import QtQuick.Controls as QQC
import QtQuick.Layouts

import org.kde.kcmutils as KCM
import org.kde.kirigami as Kirigami

KCM.SimpleKCM {
    id: page

    property alias cfg_refreshInterval: refreshSpin.value
    property alias cfg_enableOpencode: enableOpencodeCheck.checked
    property alias cfg_enableClaude: enableClaudeCheck.checked
    property alias cfg_enableAntigravity: enableAntigravityCheck.checked
    property alias cfg_showCompactText: showTextCheck.checked
    property alias cfg_showTimeIndicator: showTimeIndicatorCheck.checked
    property alias cfg_showTokenStats: showTokenStatsCheck.checked
    property alias cfg_notificationsEnabled: notifyEnabledCheck.checked
    property alias cfg_notifyThreshold: notifyThresholdSpin.value
    property alias cfg_notifyOpencode: notifyOpencodeCheck.checked
    property alias cfg_notifyClaude: notifyClaudeCheck.checked
    property alias cfg_notifyAntigravity: notifyAntigravityCheck.checked
    property alias cfg_opencodeBin: opencodeBinField.text
    property alias cfg_claudeCredentials: claudeCredentialsField.text
    property alias cfg_antigravityBin: antigravityBinField.text
    property string cfg_compactProvider: "max"
    property string cfg_compactMetric: "max"

    readonly property var providerModel: [
        { value: "opencode", label: i18n("OpenCode Go") },
        { value: "claude", label: i18n("Claude") },
        { value: "antigravity", label: i18n("Antigravity") },
        { value: "max", label: i18n("La más consumida de todos") },
        { value: "average", label: i18n("Promedio de todos") }
    ]

    readonly property var metricModel: [
        { value: "monthly", label: i18n("Mensual") },
        { value: "weekly", label: i18n("Semanal") },
        { value: "5h", label: i18n("Ventana de 5 horas") },
        { value: "max", label: i18n("La más consumida del proveedor") }
    ]

    signal configurationChanged

    Kirigami.FormLayout {
        anchors.left: parent.left
        anchors.right: parent.right

        QQC.CheckBox {
            id: enableOpencodeCheck
            Kirigami.FormData.label: i18n("Proveedores:")
            text: i18n("OpenCode Go")
        }

        QQC.CheckBox {
            id: enableClaudeCheck
            text: i18n("Claude Code")
        }

        QQC.CheckBox {
            id: enableAntigravityCheck
            text: i18n("Antigravity")
        }

        QQC.ComboBox {
            id: providerCombo
            Kirigami.FormData.label: i18n("Visualización en el panel:")

            model: page.providerModel
            textRole: "label"
            currentIndex: {
                for (var i = 0; i < page.providerModel.length; ++i) {
                    if (page.providerModel[i].value === page.cfg_compactProvider) {
                        return i;
                    }
                }
                return 0;
            }
            onActivated: function(index) {
                page.cfg_compactProvider = page.providerModel[index].value;
                page.configurationChanged();
            }
        }

        QQC.ComboBox {
            id: metricCombo
            Kirigami.FormData.label: i18n("Métrica en el panel:")

            model: page.metricModel
            textRole: "label"
            enabled: providerCombo.currentIndex >= 0
                && page.providerModel[providerCombo.currentIndex].value !== "max"
            currentIndex: {
                for (var i = 0; i < page.metricModel.length; ++i) {
                    if (page.metricModel[i].value === page.cfg_compactMetric) {
                        return i;
                    }
                }
                return 0;
            }
            onActivated: function(index) {
                page.cfg_compactMetric = page.metricModel[index].value;
                page.configurationChanged();
            }
        }

        QQC.CheckBox {
            id: showTextCheck
            text: i18n("Mostrar el porcentaje junto al indicador del panel")
        }

        QQC.CheckBox {
            id: showTimeIndicatorCheck
            text: i18n("Mostrar indicador de tiempo transcurrido en barras y panel")
        }

        QQC.CheckBox {
            id: showTokenStatsCheck
            text: i18n("Mostrar pestaña de estadísticas de tokens")
        }

        QQC.SpinBox {
            id: refreshSpin
            Kirigami.FormData.label: i18n("Actualizar cada (segundos):")

            from: 15
            to: 3600
            stepSize: 15
            editable: true
        }

        QQC.CheckBox {
            id: notifyEnabledCheck
            Kirigami.FormData.label: i18n("Notificaciones:")
            text: i18n("Avisar al superar el umbral")
        }

        QQC.SpinBox {
            id: notifyThresholdSpin
            Kirigami.FormData.label: i18n("Umbral de aviso (%):")

            from: 1
            to: 100
            stepSize: 5
            editable: true
            enabled: notifyEnabledCheck.checked
        }

        QQC.CheckBox {
            id: notifyOpencodeCheck
            text: i18n("Avisar de OpenCode Go")
            enabled: notifyEnabledCheck.checked
        }

        QQC.CheckBox {
            id: notifyClaudeCheck
            text: i18n("Avisar de Claude Code")
            enabled: notifyEnabledCheck.checked
        }

        QQC.CheckBox {
            id: notifyAntigravityCheck
            text: i18n("Avisar de Antigravity")
            enabled: notifyEnabledCheck.checked
        }

        QQC.TextField {
            id: opencodeBinField
            Kirigami.FormData.label: i18n("Ejecutable de opencode:")

            placeholderText: "opencode"
            Layout.minimumWidth: Kirigami.Units.gridUnit * 18
        }

        QQC.TextField {
            id: claudeCredentialsField
            Kirigami.FormData.label: i18n("Credenciales de Claude Code:")

            placeholderText: "~/.claude/.credentials.json"
            Layout.minimumWidth: Kirigami.Units.gridUnit * 18
        }

        QQC.TextField {
            id: antigravityBinField
            Kirigami.FormData.label: i18n("Ejecutable agy de Antigravity:")

            placeholderText: i18n("Detectar automáticamente")
            Layout.minimumWidth: Kirigami.Units.gridUnit * 18
        }

        QQC.Label {
            text: i18n("El widget solo lee las sesiones existentes; no guarda claves ni modifica credenciales.")
            wrapMode: Text.Wrap
            opacity: 0.7
            Layout.maximumWidth: Kirigami.Units.gridUnit * 26
        }
    }
}
