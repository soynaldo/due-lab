"""Auditoría limitada de Quartus127004 en las dos memorias de vídeo finales.

No silencia advertencias: exige que todos los datos MIF coincidan con los valores
VHDL y que no exista ninguna dirección que Quartus vaya a truncar.
"""

import json
from pathlib import Path
import re


def verify_mif(path, depth, width, expected):
    text = path.read_text()

    def number(key):
        m = re.search(r"\b" + key + r"\s*=\s*(\d+)\s*;", text)
        if not m:
            raise RuntimeError(f"MIF sin {key}: {path}")
        return int(m[1])

    if number("WIDTH") != width or number("DEPTH") != 4096:
        raise RuntimeError(f"Dimensiones MIF inesperadas: {path}")
    if not re.search(r"ADDRESS_RADIX\s*=\s*UNS\s*;", text) or not re.search(
        r"DATA_RADIX\s*=\s*BIN\s*;", text
    ):
        raise RuntimeError(f"Radix MIF inesperado: {path}")
    content = re.search(r"CONTENT\s+BEGIN(.*?)END\s*;", text, re.S)
    if not content:
        raise RuntimeError(f"Contenido MIF ausente: {path}")
    pairs = re.findall(r"(\d+)\s*:\s*([01]+)\s*;", content[1])
    residual = re.sub(r"\d+\s*:\s*[01]+\s*;", "", content[1]).strip()
    if residual or len(pairs) != depth or len(expected) != depth:
        raise RuntimeError(f"Datos MIF incompletos o inesperados: {path}")
    values = {int(a): int(v, 2) for a, v in pairs}
    if set(values) != set(range(depth)):
        raise RuntimeError(f"Direcciones MIF fuera de rango/duplicadas: {path}")
    if any(values[i] != value for i, value in enumerate(expected)):
        raise RuntimeError(f"Datos MIF distintos del RTL: {path}")
    return dict(
        declared_depth=4096,
        used_depth=depth,
        width=width,
        entries_verified=depth,
        truncated_entries=0,
    )


def check_critical_warnings(project, log):
    critical = [line for line in log.splitlines() if "Critical Warning" in line]
    results = []
    for line in critical:
        match = re.match(
            r'Critical Warning \(127004\): Memory depth \((2240|2400)\) in the design file differs from memory depth \(4096\) in the Memory Initialization File "([^"]+)" -- truncated remaining initial content value to fit RAM',
            line,
        )
        if not match:
            raise RuntimeError(f"Advertencia crítica no admitida: {line}")
        depth = int(match[1])
        path = Path(match[2]).resolve()
        if path.parent != (project / "db").resolve():
            raise RuntimeError("MIF fuera de la base local de Quartus")
        if depth == 2240 and re.fullmatch(
            r"instrument\.ram2_vga_instrument_[0-9a-f]+\.hdl\.mif", path.name
        ):
            source = (project / "rtl/instrument_assets.vhd").read_text()
            block = re.search(
                r"\bconstant\s+FONT_ROM\s*:\s*font_t\s*:=\s*\((.*?)\)\s*;", source, re.S | re.I
            )
            if not block:
                raise RuntimeError("No se puede contrastar FONT_ROM")
            expected = [int(value, 16) for value in re.findall(r'x"([0-9A-F]+)"', block[1], re.I)]
            result = verify_mif(path, 2240, 16, expected)
        elif depth == 2400 and re.fullmatch(
            r"instrument\.ram0_vga_instrument_[0-9a-f]+\.hdl\.mif", path.name
        ):
            if not re.search(
                r"tiles:tile_ram_t:=\(others=>to_unsigned\(32,12\)\)",
                re.sub(r"\s+", "", (project / "rtl/vga_instrument.vhd").read_text()),
                re.I,
            ):
                raise RuntimeError("La inicialización de tiles cambió; revisar auditoría")
            result = verify_mif(path, 2400, 12, [32] * 2400)
        else:
            raise RuntimeError(f"Memoria no admitida: {path}")
        result.update(file=path.name, warning=127004)
        results.append(result)
    out = project / "validation/memory-init-check.json"
    out.parent.mkdir(exist_ok=True)
    out.write_text(
        json.dumps(
            {
                "policy": "Solo127004 sin datos truncados y contrastado con RTL; otras críticas se rechazan.",
                "memories": results,
            },
            indent=2,
            ensure_ascii=False,
        )
        + "\n"
    )
