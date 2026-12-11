# Conexiones finales

Los números FPGA corresponden al encapsulado EP4CE6E22C8; UB es el nombre de la
señal en el esquema de la DueProLogic. La tabla se extrae del QSF final.

| Señal del diseño | DueProLogic | Pin FPGA |
|---|---|---:|
| `clk_100` | Reloj100 MHz | 88 |
| `vga_g[0]` | UB23 | 114 |
| `vga_g[1]` | UB25 | 112 |
| `vga_g[2]` | UB27 | 110 |
| `vga_g[3]` | UB29 | 105 |
| `vga_r[0]` | UB31 | 103 |
| `vga_r[1]` | UB33 | 100 |
| `vga_r[2]` | UB35 | 98 |
| `vga_r[3]` | UB37 | 51 |
| `vga_b[0]` | UB39 | 87 |
| `vga_b[1]` | UB41 | 85 |
| `vga_b[2]` | UB43 | 83 |
| `vga_b[3]` | UB45 | 77 |
| `vga_hsync_n` | UB49 | 75 |
| `vga_vsync_n` | UB51 | 71 |
| `dac0_cs_n` | UB16 | 127 |
| `dac0_sck` | UB17 | 128 |
| `dac0_sdi` | UB18 | 129 |
| `dac1_cs_n` | UB19 | 132 |
| `dac1_sck` | UB20 | 133 |
| `dac1_sdi` | UB21 | 135 |
| `touch_rx` | UB22 | 115 |
| `touch_tx` | UB24 | 113 |
| `sd_sck` | UB13 | 54 |
| `sd_cmd` | UB12 | 67 |
| `sd_dat3` | UB11 | 66 |
| `sd_dat0` | UB14 | 55 |
| `diag_rx` | UB0 | 136 |
| `diag_tx` | UB1 | 137 |

## DAC

Dos MCP4921 con VDD y VREF a3,3 V, GND común y LDAC aGND. Cada chip usa su propia
selección, reloj y entrada de datos. Las tramas SPI incluyen los12 bits del código.
Los valores de amplitud y centro son nominales: dependen de la referencia real.

## VGA

En cada componente, bit0 es el de menor peso:4 kΩ, bit1:2 kΩ, bit2:1 kΩ y bit3:510 Ω.
Las resistencias ponderadas convergen en la entrada de color correspondiente del
conector VGA. HSYNC y VSYNC van separados; no se unen entre sí. GND común.

## Touch y SD

RX y TX se nombran desde la FPGA. La adaptación RS-232 se realiza con SP3232 a
3,3 V; los niveles RS-232 no se conectan directamente al FPGA. El controlador
táctil usa UART de aproximadamente9600 baudios. La SD utiliza el socket propio
de la placa y SPI; las líneas DAT1/DAT2 no se usan en esta versión.

La UART `diag_*` está excluida por `DIAGNOSTIC=false`; no se necesita conectarla
para el funcionamiento normal.
