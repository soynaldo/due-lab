#!/usr/bin/env python3
"""Apply/check the project's pinned VSG style without changing VHDL tokens."""

import argparse
import importlib.metadata
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

from vhdl_layout import expand, finish, tokens

ROOT = Path(__file__).resolve().parents[1]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="Comprobar estilo sin escribir")
    args = parser.parse_args()
    try:
        version = importlib.metadata.version("vsg")
    except importlib.metadata.PackageNotFoundError:
        parser.error("Instalar requirements-format.txt en .venv-vsg y usar su Python")
    if version != "3.36.0":
        parser.error(f"VSG {version}; se requiere 3.36.0")
    files = sorted([*ROOT.glob("rtl/*.vhd"), *ROOT.glob("tests/*.vhd")])
    command = [
        sys.executable,
        "-c",
        "from vsg.__main__ import main; main()",
        "-c",
        str(ROOT / "vsg.yaml"),
        "-p",
        "1",
        "-of",
        "summary",
    ]
    if args.check:
        result = subprocess.run(command + ["-f", *map(str, files)], cwd=ROOT).returncode
        padded = [str(p.relative_to(ROOT)) for p in files if finish(p.read_text()) != p.read_text()]
        if padded:
            print("Formato compacto pendiente: " + ", ".join(padded))
        return result or int(bool(padded))
    # Only publish files once the entire staged batch passes style and token checks.
    with tempfile.TemporaryDirectory(prefix="due-lab-vsg-") as folder:
        stage = Path(folder)
        staged = []
        originals = {}
        for path in files:
            target = stage / path.relative_to(ROOT)
            target.parent.mkdir(parents=True, exist_ok=True)
            originals[path] = path.read_text()
            target.write_text(expand(originals[path]))
            staged.append(target)
        for attempt in range(4):
            result = subprocess.run(
                command + ["--fix", "-f", *map(str, staged)],
                cwd=ROOT,
                capture_output=True,
                text=True,
            )
            if result.returncode == 0:
                break
            if result.returncode != 1 or "Traceback" in result.stderr:
                print(result.stdout + result.stderr)
                return result.returncode or 1
        else:
            print(result.stdout + result.stderr)
            return 1
        for path, target in zip(files, staged):
            target.write_text(finish(target.read_text()))
            if tokens(originals[path]) != tokens(target.read_text()):
                raise RuntimeError(
                    f"VSG cambió tokens: {path.relative_to(ROOT)}; no se aplica el lote"
                )
        result = subprocess.run(
            command + ["-f", *map(str, staged)], cwd=ROOT, capture_output=True, text=True
        )
        if result.returncode:
            print(result.stdout + result.stderr)
            return result.returncode
        changed = 0
        for path, target in zip(files, staged):
            if path.read_bytes() != target.read_bytes():
                shutil.copyfile(target, path)
                changed += 1
        print(f"PASS: {len(files)} archivos; {changed} modificados; tokens preservados.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
