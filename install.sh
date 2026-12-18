#!/usr/bin/env bash
# Instala o actualiza el widget de Plasma «Cuotas de IA».
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PACKAGE_DIR="$SCRIPT_DIR/package"
PLUGIN_ID="org.mortasoft.opencodequota"

if ! command -v kpackagetool6 >/dev/null 2>&1; then
    echo "Error: no se encontró kpackagetool6 (paquete plasma-framework / plasma-workspace)." >&2
    exit 1
fi

if kpackagetool6 --type Plasma/Applet --list 2>/dev/null | grep -q "$PLUGIN_ID"; then
    echo "Actualizando $PLUGIN_ID…"
    kpackagetool6 --type Plasma/Applet --upgrade "$PACKAGE_DIR"
else
    echo "Instalando $PLUGIN_ID…"
    kpackagetool6 --type Plasma/Applet --install "$PACKAGE_DIR"
fi

echo "Listo. Añade el widget «Cuotas de IA» desde «Añadir widgets»."
echo "Si ya estaba en el panel y actualizaste el código, reinicia Plasma para recargar el QML:"
echo "  systemctl --user restart plasma-plasmashell.service"
