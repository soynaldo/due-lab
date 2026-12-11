#!/usr/bin/env python3
"""Flujo local secuencial: análisis, fit, imagen y simulaciones seleccionadas."""

import argparse
import contextlib

try:
    import fcntl
except ImportError:  # Windows
    fcntl = None
    import msvcrt
import hashlib
import json
import os
from pathlib import Path
import re
import shlex
import signal
import subprocess
import sys
import tempfile
import time
import uuid

from memory_init_check import check_critical_warnings

ROOT = Path(__file__).resolve().parents[1]
DEFAULT_PROJECT = ROOT


def digest(path):
    h = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            h.update(block)
    return h.hexdigest()


def fingerprint(paths, extra=None):
    return hashlib.sha256(
        json.dumps(
            {"files": {str(p.resolve()): digest(p) for p in sorted(set(paths))}, "extra": extra},
            sort_keys=True,
        ).encode()
    ).hexdigest()


def artifacts(paths):
    return {str(p.resolve()): digest(p) for p in paths if p.is_file()}


def valid(record, key):
    outputs = record.get("outputs", {})
    return (
        record.get("key") == key
        and bool(outputs)
        and all(Path(p).is_file() and digest(Path(p)) == sha for p, sha in outputs.items())
    )


def library_digest(path):
    files = sorted(f for f in path.rglob("*") if f.is_file())
    return fingerprint(files) if files else None


WINDOWS = os.name == "nt"


def memory_available():
    if WINDOWS:
        import ctypes

        class Status(ctypes.Structure):
            _fields_ = [
                ("dwLength", ctypes.c_ulong),
                ("dwMemoryLoad", ctypes.c_ulong),
                ("ullTotalPhys", ctypes.c_ulonglong),
                ("ullAvailPhys", ctypes.c_ulonglong),
                ("ullTotalPageFile", ctypes.c_ulonglong),
                ("ullAvailPageFile", ctypes.c_ulonglong),
                ("ullTotalVirtual", ctypes.c_ulonglong),
                ("ullAvailVirtual", ctypes.c_ulonglong),
                ("ullAvailExtendedVirtual", ctypes.c_ulonglong),
            ]

        status = Status()
        status.dwLength = ctypes.sizeof(Status)
        ctypes.windll.kernel32.GlobalMemoryStatusEx(ctypes.byref(status))
        return status.ullAvailPhys // (1024 * 1024)
    info = Path("/proc/meminfo").read_text()
    return int(re.search(r"^MemAvailable:\s+(\d+)", info, re.M)[1]) // 1024


def default_bins():
    if WINDOWS:
        root = Path(os.environ.get("QUARTUS_ROOTDIR", "C:/altera_lite/25.1std/quartus"))
        return root / "bin64", root.parent / "questa_fse/win64"
    return (
        Path.home() / "altera_lite/25.1std/quartus/bin",
        Path.home() / "altera_lite/25.1std/questa_fse/linux_x86_64",
    )


@contextlib.contextmanager
def execution_lock(description):
    owner = os.getuid() if hasattr(os, "getuid") else os.environ.get("USERNAME", "user")
    lockpath = Path(tempfile.gettempdir()) / f"dueprologic-workflow-{owner}.lock"
    with lockpath.open("a+") as lock:
        try:
            if fcntl:
                fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
            else:
                lock.seek(0)
                msvcrt.locking(lock.fileno(), msvcrt.LK_NBLCK, 1)
        except (BlockingIOError, OSError):
            raise RuntimeError(
                "Ya hay otra tarea del flujo activa. No se inicia una segunda."
            ) from None
        lock.seek(0)
        lock.truncate()
        lock.write(f"{os.getpid()} {description}\n")
        lock.flush()
        yield


class ToolError(RuntimeError):
    """La herramienta terminó con código distinto de cero (limpieza completada)."""


