#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
mkdir -p .refs/voice
cd .refs/voice
test -x .venv/bin/python || python3 -m venv .venv
.venv/bin/python -m pip install 'mlx-audio @ git+https://github.com/Blaizzy/mlx-audio.git@41fef3e'
.venv/bin/python -c 'from huggingface_hub import snapshot_download; snapshot_download("mlx-community/cohere-transcribe-2.0-6bit",local_dir="modello")'
