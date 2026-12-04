# Batería de dispositivos (Stream Deck)

Plugin de Stream Deck que muestra la **batería real** de tus periféricos inalámbricos leyéndola
directamente por HID, sin depender de NGENUITY ni de Razer Synapse:

| Tecla | Dispositivo | Canal |
|---|---|---|
| 🎧 Auriculares | **HyperX Cloud Alpha Wireless** | dongle 2.4 GHz (`03F0:098D`) |
| 🖱️ Ratón | **Razer Basilisk V3 Pro** | dongle HyperSpeed (`1532:00AB`) |

Cada tecla muestra el porcentaje con color según nivel (verde > 50 %, amarillo 26-50 %,
rojo ≤ 25 %), un ⚡ cuando el dispositivo está cargando y un `*` cuando el valor mostrado
es el último leído (el dispositivo no responde en ese momento, p. ej. el ratón dormido).
`off` indica que los auriculares están apagados o desemparejados, y `—` que el dongle
no responde (o que aún no se ha leído nada en la sesión).

## Instalación

Haz **doble clic** en `com.frmjar.streamdeck-battery.streamDeckPlugin` (o arrástralo sobre la
ventana de Stream Deck). Se instala solo en
`%APPDATA%\Elgato\StreamDeck\Plugins\com.frmjar.streamdeck-battery.sdPlugin` y las dos acciones
aparecen en la lista del plugin. Después añade **"Batería auriculares"** y **"Batería ratón"**
a tu perfil.

El paquete es un ZIP con la carpeta `com.frmjar.streamdeck-battery.sdPlugin` en la raíz; si
modificas el código, puedes regenerarlo comprimiendo esa carpeta (manifest.json, plugin/,
propertyInspector/ y static/) y renombrando el `.zip` a `.streamDeckPlugin`.

## Uso

- **Clic en la tecla**: refresco inmediato.
- **Property Inspector**:
    - Intervalo de refresco (15 s - 1 h; por defecto 1 minuto).
    - **Posición del texto**: parte inferior (por defecto) o parte superior.
    - Botón **"Actualizar ahora"**.

## Probar el lector sin Stream Deck

```powershell
# JSON en crudo
powershell -NoProfile -ExecutionPolicy Bypass -File plugin\battery\battery.ps1

# Dos lecturas seguidas con el propio plugin (sin websocket)
node plugin\index.js --test
```

## Cómo lee la batería

### HyperX Cloud Alpha Wireless

El dongle expone una colección HID vendor (`usage page 0xFF43`, report id `0x21`,
informes de 31 bytes). Peticiones `21 BB <cmd>` y respuestas `21 BB <cmd> <valor>`:

| cmd | Significado | Valor |
|---|---|---|
| `0x03` | Estado de conexión | 1 = apagado/desemparejado, 2 = conectado |
| `0x0B` | Nivel de batería | 0-100 % |
| `0x0C` | Cargando | 0 / 1 |

El headset enciende/apaga eventos sin solicitarlos (`0x24` conexión, `0x26` carga);
el nivel de batería solo se puede consultar activamente.

### Razer Basilisk V3 Pro

Interface de control con feature reports de 91 bytes (id `0x00` + 90). Estructura
estándar de Razer (status, transaction `0x1F`, data_size, command_class, command_id,
args) y **checksum = XOR de los bytes 3..88** guardado en el byte 89:

| Comando | Significado | Respuesta |
|---|---|---|
| clase `0x07` id `0x80` | Nivel de batería | args[1] en escala **0-255** (se escala a %) |
| clase `0x07` id `0x84` | Cargando | args[1] = 0/1 |

El ratón expone el mismo protocolo por dos interfaces: **dongle** (`1532:00AB`) y **cable USB**
(`1532:00AA`). Si está cargando por cable, el dongle ya no le llega (responde `0x04` timeout) y
hay que leer el interfaz cableado; el lector elige `00AA` cuando está presente y vuelve al
dongle al desenchufarlo.

Si el ratón está en reposo el dongle responde con estado `0x04` (timeout): no se le puede leer
nada ni siquiera con Synapse, y la tecla muestra el último valor leído con `*` (`72%*`).
En cuanto lo mueves despierta y la siguiente lectura devuelve el porcentaje real (el lector
insiste unos segundos para cazar la respuesta aunque el buzón HID esté ocupado).

**Synapse**: si RazerAppEngine está abierto, compite por el mismo informe HID y puede robar
respuestas o devolver `0x01` (busy); el lector lo tolera (valida el eco de clase/id y reenvía),
pero si la tecla del ratón se queda en `—` de forma constante, cierra Synapse un momento
para descartar que esté bloqueando el dongle.

## Solución de problemas

- **`—` en la tecla de auriculares**: el dongle ha quedado "mudo" (acepta escrituras
  pero no entrega ni respuestas ni eventos). Es un estado conocido del dongle;
  **desenchúfalo y vuelve a enchufarlo** y recupera la respuesta al instante.
- **`off`**: los auriculares están apagados o desemparejados del dongle.
- **`72%*`**: último valor leído; el ratón está en reposo (el dongle no puede despertarlo por
  sí solo). En cuanto responde de nuevo, la siguiente lectura (o un clic en la tecla) muestra
  el porcentaje real sin `*`.
- Si nunca responde: prueba otro puerto USB (evita hubs de carga).
- Si la tecla del ratón se queda en `—` constante: cierra Synapse (RazerAppEngine) un momento
  y comprueba si recupera la respuesta.

La posición del texto usa dos estados del manifest (`TitleAlignment` "bottom"/"top" con
`DisableAutomaticStates`), así que se renderiza con el motor de títulos nativo de Stream Deck:
misma fuente, tamaño y color que el resto de teclas. Cada posición tiene su propio juego de
iconos (generados por `tools/make-icons.ps1`): con el texto arriba, la pila de batería sube
justo debajo del título y el glifo del dispositivo baja para no solaparse.

## Estructura

```
manifest.json                  acciones, iconos y metadatos
plugin/index.js                lógica del plugin (polling + render)
plugin/utils/node-host.js      host WebSocket de Stream Deck (sin dependencias npm)
plugin/battery/battery.ps1     lector HID (PowerShell), devuelve JSON
plugin/battery/Hid.cs          enumeración HID + feature reports (Razer)
plugin/battery/Hid2.cs         escritura sincrona + lector de entrada (HyperX)
propertyInspector/index.html   intervalo y posición del texto
static/*.png                   iconos (regenerar con tools/make-icons.ps1)
*.streamDeckPlugin             paquete instalable (doble clic)
```

## Notas

- El lector se ejecuta como proceso PowerShell independiente por refresco
  (`Add-Type` compila el HID una vez por proceso, ~1 s). Es deliberado: así un
  dongle colgado nunca bloquea al plugin.
- Windows no expone estas baterías por PnP (los dongles 2.4 GHz no son Bluetooth),
  por eso hay que hablar HID a pelo.