def run_process(command, *, cwd, log, timeout, min_available_mb=2048):
    available = memory_available()
    if available < min_available_mb:
        raise RuntimeError(
            f"RAM disponible {available} MiB; mínimo {min_available_mb} MiB. No se inicia la tarea."
        )
    log.parent.mkdir(parents=True, exist_ok=True)
    print(
        f"RUN: {shlex.join(map(str, command))}\n  RAM disponible: {available} MiB · log: {log}",
        flush=True,
    )
    start = time.monotonic()
    with log.open("w") as output:
        command = [
            str(c)
            + (
                ".exe"
                if WINDOWS
                and i == 0
                and not str(c).lower().endswith(".exe")
                and Path(str(c) + ".exe").is_file()
                else ""
            )
            for i, c in enumerate(command)
        ]
        if WINDOWS:
            proc = subprocess.Popen(
                command,
                cwd=cwd,
                stdout=output,
                stderr=subprocess.STDOUT,
                creationflags=subprocess.CREATE_NEW_PROCESS_GROUP,
            )
        else:
            proc = subprocess.Popen(
                command, cwd=cwd, stdout=output, stderr=subprocess.STDOUT, start_new_session=True
            )
        try:
            code = proc.wait(timeout=timeout)
            if code:
                raise ToolError(f"Proceso terminó con código {code}; revisar {log}")
        finally:
            # Interrupción/timeout: terminar también procesos hijos de Quartus/Questa.
            if WINDOWS:
                if proc.poll() is None:
                    subprocess.run(
                        ["taskkill", "/T", "/F", "/PID", str(proc.pid)], capture_output=True
                    )
                proc.wait()
            else:
                with contextlib.suppress(ProcessLookupError):
                    os.killpg(proc.pid, signal.SIGTERM)
                try:
                    proc.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    with contextlib.suppress(ProcessLookupError):
                        os.killpg(proc.pid, signal.SIGKILL)
                    proc.wait()
    print(f"OK: {time.monotonic() - start:.1f} s", flush=True)


