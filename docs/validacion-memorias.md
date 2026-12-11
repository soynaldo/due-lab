# Advertencias de inicialización de memoria en Quartus 25.1

La reconstrucción local produce dos advertencias críticas 127004: los MIF generados
por Quartus declaran 4096 posiciones, mientras las memorias útiles tienen 2240
palabras de 16 bits para los glifos y 2400 palabras de 12 bits para las celdas de texto.

Se verificaron todas las entradas de ambos MIF: no hay ninguna fuera de los
intervalos 0..2239 y 0..2399. Las 2240 palabras de glifos coinciden con FONT_ROM del
RTL y las 2400 celdas coinciden con su inicialización a 32. Por tanto no se descarta
ningún dato de inicialización en estos dos casos concretos.

El flujo no silencia las advertencias. `scripts/memory_init_check.py` admite
únicamente estos dos casos cuando coinciden dimensiones, nombres, direcciones y
valores. Rechaza cualquier otra advertencia crítica, datos distintos, entradas
extra, duplicadas o ausentes. Las pruebas de este control están en `tools/tests`.
El resultado por compilación se guarda en `validation/memory-init-check.json`.

Esa comprobación se hizo antes del formateo VSG. El auditor admite los espacios
y mayúsculas resultantes sin relajar la comprobación de dimensiones o datos.
`tools/verify_project.py` contrasta la procedencia y la equivalencia léxica con
la entrega; los hashes originales permanecen en `validation/origen.json`.
