#!/usr/bin/env python3
"""Comprueba dependencias locales y procedencia del RTL, incluido su formato."""

import hashlib
import json
from pathlib import Path
import shlex
import sys

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "scripts"))
from vhdl_layout import fingerprint


def local_file(name):
    path = (ROOT / name).resolve()
    if not path.is_relative_to(ROOT) or not path.is_file():
        raise ValueError(f"Dependencia externa o ausente: {name}")
    return path


def main():
    sources = [
        line.strip() for line in (ROOT / "sources.txt").read_text().splitlines() if line.strip()
    ]
    for name in sources:
        local_file(name)
    qsf_sources = []
    for line in (ROOT / "instrument.qsf").read_text().splitlines():
        tokens = shlex.split(line, comments=True)
        if "-name" in tokens:
            key = tokens[tokens.index("-name") + 1]
            if key in ("VHDL_FILE", "SDC_FILE", "MIF_FILE", "HEX_FILE", "QIP_FILE"):
                local_file(tokens[-1])
            if key == "VHDL_FILE":
                qsf_sources.append(tokens[-1])
    if qsf_sources != sources:
        raise ValueError("sources.txt y QSF no coinciden")
    manifest = json.loads((ROOT / "validation/origen.json").read_text())
    format_path = ROOT / "validation/formato-vhdl.json"
    formatted = {}
    if format_path.exists():
        formatted = {entry["file"]: entry for entry in json.loads(format_path.read_text())["files"]}
    for entry in manifest["files"]:
        path = local_file(entry["file"])
        if hashlib.sha256(path.read_bytes()).hexdigest() != entry["sha256"]:
            record = formatted.get(entry["file"])
            if (
                not record
                or record["original_sha256"] != entry["sha256"]
                or fingerprint(path.read_text()) != record["tokens_sha256"]
            ):
                raise ValueError(
                    f"RTL distinto al de la entrega más allá del formato: {entry['file']}"
                )
    wf = json.loads((ROOT / "workflow.json").read_text())
    for spec in wf["tests"].values():
        local_file(spec["source"])
    print(
        f"PASS: {len(sources)} fuentes RTL verificadas contra la entrega (bytes o tokens); {len(wf['tests'])} casos; todas las dependencias son locales."
    )


if __name__ == "__main__":
    main()
