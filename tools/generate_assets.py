#!/usr/bin/env python3
"""Recursos gráficos de Instrumento: fuente AA2, templates y máscaras estáticas."""

from pathlib import Path
import json
from PIL import Image, ImageDraw, ImageFont

p = Path(__file__).resolve().parents[1]
root = p
fontfile = str(root / "assets/fonts/DejaVuSans.ttf")
bigfont = ImageFont.truetype(fontfile, 26)
# Texto pequeño: DejaVu Sans Condensed con hinting, tinta centrada en la celda
# de 8 px (evita los huecos de 'I', 'i', 'l'); los glifos más anchos que la
# celda (M, W, m, w) se rehacen a 4x y se comprimen en horizontal.
smallfile = str(root / "assets/fonts/DejaVuSansCondensed.ttf")
small = ImageFont.truetype(smallfile, 12)
small4 = ImageFont.truetype(smallfile, 48)
# Acentos en códigos ASCII que la interfaz no usa.
ACCENTS = {"á": "{", "í": "}", "ó": "~", "ú": "`"}


def cell(ch):
    big = Image.new("L", (32, 16))
    ImageDraw.Draw(big).text((8, 1), ch, font=small, fill=255)
    box = big.getbbox()
    im = Image.new("L", (8, 16))
    if not box:
        return im
    l, _, r, _ = box
    ink = big.crop((l, 0, r, 16))
    if r - l > 8:
        hi = Image.new("L", (128, 64))
        ImageDraw.Draw(hi).text((32, 4), ch, font=small4, fill=255)
        l, _, r, _ = hi.getbbox()
        ink = hi.crop((l, 0, r, 64)).resize((8, 16), Image.BOX)
    im.paste(ink, ((8 - ink.width + 1) // 2, 0))
    return im


glyphs = []
inverse = {v: k for k, v in ACCENTS.items()}
for code in range(32, 128):
    glyphs.append(cell(inverse.get(chr(code), chr(code))))
for ch in "0123456789.":
    im = Image.new("L", (16, 32))
    ImageDraw.Draw(im).text((0, -1), ch, font=bigfont, fill=255)
    for dy in (0, 16):
        for dx in (0, 8):
            glyphs.append(im.crop((dx, dy, dx + 8, dy + 16)))
rows = [
    sum(((im.getpixel((x, y)) * 3 + 127) // 255) << (14 - 2 * x) for x in range(8))
    for im in glyphs
    for y in range(16)
]
pages = [[32] * 2400 for _ in range(2)]


def ascii_ui(s):
    return "".join(ACCENTS.get(ch, ch) for ch in s)


def text(pg, c, r, s):
    s = ascii_ui(s)
    assert c + len(s) <= 80 and all(32 <= ord(ch) < 128 for ch in s)
    for i, ch in enumerate(s):
        pages[pg][r * 80 + c + i] = ord(ch)


def mark(pg, c, r, n, code):
    for i in range(n):
        pages[pg][r * 80 + c + i] = code


for pg in range(2):
    text(pg, 2, 1, "DUE/LAB")
    text(pg, 2, 5, "GEN")
    text(pg, 2, 9, "LOG")
    text(pg, 2, 13, "PRO")
    text(pg, 2, 17, "SD")
    text(pg, 2, 28, "AJU")
text(0, 16, 1, "Generador")
text(0, 39, 1, "Dos canales")
mark(0, 61, 1, 17, 10)
for ch, c in [(0, 10), (1, 46)]:
    text(0, c, 4, f"CH{ch + 1}")
    mark(0, c + 5, 4, 11, 21 + ch)
    mark(0, c + 1, 5, 10, 1 + ch)
mark(0, 38, 4, 2, 3)
mark(0, 74, 4, 2, 4)
for c, s in [(14, "Seno"), (32, "Cuadrada"), (50, "Triangular"), (68, "Sierra")]:
    text(0, c, 8, s)
text(0, 10, 11, "VISTA PREVIA")
text(0, 8, 12, "3.3")
text(0, 8, 17, "1.65")
text(0, 8, 21, "0 V")
text(0, 10, 23, "CH1")
text(0, 16, 23, "CH2")
text(0, 22, 23, "Vista nominal")
for r, label, code in [(11, "FRECUENCIA", 5), (16, "AMPLITUD NOM.", 6), (20, "CENTRO NOM.", 7)]:
    text(0, 55, r, label)
    for rr in (r + 1, r + 2):
        mark(0, 55, rr, 12, code)
mark(0, 74, 13, 4, 19)
text(0, 74, 18, "Vpp")
text(0, 76, 22, "V")
mark(0, 10, 25, 30, 8)
text(0, 10, 27, "Selecciona y ajusta con - / +")
text(0, 43, 26, "Paso")
mark(0, 48, 26, 9, 9)
text(0, 9, 29, "100 kS/s por canal")
text(0, 42, 29, "CH1 y CH2 independientes")
text(1, 10, 4, "AJUSTES")
text(1, 10, 6, "Apariencia del instrumento")
for r, label in [(9, "Clásico"), (13, "Claro"), (18, "Telemetría")]:
    text(1, 12, r, label)
text(1, 12, 26, "Volver al generador")
text(1, 10, 23, "Preferencia de tema volátil")
strings = [
    "",
    "Hz",
    "kHz",
    "Vpp",
    "ON",
    "DC",
    "Frecuencia",
    "Amplitud",
    "Centro",
    "",
    "Pausar ambas",
    "Activar ambas",
    "",
    "",
    "",
    "Actual",
    "Seno",
    "Cuadrada",
    "Triangular",
    "Sierra",
] + [""] * 12
stringbytes = [ord(c) for s in strings for c in s.ljust(32)]


def constant(name, typ, values, width):
    s = [f"constant {name}:{typ}:=("]
    for i in range(0, len(values), 16):
        s.append(
            ",".join(f'x"{v:0{width}X}"' for v in values[i : i + 16])
            + ("," if i + 16 < len(values) else "")
        )
    return "\n".join(s) + "\n);\n"


prefix = "library ieee;use ieee.std_logic_1164.all;use ieee.numeric_std.all;\n"
package = (
    prefix
    + "package instrument_assets is\ntype font_t is array(0 to 2239) of unsigned(15 downto 0);\ntype template_t is array(0 to 8191) of unsigned(7 downto 0);\ntype mask_t is array(0 to 2047) of unsigned(7 downto 0);\n"
)
package += constant("FONT_ROM", "font_t", rows, 4) + constant(
    "TEMPLATES", "template_t", pages[0] + pages[1] + [32] * 3392, 2
)
assetfolder = root / "assets/icons"
manifest = json.loads((assetfolder / "manifest.json").read_text())
# Ocho iconos usados, cuatro píxeles AA2 por byte. No guardar power ni
# la esquina que ya resuelve la geometría compartida.
maskblob = (assetfolder / "masks.bin").read_bytes()
packed = []
icon_count = 0
for asset in manifest["assets"]:
    if asset["name"] in ("power", "rounded_corner"):
        continue
    pixels = []
    for byte in maskblob[asset["offset"] : asset["offset"] + asset["length"]]:
        pixels.append(((byte >> 4) + 2) // 5)
        pixels.append(((byte & 15) + 2) // 5)
    for i in range(0, len(pixels), 4):
        packed.append(
            (pixels[i] << 6) | (pixels[i + 1] << 4) | (pixels[i + 2] << 2) | pixels[i + 3]
        )
    # Offset virtual en nibbles de cuatro bits; icon_address lo convierte a píxeles.
    package += f"constant ICON_{asset['name'].upper()}:natural:={icon_count * 512};\n"
    icon_count += 1
assert len(packed) == 2048
package += constant("MASK_ROM", "mask_t", packed, 2)
package += "end;\n"
(p / "rtl/instrument_assets.vhd").write_text(package, newline="\n")
(p / "rtl/instrument_strings.vhd").write_text(
    prefix
    + "package instrument_strings is\ntype strings_t is array(0 to 1023) of unsigned(7 downto 0);\n"
    + constant("STRINGS", "strings_t", stringbytes, 2)
    + "end;\n",
    newline="\n",
)
print("AA2: 140 glifos, 4480 bytes. Templates útiles/ROM: 4800/8192 bytes. Iconos AA2: 2048 bytes.")
