# Informe final DUE/LAB

Autor: Reynaldo Veloz. Proyecto individual de Circuitos Digitales II, ciclo 3-2026.

- `informe-final.pdf`: documento compilado.
- `informe-final.tex`: fuente principal editable.
- `diagramas.tex`: diagramas vectoriales TikZ.
- `figuras/`: fotografías originales y captura del renderizador final.
- `referencias/`: rúbrica del curso y protocolo táctil experimental.
- `evidencia_ui_tb.vhd`: banco usado para capturar la interfaz.

## Compilar

Ejecutar `./compilar.sh` desde esta carpeta. Requiere TeX Live con latexmk,
pdfLaTeX, Babel español, Latin Modern, Microtype y PGF/TikZ. No recompila ni
programa la FPGA. Los temporales quedan en `tmp/`; el PDF final se copia aquí.

## Procedencia de la evidencia

Las fotografías de montaje y monitor fueron suministradas por Reynaldo Veloz el
11 de diciembre de 2026. Documentan placas perforadas, dos DAC, adaptador VGA,
SP3232 y monitor. Las capturas de osciloscopio y escalas RGB proceden de ensayos
anteriores del proyecto original: no son nuevas mediciones de esta revisión.

La imagen `interfaz-final.png` se generó simulando el renderizador VHDL final.
El banco habilita ambos canales e inyecta el estado SD correcto para mostrar la
pantalla; no es una fotografía del equipo. Las cifras de compilación se toman
de `../validation/entrega.json` y `../validation/local.json`. La recompilación
local no se presenta como una nueva programación física.

El informe distingue la placa perforada de una PCB de diseño propio y no
atribuye caracterizaciones analógicas ni funciones que no se verificaron.

El autor confirmó que las salidas son directas de los MCP4921, sin operacional
ni filtro externo.

## Presentación del documento

Cuerpo en Latin Modern de 12 pt. Portada, presentación y tabla de contenido
en tres páginas independientes. Se omitió el resumen por decisión del autor. Todo el texto del documento, incluidos títulos
y enlaces, se presenta en negro. El pie de página incluye Reynaldo Veloz y
la matrícula 1-21-0632; títulos y pies utilizan tamaños según su jerarquía.

Las tablas se presentan en bloques separados, con espaciado exterior uniforme,
separación respecto a sus títulos y mayor espacio entre filas.

Papel carta (21,59 × 27,94 cm), con márgenes de 2,5 cm en los cuatro lados.