class Flow:
    def __init__(self, args):
        self.args = args
        self.project = args.project.resolve()
        self.config = json.loads((self.project / "workflow.json").read_text())
        self.name = self.config.get("revision", "instrument")
        self.cache = self.project / ".workflow"
        self.cache.mkdir(exist_ok=True)
        self.statefile = self.cache / "state.json"
        try:
            self.state = json.loads(self.statefile.read_text())
        except (FileNotFoundError, json.JSONDecodeError):
            self.state = {}
        self.sources = [
            (self.project / line.strip()).resolve()
            for line in (self.project / "sources.txt").read_text().splitlines()
            if line.strip() and not line.lstrip().startswith("#")
        ]
        qb, sb = default_bins()
        self.qb = Path(os.environ.get("QUARTUS_BIN", str(qb)))
        self.sb = Path(os.environ.get("QUESTA_BIN", str(sb)))

    def save(self):
        tmp = self.statefile.with_suffix(".tmp")
        tmp.write_text(json.dumps(self.state, indent=2) + "\n")
        tmp.replace(self.statefile)

    def tool(self, name):
        p = (
            (self.sb if name in ("vlib", "vcom", "vsim") else self.qb)
            / (name + (".exe" if WINDOWS else ""))
        ).resolve()
        if not p.is_file():
            raise RuntimeError(f"No existe herramienta: {p}")
        # Identidad local; cambiar ruta, ejecutable o instalación invalida la caché.
        st = p.stat()
        parent = p.parent.stat()
        return [str(p), st.st_size, st.st_mtime_ns, parent.st_mtime_ns]

    def key(self, paths, tools=(), extra=None):
        return fingerprint(
            [Path(__file__), Path(__file__).with_name("memory_init_check.py"), *paths],
            [extra, [self.tool(tool) for tool in tools]],
        )

    def render_inputs(self):
        return [(self.project / Path(f)).resolve() for f in self.config.get("render_inputs", [])]

    def project_inputs(self):
        files = [*self.sources, self.project / "sources.txt"]
        # QSF/SDC/MIF/HEX y scripts locales de restricciones/ajustes, incluyendo
        # referencias fuera del proyecto. Rechazar configuraciones Tcl dinámicas.
        visited = set()

        def scan(path):
            path = path.resolve()
            if path in visited:
                return
            visited.add(path)
            files.append(path)
            if path.suffix not in (".qsf", ".sdc", ".tcl"):
                return
            for line in path.read_text().splitlines():
                tokens = shlex.split(line, comments=True)
                if not tokens:
                    continue
                if tokens[0] == "source" or (
                    tokens[0] == "set_global_assignment"
                    and "-name" in tokens
                    and tokens[tokens.index("-name") + 1]
                    in (
                        "VHDL_FILE",
                        "VERILOG_FILE",
                        "SYSTEMVERILOG_FILE",
                        "SDC_FILE",
                        "MIF_FILE",
                        "HEX_FILE",
                        "QIP_FILE",
                        "SOURCE_TCL_SCRIPT_FILE",
                    )
                ):
                    target = tokens[-1]
                    if any(c in target for c in "$[]"):
                        raise RuntimeError(f"Referencia dinámica sin resolver: {path}: {line}")
                    scan(self.project / target)

        for suffix in (".qpf", ".qsf", ".sdc"):
            scan(self.project / (self.name + suffix))
        for folder in (self.project, self.project / "rtl"):
            for pattern in ("*.mif", "*.hex"):
                files.extend(folder.glob(pattern))
        return files

    def run(self, command, log):
        run_process(
            command,
            cwd=self.project,
            log=log,
            timeout=self.args.timeout,
            min_available_mb=self.args.min_available_mb,
        )

    def cached(self, stage, key):
        if not self.args.force and valid(self.state.get(stage, {}), key):
            print(f"REUSE: {stage}; entradas y salidas coinciden.")
            return True
        return False

    def record(self, stage, key, outputs):
        missing = [str(p) for p in outputs if not p.is_file()]
        if missing:
            raise RuntimeError(f"Faltan resultados: {missing}")
        self.state[stage] = {"key": key, "outputs": artifacts(outputs)}
        self.save()

    def fit_key(self):
        return self.key(
            self.project_inputs(),
            ("quartus_sh", "quartus_map", "quartus_fit", "quartus_sta", "quartus_asm"),
            ["fit-v1", self.name],
        )

    def analyze(self):
        key = self.key(self.project_inputs(), ("quartus_map",), "analysis-and-elaboration")
        if self.cached("analyze", key):
            return
        self.state.pop("analyze", None)
        # Quartus puede modificar db/ y dejar resultados anteriores sin correspondencia.
        self.state.pop("fit", None)
        self.state.pop("package", None)
        self.save()
        log = self.project / "analysis.log"
        self.run([self.qb / "quartus_map", "--analysis_and_elaboration", self.name], log)
        self.record("analyze", key, [log])

    def fit(self):
        key = self.fit_key()
        if self.cached("fit", key):
            return
        self.state.pop("fit", None)
        self.state.pop("package", None)
        self.save()
        # Retirar imagen distribuible antigua antes de una nueva compilación.
        for name in (f"{self.name}.spi.bin", "image.json"):
            (self.project / "output_files" / name).unlink(missing_ok=True)
        log = self.project / "build.log"
        self.run([self.qb / "quartus_sh", "--flow", "compile", self.name], log)
        out = self.project / "output_files"
        summary = out / f"{self.name}.sta.summary"
        slacks = [
            float(v) for v in re.findall(r"^Slack\s*:\s*(-?[0-9.]+)", summary.read_text(), re.M)
        ]
        if not slacks or min(slacks) < 0:
            raise RuntimeError("Fit sin aprobar: revisar temporización o advertencias críticas.")
        check_critical_warnings(self.project, log.read_text())
        outputs = [
            log,
            summary,
            self.project / "validation/memory-init-check.json",
            *[out / f"{self.name}.{ext}" for ext in ("sof", "fit.summary", "fit.rpt", "pin")],
        ]
        self.record("fit", key, outputs)

    def package(self):
        fitkey = self.fit_key()
        if not valid(self.state.get("fit", {}), fitkey):
            raise RuntimeError(
                "No hay fit vigente y verificado. Ejecuta primero build.sh (no se recompila implícitamente)."
            )
        out = self.project / "output_files"
        sof = out / f"{self.name}.sof"
        key = self.key([sof], ("quartus_cpf",), [fitkey, "EPCS4", "ASx1", "reverse-bit-order"])
        if self.cached("package", key):
            return
        self.state.pop("package", None)
        self.save()
        for name in (f"{self.name}.spi.bin", "image.json"):
            (out / name).unlink(missing_ok=True)
        pof, rpd = (out / f"{self.name}.{ext}" for ext in ("pof", "rpd"))
        self.run(
            [self.qb / "quartus_cpf", "-c", "-d", "EPCS4", "-m", "ASx1", sof, pof],
            self.project / "conversion.log",
        )
        self.run([self.qb / "quartus_cpf", "-c", pof, rpd], self.project / "conversion-rpd.log")
        data = rpd.read_bytes()
        if len(data) != 524288 or data[32:40].hex() != "6af7f7f7f7f7f7f3":
            raise RuntimeError("Tamaño/cabecera RPD inesperados; imagen SPI no generada.")
        spi = data.translate(bytes(int(f"{n:08b}"[::-1], 2) for n in range(256)))
        image = out / f"{self.name}.spi.bin"
        image.write_bytes(spi)
        (out / "image.json").write_text(
            json.dumps(
                {
                    "source": rpd.name,
                    "conversion": "reverse bits within each byte",
                    "bytes": len(spi),
                    "sha256": hashlib.sha256(spi).hexdigest(),
                    "fit_key": fitkey,
                },
                indent=2,
            )
            + "\n"
        )
        self.record("package", key, [pof, rpd, image, out / "image.json"])
        print("Imagen preparada; no se ha programado hardware.")

    @staticmethod
    def python_environment():
        import importlib.metadata

        versions = {}
        for package in ("Pillow", "pyserial"):
            try:
                versions[package] = importlib.metadata.version(package)
            except importlib.metadata.PackageNotFoundError:
                versions[package] = None
        return versions

    def verify(self):
        # Solo lectura: no analiza, simula, compila, convierte ni programa.
        fitkey = self.fit_key()
        if not valid(self.state.get("fit", {}), fitkey):
            raise RuntimeError("Fit ausente u obsoleto; ejecutar fit.")
        out = self.project / "output_files"
        key = self.key(
            [out / f"{self.name}.sof"],
            ("quartus_cpf",),
            [fitkey, "EPCS4", "ASx1", "reverse-bit-order"],
        )
        if not valid(self.state.get("package", {}), key):
            raise RuntimeError("Imagen ausente u obsoleta; ejecutar package.")
        tests = self.config.get("tests", {})
        if not tests:
            raise RuntimeError("No hay pruebas registradas: integración aún no validable.")
        library = self.state.get("library", {})
        if any(spec.get("bench") for spec in tests.values()):
            rtlkey = self.key(
                self.sources + [self.project / "sources.txt"], ("vcom", "vlib"), "VHDL-2008"
            )
            if library.get("key") != rtlkey or library.get("digest") != library_digest(
                self.cache / "work"
            ):
                raise RuntimeError("Biblioteca de simulación ausente u obsoleta.")
        for name, spec in tests.items():
            if spec.get("bench"):
                key = self.key(
                    [self.project / spec["source"], self.project / "simulation/run.do"],
                    ("vsim", "vcom"),
                    [library.get("epoch"), spec],
                )
            else:
                key = self.key(
                    [self.project / f for f in spec["inputs"]],
                    extra=[spec, sys.version, sys.executable, self.python_environment()],
                )
            if not valid(self.state.get(f"sim:{name}", {}), key):
                raise RuntimeError(f"Prueba ausente u obsoleta: {name}")
        video = [name for name in tests if name.startswith("video")]
        if video:
            inputs = [
                self.project / "render_frame.py",
                self.project / "generate_assets.py",
                *[self.project / f for n in video for f in tests[n].get("outputs", [])],
                *self.render_inputs(),
            ]
            key = self.key(
                inputs,
                extra=[
                    sys.version,
                    sys.executable,
                    self.python_environment(),
                    self.config.get("render_outputs", []),
                ],
            )
            if not valid(self.state.get("render", {}), key):
                raise RuntimeError("Render ausente u obsoleto; ejecutar simulaciones con --render.")
        print("PASS: fit, imagen, pruebas y render corresponden a las entradas actuales.")

    def simulate(self):
        tests = self.config.get("tests", {})
        selected = list(tests) if self.args.full else self.args.test
        if not selected:
            raise RuntimeError(
                "Selecciona --test NOMBRE o --full. No se lanza toda la batería por defecto."
            )
        if any(name not in tests for name in selected):
            raise RuntimeError(
                f"Prueba desconocida. Disponibles: {', '.join(tests) or 'ninguna (integración pendiente)'}"
            )
        vhdl = [name for name in selected if tests[name].get("bench")]
        lib = self.cache / "work"
        # Ruta relativa al proyecto (cwd de las herramientas): vsim interpreta
        # mal la letra de unidad de Windows en -lib.
        libarg = os.path.relpath(lib, self.project).replace(os.sep, "/")
        if vhdl:
            rtlkey = self.key(
                self.sources + [self.project / "sources.txt"], ("vcom", "vlib"), "VHDL-2008"
            )
            old = self.state.get("library", {})
            if (
                self.args.force
                or old.get("key") != rtlkey
                or old.get("digest") != library_digest(lib)
            ):
                import shutil

                self.state.pop("library", None)
                self.save()
                shutil.rmtree(lib, ignore_errors=True)
                self.run([self.sb / "vlib", libarg], self.cache / "vlib.log")
                self.run(
                    [self.sb / "vcom", "-2008", "-work", libarg, *self.sources],
                    self.project / "simulation/compile.log",
                )
                self.state["library"] = dict(
                    key=rtlkey, digest=library_digest(lib), epoch=uuid.uuid4().hex, benches={}
                )
                self.save()
        for name in selected:
            spec = tests[name]
            stage = f"sim:{name}"
            if spec.get("bench"):
                source = self.project / spec["source"]
                script = self.project / "simulation/run.do"
                libstate = self.state["library"]
                key = self.key([source, script], ("vsim", "vcom"), [libstate["epoch"], spec])
                if self.cached(stage, key):
                    continue
                self.state.pop(stage, None)
                self.save()
                benchkey = self.key([source], ("vcom",), libstate["epoch"])
                if libstate["benches"].get(str(source)) != benchkey:
                    self.run(
                        [self.sb / "vcom", "-2008", "-work", libarg, source],
                        self.cache / f"compile-{spec['bench']}.log",
                    )
                    libstate["benches"][str(source)] = benchkey
                    libstate["digest"] = library_digest(lib)
                    self.save()
                log = self.project / spec.get("log", f"simulation/{name}.log")
                # No reutilizar un volcado dejado por una ejecución incompleta.
                outputs = [self.project / f for f in spec.get("outputs", [])]
                for path in outputs:
                    path.unlink(missing_ok=True)
                self.run(
                    [
                        self.sb / "vsim",
                        "-c",
                        "-lib",
                        libarg,
                        spec["bench"],
                        *spec.get("args", []),
                        "-do",
                        script,
                    ],
                    log,
                )
                report = log.read_text(errors="replace")
                if (
                    "PASS:" not in report
                    or re.search(r"\*\*\s+(?:Error|Fatal)|severity\s+failure", report, re.I)
                    or re.search(r"Errors:\s*[1-9]", report)
                ):
                    raise RuntimeError(f"Simulación sin PASS válido: {log}")
                libstate["digest"] = library_digest(lib)
                self.record(stage, key, [log, *outputs])
            else:
                # Pruebas Python de host sin dispositivos conectados.
                paths = [self.project / f for f in spec["inputs"]]
                key = self.key(
                    paths, extra=[spec, sys.version, sys.executable, self.python_environment()]
                )
                if self.cached(stage, key):
                    continue
                self.state.pop(stage, None)
                self.save()
                log = self.project / f"simulation/{name}.log"
                self.run([sys.executable, self.project / spec["script"]], log)
                if "PASS:" not in log.read_text():
                    raise RuntimeError(f"Prueba sin PASS: {log}")
                self.record(stage, key, [log])
        if self.args.render:
            current_rtl = self.key(
                self.sources + [self.project / "sources.txt"], ("vcom", "vlib"), "VHDL-2008"
            )
            library = self.state.get("library", {})
            if library.get("key") != current_rtl or library.get("digest") != library_digest(lib):
                raise RuntimeError(
                    "La biblioteca de simulación no coincide con las fuentes actuales."
                )
            # El renderizador actual consume el conjunto completo de escenas.
            video = [n for n in tests if n.startswith("video")]
            for name in video:
                record = self.state.get(f"sim:{name}", {})
                if not record or not valid(record, record.get("key")):
                    raise RuntimeError(
                        "Render requiere las escenas vigentes: usa simulate.sh --full --render."
                    )
                source = self.project / tests[name]["source"]
                key = self.key(
                    [source, self.project / "simulation/run.do"],
                    ("vsim", "vcom"),
                    [self.state.get("library", {}).get("epoch"), tests[name]],
                )
                if record["key"] != key:
                    raise RuntimeError(f"Escena obsoleta: {name}; simúlala antes de renderizar.")
            inputs = [
                self.project / "render_frame.py",
                self.project / "generate_assets.py",
                *[self.project / f for n in video for f in tests[n].get("outputs", [])],
            ]
            key = self.key(
                inputs + self.render_inputs(),
                extra=[
                    sys.version,
                    sys.executable,
                    self.python_environment(),
                    self.config.get("render_outputs", []),
                ],
            )
            if not self.cached("render", key):
                self.state.pop("render", None)
                self.save()
                log = self.project / "simulation/render.log"
                self.run([sys.executable, self.project / "render_frame.py"], log)
                self.record(
                    "render",
                    key,
                    [
                        log,
                        *[self.project / f"simulation/scene{i}.png" for i in range(len(video))],
                        *[self.project / f for f in self.config.get("render_outputs", [])],
                    ],
                )


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "stage", choices=["status", "analyze", "fit", "package", "simulate", "verify"]
    )
    parser.add_argument("--project", type=Path, default=DEFAULT_PROJECT)
    parser.add_argument(
        "--test", action="append", default=[], help="Prueba exacta; repetible. Ver status."
    )
    parser.add_argument(
        "--full", action="store_true", help="Toda la batería registrada del proyecto"
    )
    parser.add_argument(
        "--render", action="store_true", help="Renderizar después de comprobar todas las escenas"
    )
    parser.add_argument("--force", action="store_true", help="No reutilizar la etapa solicitada")
    parser.add_argument("--min-available-mb", type=int, default=2048)
    parser.add_argument("--timeout", type=int, default=1200, help="Máximo por proceso, segundos")
    args = parser.parse_args()
    if args.min_available_mb < 0 or args.timeout <= 0:
        parser.error("Límites de memoria/tiempo inválidos")
    if args.full and args.test:
        parser.error("Usa --full o --test, no ambos")
    with execution_lock(f"{args.project} {args.stage}"):
        flow = Flow(args)
        if args.stage == "status":
            print(f"Proyecto: {flow.project}\nRAM disponible: {memory_available()} MiB")
            print("Pruebas: " + (", ".join(flow.config.get("tests", {})) or "sin registrar"))
            print(
                "Etapas registradas (la vigencia se verifica al ejecutarlas): "
                + ", ".join(flow.state)
            )
        else:
            getattr(flow, args.stage)()


if __name__ == "__main__":

    def stop(signum, frame):
        raise InterruptedError(f"Ejecución interrumpida por señal {signum}")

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
