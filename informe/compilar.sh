#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")"
mkdir -p tmp
latexmk -pdf -interaction=nonstopmode -halt-on-error -outdir=tmp informe-final.tex
cp tmp/informe-final.pdf informe-final.pdf
