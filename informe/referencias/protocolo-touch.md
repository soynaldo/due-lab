# Protocolo touch: placa MB1 en COM1 (compatible MicroTouch)

Estado: **decodificado y verificado** el 03-12-2026 con capturas reales.

## 1. Hardware

| Elemento | Detalle |
|---|---|
| Controlador touch | Placa **MB1 Version:1.0 20220402** (genérica; no es un controlador original de 3M) |
| Chips | MAX232 (U2, conversión RS-232), MCU (U1), chip de 8 pines (U4) |
| Conectores | J1 DB9 (RS-232), USB-B (no usado), conector blanco al vidrio táctil, alimentación 5 V / GND (desde la placa del LCD) |
| Otros | P3 (5 pines sin soldar), P5 (jumper de 2 pines, vacío), pulsador K1; función desconocida, no se tocaron |
| Placa del LCD | Controladora VGA/HDMI con DIP de 4 posiciones y jumper 3.3V/5V: **no tiene que ver con el touch, no modificar** |

> Las primeras capturas (con la placa montada originalmente) no recibieron ningún toque, aunque los comandos funcionaban.
> Tras desmontar y reconectar la MB1, los toques llegaron con normalidad. Si vuelven a faltar, revisa primero el conector del vidrio a la MB1.

## 2. Parámetros serie

| Parámetro | Valor |
|---|---|
| Puerto | COM1 |
| Velocidad | 9600 baudios |
| Trama | 8 bits, sin paridad, 1 bit de parada (8N1) |
| Control de flujo | Ninguno (CTS/DSR/CD siempre en bajo; basta con TX, RX y GND) |

## 3. Comandos (PC → controlador)

```
0x01 (SOH)  <comando ASCII>  0x0D (CR)
```

Respuesta: `<SOH>0<CR>` (`01 30 0D`) = aceptado. Si hay toques en curso, la respuesta puede llegar **intercalada entre paquetes de toque**. El parser debe buscar `01 … 0D` dentro del flujo.

| Comando | Bytes | Respuesta | Efecto observado en esta placa |
|---|---|---|---|
| `Z` | `01 5A 0D` | `01 30 0D` | Nulo / ping |
| `OI` | `01 4F 49 0D` | `01 41 33 30 39 39 39 0D` → `A30999` | Identidad (tipo `A3`, versión `0999`) |
| `UV` | `01 55 56 0D` | `01 30 0D` | Verificación de unidad |
| `MS` | `01 4D 53 0D` | `01 30 0D` | Modo stream (es el comportamiento real) |
| `FT` | `01 46 54 0D` | `01 30 0D` | Formato tablet (es el formato real) |
| `FD` | `01 46 44 0D` | `01 30 0D` | **Aceptado pero ignorado**: sigue enviando binario tablet |
| `MP` | `01 4D 50 0D` | `01 30 0D` | **Aceptado pero ignorado**: sigue en stream |
| `MDU` | `01 4D 44 55 0D` | `01 30 0D` | **Aceptado pero ignorado**: sigue en stream |

No se probaron (a propósito): calibración (`CX` y similares), reset (`R`) ni restauración de valores de fábrica (`RD`). Sobrescriben la calibración y no se pueden deshacer con certeza.

Configuración final dejada en el controlador: **MS + FT**.

## 4. Reportes de toque (controlador → PC)

El controlador los envía por iniciativa propia, sin necesidad de pedirlos. Cada paquete tiene **5 bytes binarios**:

| Byte | Bits | Contenido |
|---|---|---|
| 0 | `1 T 0 1 1 0 0 0` | Estado. bit 7 = sincronismo (siempre 1); bit 6 = **T**: 1 = dedo apoyado o arrastrando, 0 = dedo levantado |
| 1 | `0 x6..x0` | X, bits 0–6 |
| 2 | `0 x13..x7` | X, bits 7–13 |
| 3 | `0 y6..y0` | Y, bits 0–6 |
| 4 | `0 y13..y7` | Y, bits 7–13 |

```
X = byte1 | (byte2 << 7)
Y = byte3 | (byte4 << 7)
```

Valores de estado observados: solo **`0xD8`** (toque/arrastre) y **`0x98`** (levantado).
Solo el byte 0 tiene el bit 7 a 1, así que sirve para resincronizar el flujo.

### Secuencia de un toque

```
D8 ... D8 ... D8 ...   mientras el dedo está apoyado (≈62 paquetes/s)
98 xx xx yy yy         un paquete al levantar, con la última posición
```

Unos 41 % de los paquetes repiten exactamente el anterior (mismo estado y posición). Se pueden descartar.

### Coordenadas

- Rango nominal 0–16383 (14 bits) en ambos ejes.
- **Resolución efectiva de 11 bits**: los 3 bits bajos de X e Y siempre son 0 (pasos de 8 → 2048 posiciones por eje).
- Rango observado: X 240–16328, Y 104–16048.
- **Orientación: origen abajo a la izquierda.** X crece hacia la derecha e Y hacia arriba.

| Punto tocado | X | Y |
|---|---|---|
| Superior izquierda | 240 | 16000 |
| Superior derecha | 16160 | 15680 |
| Inferior izquierda | 320 | 104 |
| Inferior derecha | 16328 | 104 |
| Centro | 7576 | 8680 |

Conversión a píxeles de pantalla (origen arriba a la izquierda), con calibración por las esquinas:

```
px = (X - Xmin) / (Xmax - Xmin) * (ancho - 1)
py = (Ymax - Y) / (Ymax - Ymin) * (alto - 1)     # Y invertida
```

Ejemplo decodificado: `D8 18 05 50 74` → toque, X = 0x18 + 0x05·128 = 664, Y = 0x50 + 0x74·128 = 14928.

## 5. Herramientas del proyecto

| Archivo | Uso |
|---|---|
| `probe.py [COM1]` | Detecta baudios y trama con comandos de solo lectura (`Z`, `OI`, `UV`) |
| `capture.py [COM1] [max_s] [idle_s]` | Escucha sin enviar nada y guarda los bytes crudos en `captures/` |
| `cycle_modes.py [COM1] [s]` | Prueba combinaciones de formato y modo, y restaura MS + FT al terminar |
| `decode.py live [COM1] [s]` | Decodifica los toques en vivo |
| `decode.py file <log>` | Decodifica un log guardado |

Capturas de referencia: `captures/cycle-20261203-130904.log` (2168 paquetes) y `captures/esquinas-20261203.txt` (prueba de esquinas).
