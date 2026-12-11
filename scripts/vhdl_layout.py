"""Whitespace-only expansion and lexical fingerprint for compact VHDL sources."""

import hashlib
import json
import re

# Strings/comments are consumed before punctuation; '--' and ';' inside a
# string therefore never become comments or statement separators.
LEX = re.compile(
    r'--[^\r\n]*|"(?:[^"\r\n]|"")*"|\\[^\\\r\n]+\\|\'[^\r\n]\'|[0-9][0-9_]*#[0-9A-Fa-f_]+(?:\.[0-9A-Fa-f_]+)?#(?:[Ee][+-]?[0-9][0-9_]*)?|[0-9][0-9_]*(?:\.[0-9][0-9_]*)?(?:[Ee][+-]?[0-9][0-9_]*)?|[A-Za-z][A-Za-z0-9_]*|\s+|:=|<=|>=|=>|/=|\*\*|<>|\?=|\?/=?|.',
    re.S,
)


def tokens(text):
    result = []
    for match in LEX.finditer(text):
        value = match.group()
        if value.isspace():
            continue
        if value.startswith("--"):
            # Synthesis pragmas can affect hardware and must be preserved.
            if re.search(r"\b(synthesis|synopsys|pragma)\b", value, re.I):
                result.append(" ".join(value.lower().split()))
            continue
        result.append(value.lower() if re.fullmatch(r"[A-Za-z][A-Za-z0-9_]*", value) else value)
    return result


def fingerprint(text):
    encoded = json.dumps(tokens(text), ensure_ascii=False, separators=(",", ":")).encode()
    return hashlib.sha256(encoded).hexdigest()


def expand(text):
    """Expose packed statements to VSG without adding/removing lexical tokens."""
    out = []
    previous = ""
    for match in LEX.finditer(text):
        value = match.group()
        word = value.lower()
        if value.startswith("--"):
            out.append(value)
            continue
        if value.isspace():
            out.append(value)
            continue
        if word == "variable":
            out.extend(("\n", value))
        elif word in {"begin", "then", "else", "loop", "generate", "record"} and previous != "end":
            out.extend(("\n", value, "\n"))
        elif value == ";" or word == "is":
            out.extend((value, "\n"))
        else:
            out.append(value)
        previous = word
    expanded = re.sub(r"\n[ \t\r\n]*\n", "\n", "".join(out))
    if tokens(text) != tokens(expanded):
        raise ValueError("La expansión cambió tokens VHDL")
    return expanded


def finish(text):
    """Complete spacing/positional-map layout not covered by VSG's rules."""
    parts = []
    after_operator = False
    for match in LEX.finditer(text):
        value = match.group()
        if value in {":=", "<=", "=>", ":"}:
            if parts:
                parts[-1] = parts[-1].rstrip(" \t")
            parts.append(" " + value + " ")
            after_operator = True
        else:
            if after_operator and value.isspace():
                value = value.lstrip(" \t")
            parts.append(value)
            after_operator = False
    lines = "".join(parts).splitlines()
    output = []
    base = None
    depth = 0
    for line in lines:
        start = re.match(r"^(\s*)(?:port|generic)\s+map\s*\(", line, re.I)
        if start:
            base = len(start[1])
            depth = 0
        elif base is not None and depth == 1 and line.strip() and not line.lstrip().startswith(")"):
            line = " " * (base + 2) + line.lstrip()
        if base is not None:
            for match in LEX.finditer(line):
                if match.group() == "(":
                    depth += 1
                elif match.group() == ")":
                    depth -= 1
            if depth == 0:
                base = None
        # Keep indentation; remove column padding between code tokens only.
        indent = len(line) - len(line.lstrip())
        body = "".join(
            " " if m.group().isspace() else m.group() for m in LEX.finditer(line[indent:])
        )
        line = (" " * indent + body).rstrip()
        # Visual separation at design-unit and process boundaries, not around
        # every begin/end or between individual case branches.
        boundary = re.match(
            r"(?:entity|architecture|package|process)\b|\w+\s*:\s*process\b", line.lstrip(), re.I
        )
        if boundary and output and output[-1].strip():
            output.append("")
        output.append(line)
    result = "\n".join(output) + "\n"
    if tokens(text) != tokens(result):
        raise ValueError("El acabado cambió tokens VHDL")
    return result
