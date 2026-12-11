# Arquitectura de la versión final

Autor: Reynaldo Veloz. Trabajo individual de Circuitos Digitales II.

## Flujo de generación

El reloj de 100 MHz alimenta la lógica de control, DDS y transmisores SPI de los
DAC. `sample_enable` produce una habilitación cada 1000 ciclos: 100 kS/s por canal.
Cada `channel_engine` mantiene parámetros independientes y genera códigos de
12 bits; su salida alimenta un MCP4921 mediante una trama SPI de 16 bits.

El incremento de fase DDS se deriva de la frecuencia seleccionada y la tasa de
muestreo. El seno usa una tabla; las otras formas se obtienen de la fase. El
escalado fija amplitud y centro y limita el código al intervalo del DAC.
La amplitud nominal cumple Vpp <= 2*min(centro,3300-centro), en milivoltios.

## Interfaz

Un divisor genera `ui_clk` a 25 MHz. El compositor produce 640 x 480 píxeles
visibles dentro de una trama de 800 x 525: aproximadamente 59,52 cuadros/s.
Las salidas RGB tienen cuatro bits por componente y se convierten a los niveles
VGA mediante resistencias ponderadas; HSYNC y VSYNC son señales separadas.

Las memorias internas contienen glifos, plantillas, iconos y trazas. La vista
previa se calcula a partir de la configuración y no incluye un ADC. Los ajustes
se realizan con el touch resistivo y su controlador serie, sin microcontrolador
intermediario. SP3232 adapta los niveles eléctricos RS-232 a los de la FPGA.

## Persistencia

`config_store` se comunica con la microSD mediante `sd_spi`, con verificación
CRC16 del formato y comparación de la escritura por relectura. Alterna dos
sectores para conservar una copia anterior válida. No guarda automáticamente:
la acción SAVE del botón SD genera la solicitud explícita. Al cargar, el
controlador recupera parámetros y fuerza ambos canales a deshabilitado.

`save_notice` genera el estado visual del botón. La configuración final excluye
la consola UART de diagnóstico con `DIAGNOSTIC=false`; `diag_tx` queda alto.
La presencia del puerto no significa que el monitor UART esté activo.

## Alcance de las evidencias

`validation/entrega.json` recoge los resultados reportados durante la entrega:
5923 LE de 6272, 30 M9K de 30 y 30 multiplicadores de 9 bits de 30; setup mínimo
+1,679 ns y hold +0,094 ns. El guardado y la recuperación fueron confirmados por
Reynaldo; el documento de origen deja pendiente la observación física del aviso.

Los resultados de simulación y fit realizados al separar este directorio se
registran por separado en `validation/local.json`. No reemplazan ni amplían por
sí mismos la evidencia física de la entrega.

## Reconstrucción independiente del11 de diciembre

El proyecto separado pasó19 simulaciones autónomas con Questa. El fit local
usa 5918 LE y 2332 registros, con 30 M9K y 30 multiplicadores de 9 bits. Los márgenes
mínimos son setup +2,107 ns, hold +0,138 ns y ancho de pulso +4,198 ns.

Las dos advertencias 127004 de memorias inicializadas fueron contrastadas con los
datos RTL y no eliminan ninguna entrada útil. La política y sus pruebas están en
`validacion-memorias.md`. Las diferencias pequeñas de recursos y temporización
respecto a la entrega son resultados de la reconstrucción: el RTL de esa reconstrucción era idéntico en bytes. El formateo posterior con VSG conserva los tokens y se documenta en `../validation/formato-vhdl.json`.
No se programó nuevamente la placa.
