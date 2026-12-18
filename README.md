# Cuotas de IA — widget para KDE Plasma 6

Widget (plasmoid) para el escritorio y el panel de KDE Plasma 6 que monitoriza
las cuotas de:

- **OpenCode Go** (ventanas de 5 horas, semanal y mensual, y presupuestos de
  OpenCode Console).
- **Claude Code** (límite de 5 horas, semanal y límites adicionales si la
  cuenta los expone).
- **Antigravity** (grupos *Gemini Models* y *Claude and GPT models*, cada uno
  con su ventana de 5 horas y semanal).

## Características

- Indicador circular en el panel con el porcentaje consumido de la métrica
  elegida (por defecto: la cuota más consumida entre todos los proveedores
  activos) y el porcentaje al lado. El color cambia según el consumo: verde,
  ámbar o rojo.
- El tooltip del panel resume el estado de todos los proveedores activos y
  detalla la métrica global elegida: proveedor/ventana del máximo o porcentajes
  incluidos en el promedio, además del ritmo estimado de consumo.
- Al hacer clic se abre el detalle con una sección por proveedor:
  - **OpenCode Go**: límite de 5 horas, semanal y mensual; presupuestos de
    Console; botón **Abrir consola**.
  - **Claude**: límite de 5 horas y semanal (más Opus/Sonnet o créditos extra
    si la cuenta los devuelve); botón **Ver uso**.
  - **Antigravity**: **Modelos Gemini** y **Modelos Claude y GPT**, con sus
    límites de 5 horas y semanales.
  - Cada ventana muestra porcentaje usado, porcentaje disponible, barra de
    progreso y cuenta atrás con fecha y hora del próximo reinicio.
- Actualización automática configurable (60 s por defecto) y botón de refresco.
- Notificaciones configurables al superar un umbral (80 % por defecto), con
  opción de activarlas o silenciarlas por proveedor y un segundo aviso al
  alcanzar el 100 %. No repiten aviso hasta que la ventana se reinicia.
- Historial local por cuota: sparkline de las últimas 24 h o 7 días en cada
  ventana y estimación del ritmo de consumo («límite en ~3 h» o aviso de que
  no se alcanzará antes del reinicio).
- Los errores de un proveedor no afectan a los demás.
- Si se alcanza algún límite, el widget pasa a estado «requiere atención».
- No guarda claves ni modifica credenciales: solo lee las sesiones existentes.

## Requisitos

- KDE Plasma 6 (probado en Plasma 6.8.4).
- **OpenCode** instalado y con el servidor/servicio en marcha
  (`opencode api get /api/experimental/usage/limits`).
- **Claude Code** con sesión iniciada (`~/.claude/.credentials.json`). Si el
  token de acceso ha caducado, ejecuta `claude` una vez para renovarlo.
- **Antigravity CLI** (`agy`) con sesión iniciada y soporte de
  `agy usage --json`. Se detecta automáticamente en `PATH`, `~/.local/bin/agy`
  o `~/.gemini/bin/agy`; también se puede indicar la ruta en la configuración.
- `python3` (solo biblioteca estándar) para el script auxiliar de consulta.

## Instalación

```bash
./install.sh
```

El script instala el paquete en
`~/.local/share/plasma/plasmoids/org.mortasoft.opencodequota` usando
`kpackagetool6`.

Después:

1. Clic derecho en el panel o escritorio → **Añadir widgets** → busca
   **Cuotas de IA** y arrástralo al panel.
2. Si actualizas el código y el widget no se recarga solo, reinicia Plasma:
   ```bash
   systemctl --user restart plasma-plasmashell.service
   ```

### Desinstalación

```bash
kpackagetool6 --type Plasma/Applet --remove org.mortasoft.opencodequota
```

## Configuración

Clic derecho en el widget → **Configurar Cuotas de IA…** (o el nombre que
muestre el menú):

