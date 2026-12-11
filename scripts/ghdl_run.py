#!/usr/bin/env python3
"""Ejecuta con GHDL las pruebas registradas en workflow.json de un ensayo.

Alternativa a Questa cuando su licencia no está disponible. Usa la misma lista de fuentes
(sources.txt) y los mismos bancos y genéricos (-gNOMBRE=valor) que el flujo común.

  python scripts/ghdl_run.py --project . --test controls
  python scripts/ghdl_run.py --project . --full
"""

import argparse, json, os, shutil, signal, subprocess, sys, time
from pathlib import Path
from workflow import ToolError, execution_lock, run_process


def find_ghdl():
    for c in (
        os.environ.get("GHDL"),
        shutil.which("ghdl"),
        Path(os.environ.get("LOCALAPPDATA", "")) / "ghdl" / "bin" / "ghdl.exe",
    ):
        if c and Path(c).is_file():
            return str(c)
    sys.exit("No se encontró GHDL: define GHDL o instálalo en %LOCALAPPDATA%\\ghdl")


def run(cmd, cwd, timeout, log, min_available_mb):
    try:
        run_process(cmd, cwd=cwd, log=log, timeout=timeout, min_available_mb=min_available_mb)
    except ToolError:
        return 1, log.read_text(errors="replace")
    return 0, log.read_text(errors="replace")


def main():
    ap = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter
    )
    ap.add_argument("--project", required=True, type=Path)
    ap.add_argument("--test", action="append", default=[])
    ap.add_argument("--full", action="store_true")
    ap.add_argument("--timeout", type=int, default=3600)
    ap.add_argument("--min-available-mb", type=int, default=2048)
    args = ap.parse_args()
    if args.full and args.test:
        ap.error("Usa --full o --test, no ambos")
    if args.timeout <= 0 or args.min_available_mb < 0:
        ap.error("Limites de memoria/tiempo invalidos")
    with execution_lock(f"{args.project} GHDL"):
        execute(args)


def execute(args):
    project = args.project.resolve()
    ghdl = find_ghdl()
    wf = json.loads((project / "workflow.json").read_text(encoding="utf-8"))
    tests = wf.get("tests", {})
    names = list(tests) if args.full else args.test
    if not names:
        sys.exit("Indica --test NOMBRE o --full. Disponibles: " + ", ".join(tests))
    unknown = [n for n in names if n not in tests]
    if unknown:
        sys.exit("Prueba desconocida: " + ", ".join(unknown))
    work = project / "simulation" / "ghdl"
    work.mkdir(parents=True, exist_ok=True)
    (project / "simulation").mkdir(exist_ok=True)
    common = [
        "--std=08",
        "-frelaxed",
        "--ieee=standard",
        f"--workdir={work}",
        "-Wno-hide",
        "-Wno-shared",
    ]
    sources = [s.strip() for s in (project / "sources.txt").read_text().splitlines() if s.strip()]
    logs = project / "simulation" / "ghdl-logs"
    for index, s in enumerate(sources):
        code, out = run(
            [ghdl, "-a", *common, str((project / s).resolve())],
            project,
            args.timeout,
            logs / f"analyze-{index}.log",
            args.min_available_mb,
        )
        if code:
            print(out)
            sys.exit(f"FALLO al analizar {s}")
    failed = []
    for name in names:
        t = tests.get(name)
        if t is None:
            sys.exit(f"Prueba desconocida: {name}")
        if "script" in t:
            start = time.monotonic()
            code, out = run(
                [sys.executable, str(project / t["script"])],
                project,
                args.timeout,
                logs / f"{name}.log",
                args.min_available_mb,
            )
        else:
            code, out = run(
                [ghdl, "-a", *common, str((project / t["source"]).resolve())],
                project,
                args.timeout,
                logs / f"analyze-{name}.log",
                args.min_available_mb,
            )
            if code:
                print(out)
                failed.append(name)
                continue
            start = time.monotonic()
            gen = [a for a in t.get("args", []) if a.startswith("-g")]
            code, out = run(
                [
                    ghdl,
                    "--elab-run",
                    *common,
                    t["bench"],
                    *gen,
                    "--ieee-asserts=disable-at-0",
                    "--assert-level=error",
                ],
                project,
                args.timeout,
                logs / f"{name}.log",
                args.min_available_mb,
            )
        dt = time.monotonic() - start
        lines = [l for l in out.splitlines() if l.strip()]
        tail = "\n".join(lines[-6:])
        if code:
            failed.append(name)
            print(f"FALLO {name} ({dt:.1f} s)\n{tail}")
        else:
            print(f"OK {name} ({dt:.1f} s)" + (f"\n{tail}" if tail else ""))
    if failed:
        sys.exit("Fallaron: " + ", ".join(failed))


if __name__ == "__main__":

    def stop(signum, frame):
        raise InterruptedError(f"Ejecucion interrumpida por senal {signum}")

    signal.signal(signal.SIGTERM, stop)
    try:
        main()
    except (
        RuntimeError,
        FileNotFoundError,
        subprocess.TimeoutExpired,
        InterruptedError,
        KeyboardInterrupt,
    ) as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        sys.exit(1)
