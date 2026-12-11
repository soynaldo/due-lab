# DUE/LAB - Generador de funciones de dos canales

Proyecto individual de **Reynaldo Veloz**, con FPGA Cyclone IV E
EP4CE6E22C8 en una DueProLogic EPT-4CE6-AF. Este directorio contiene únicamente
la implementación final entregada, preparada como proyecto independiente.

## Funciones implementadas

- Dos canales autónomos con DAC MCP4921 de 12 bits.
- Ondas senoidal, cuadrada, triangular y diente de sierra.
- Frecuencia provisional de 1 Hz a 10 kHz y muestreo de 100 kS/s por canal.
- Amplitud y centro ajustables, limitados al rango unipolar nominal de 0 a 3,3 V.
- VGA RGB444 a 640 x 480 y aproximadamente 60 Hz; tres temas de interfaz.
- Control mediante touch serie MicroTouch, con adaptación RS-232 mediante SP3232.
- Una configuración persistente en microSD, guardada manualmente al tocar SD.
  Dos copias internas, CRC16 y comprobación por relectura; carga al arrancar.
- Aviso visual: acento mientras guarda, verde si termina bien y rojo si falla.

Las salidas se inician deshabilitadas. Deshabilitar un canal mantiene su nivel de
centro en continua: no implica una salida de alta impedancia. El estado ON/OFF
no se conserva en la SD. La vista previa representa el modelo de generación;
no es una medición de la señal analógica.

LOG y PRO aparecen atenuados: no son funciones implementadas. El proyecto no
incluye un sistema de presets ni una fuente simétrica. La etapa analógica con
LM358 y el filtrado fueron propuestas; las salidas entregadas son directas de los DAC.

## Abrir y compilar

Abrir **instrument.qpf** con Quartus Prime Lite 25.1 Standard. La entidad superior
es `instrument`. QSF y SDC conservan las asignaciones y restricciones de la entrega.

En Linux, desde este directorio:

```sh
python3 tools/verify_project.py
python3 scripts/workflow.py simulate --full
bash build.sh
python3 scripts/workflow.py package
```

`build.sh` limita Quartus a 2 GiB, sin swap, mediante un scope de usuario de
systemd. Las etapas son secuenciales y reutilizan resultados solo si sus firmas
siguen vigentes. No hace falta regenerar los assets para compilar.

La configuración predeterminada busca Quartus y Questa en
`~/altera_lite/25.1std/`. Para otra instalación, definir `QUARTUS_BIN` y
`QUESTA_BIN`. En Windows, el flujo Python admite la instalación de Quartus25.1;
se usa `python scripts/workflow.py fit` en lugar del wrapper Linux `build.sh`.

Como alternativa de simulación, con GHDL instalado:

```sh
python3 scripts/ghdl_run.py --project . --full
```

La batería autónoma incluye 19 casos de almacenamiento, SPI, restauración,
controles, motores y avisos. Las comparaciones contra versiones históricas no
forman parte de este proyecto independiente.

## Archivos

| Ruta | Contenido |
|---|---|
| `rtl/` | Las 30 fuentes VHDL de la versión final, incluidos LUT y assets |
| `instrument.qpf/.qsf/.sdc` | Proyecto Quartus, pines y temporización |
| `sources.txt` | Orden de compilación de las fuentes locales |
| `scripts/` | Flujo de compilación y simulación |
| `tests/` | Bancos de prueba autónomos de la implementación final |
| `assets/` | Fuentes tipográficas originales, licencia y máscaras de iconos |
| `tools/generate_assets.py` | Generador opcional; requiere Pillow y modifica las ROM gráficas |
| `validation/origen.json` | SHA256 de cada RTL y correspondencia con el repositorio original |
| `validation/entrega.json` | Evidencia histórica de la entrega, sin sobrescribirla con la reconstrucción local |
| `validation/local.json` | Resultados de la verificación de este directorio, cuando termine |
| `docs/` | Arquitectura, conexiones y alcance para el informe |
| `informe/` | Informe final LaTeX, PDF y fotografías del montaje |

El RTL se copió byte a byte del commit `8c40b97` de `soynaldo/FPGA_projects`,
resolviendo las dependencias de su prueba38. Solo se adaptaron rutas, organización
y ubicación predeterminada del flujo de herramientas. Después se aplicó formato VSG
a RTL y bancos: ya no son idénticos en bytes, pero sus tokens y literales se
contrastan contra la referencia de la entrega mediante `validation/formato-vhdl.json`.
La validación de compilación
contrasta además dos advertencias de inicialización de memoria con los datos RTL
(ver `docs/validacion-memorias.md`). Este proyecto no necesita
el repositorio histórico para compilar.

## microSD y programación

La configuración usa los sectores raw **9234 y 9235**, formato `DPLCFG01`.
No utiliza FAT. La imagen final no necesita cargar fuentes o imágenes desde la
microSD: esos recursos están en las ROM del FPGA. No se necesitan ranuras de
presets ni instalar el antiguo paquete gráfico para usar esta versión.

La programación se realiza con la herramienta externa `dpl` de `dueprologic-tools`;
no se mezcla su código con el proyecto Quartus. Después de `package`, se obtiene
`output_files/instrument.spi.bin`. Usar el SHA256 de ese archivo y una carpeta de
respaldo NUEVA al programar. Este proceso de separación no programa la placa.

La reconstrucción puede generar una imagen binaria diferente a la entrega por
las decisiones de implementación de Quartus. El SHA de la imagen entregada es
`6d3da977d000abe7dcccfcd026b2c5682fe919509cd32cbca4df26424c009ba5`;
no debe usarse como SHA esperado de una imagen reconstruida.

## Formato VHDL

El estilo se fija en `vsg.yaml` y la versión en `requirements-format.txt`:

```sh
python3 -m venv .venv-vsg
.venv-vsg/bin/python -m pip install -r requirements-format.txt
.venv-vsg/bin/python scripts/format_vhdl.py --check
.venv-vsg/bin/python scripts/format_vhdl.py
```

Usar el wrapper para aplicar formato: prepara las 30 fuentes RTL y los seis
bancos en un directorio temporal, verifica el estilo y compara sus tokens antes
de escribir. Ejecuta VSG con un solo proceso. Usa sangría de dos espacios y un solo espacio entre tokens, sin rellenar columnas
ni insertar líneas vacías en cada bloque. Conserva nombres, valores,
inicializaciones, mapas posicionales y pragmas de síntesis. Los recursos VHDL
generados se incluyen; tras regenerarlos, volver a aplicar el formato.

El manifiesto `validation/origen.json` conserva los hashes históricos originales;
no se reemplazan por los de los archivos formateados. El verificador de origen
acepta únicamente identidad de bytes o coincidencia del registro de procedencia
y de la huella léxica. La simulación sigue siendo necesaria para validar el diseño.

## Formato Python

Los nueve archivos Python de `scripts/` y `tools/` usan Ruff, con sangría de
cuatro espacios, comillas dobles y longitud objetivo de 100 caracteres. La
configuración está en `ruff.toml` y la versión se fija en `requirements-format.txt`.
Se utiliza el mismo entorno de las herramientas de formato VHDL:

```sh
.venv-vsg/bin/python -m pip install -r requirements-format.txt
.venv-vsg/bin/ruff format scripts tools
.venv-vsg/bin/ruff format --check scripts tools
python3 -m unittest discover -s tools/tests
```