| Opción | Descripción | Valor por defecto |
| --- | --- | --- |
| Proveedores | Activa/desactiva OpenCode Go, Claude Code y Antigravity | Todos activados |
| Visualización en el panel | `OpenCode Go`, `Claude`, `Antigravity`, `La más consumida de todos` o `Promedio de todos` | La más consumida de todos |
| Métrica en el panel | `Mensual`, `Semanal`, `Ventana de 5 horas` o `La más consumida del proveedor` | La más consumida del proveedor |
| Mostrar el porcentaje junto al indicador | Texto junto al anillo del panel | Activado |
| Actualizar cada (segundos) | Intervalo de consulta (mínimo 15 s) | 60 |
| Notificaciones | Avisar al superar el umbral de consumo | Activado |
| Umbral de aviso (%) | Porcentaje que dispara la notificación | 80 |
| Avisar de OpenCode Go / Claude Code / Antigravity | Silenciar notificaciones por proveedor | Activado |
| Ejecutable de opencode | Nombre o ruta del binario | `opencode` |
| Credenciales de Claude Code | Archivo de credenciales OAuth | `~/.claude/.credentials.json` |
| Ejecutable agy de Antigravity | Ruta de `agy`; vacío = detección automática | *(vacío)* |

Si la métrica elegida no existe para el proveedor seleccionado (por ejemplo,
«Mensual» con Claude), el panel muestra automáticamente la ventana más
consumida de ese proveedor. Con la opción `La más consumida de todos` se
ignora la métrica y se muestra el porcentaje más alto entre todos los
proveedores activos. Con `Promedio de todos` se calcula la media entre los
proveedores activos que tengan datos: para cada proveedor se usa la métrica
elegida (o su ventana más consumida si no existe) y después se promedian los
porcentajes.

## Cómo obtiene los datos

El widget ejecuta el script auxiliar
`contents/scripts/quotas.py <proveedor>` mediante `python3`, que devuelve un
JSON normalizado:

```json
{
  "ok": true,
  "provider": "claude",
  "title": "Claude",
  "account": "usuario@ejemplo.com",
  "plan": "Pro",
  "usageUrl": "https://claude.ai/settings/usage",
  "groups": [
    {
      "name": "",
      "meters": [
        { "key": "five_hour", "window": "5h", "percent": 36.4, "limited": false, "resetsAt": 1797575400000 },
        { "key": "seven_day", "window": "weekly", "percent": 81.3, "limited": false, "resetsAt": 1797818400000 }
      ]
    }
  ],
  "budgets": []
}
```

Fuentes por proveedor:

- **OpenCode Go**: ejecuta `opencode api get /api/experimental/usage/limits`
  y usa `data.go.{rolling,weekly,monthly}` y `data.budgets`.
- **Claude Code**: lee el token OAuth de `~/.claude/.credentials.json` y
  consulta `GET https://api.anthropic.com/api/oauth/usage` con
  `anthropic-beta: oauth-2025-04-20`. Es una consulta de solo lectura: si el
  token está caducado se muestra un aviso para ejecutar `claude`.
- **Antigravity**: ejecuta `agy usage --json` y convierte
  `remaining_fraction` en porcentaje usado para cada grupo y ventana.

Los errores esperados se devuelven como `{"ok": false, "error": "..."}` y se
muestran en la sección del proveedor correspondiente.

### Historial local

Tras cada consulta correcta se guarda una muestra cada 5 minutos (inmediata si
la cuota baja por un reinicio) en
`~/.local/state/aimeter/history-<proveedor>.json` (o bajo
`$XDG_STATE_HOME/aimeter`). Se conservan 7 días como máximo. En el desplegable
puedes alternar la sparkline entre 24 h y 7 días; el ritmo de consumo se estima
con las muestras recientes y el reinicio conocido de cada ventana.

## Estructura del proyecto

```text
aimeter/
├── install.sh
├── LICENSE
├── README.md
└── package/                         # paquete Plasma/Applet
    ├── metadata.json
    └── contents/
        ├── config/
        │   ├── config.qml
        │   └── main.xml
        ├── scripts/
        │   ├── quotas.py            # consulta OpenCode, Claude y Antigravity
        │   └── quota_history.py     # historial local por proveedor
        └── ui/
            ├── CompactRepresentation.qml
            ├── FullRepresentation.qml
            ├── ProviderSection.qml
            ├── MeterRow.qml
            ├── RingGauge.qml
            ├── Sparkline.qml        # mini-gráfica del historial
            ├── historyUtils.js      # claves y estimación de ritmo
            ├── main.qml
            └── config/
                └── GeneralConfig.qml
```

## Licencia

MIT
