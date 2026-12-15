#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .refs
test -x .refs/tools/bin/uv || { python3 -m venv .refs/tools; .refs/tools/bin/pip install uv; }
rev=959f53a545d23359ad28ee374ba9b7fcd1718692
if ! test -d .refs/dexter; then
    git clone https://github.com/Steelman-Labs/dexter .refs/dexter
    git -C .refs/dexter checkout --detach "$rev"
fi
test "$(git -C .refs/dexter rev-parse HEAD)" = "$rev"
cd .refs/dexter/server
../../tools/bin/uv sync --locked --no-dev
.venv/bin/python -c "from huggingface_hub import snapshot_download; print(snapshot_download(local_dir='../../dexter-weights',repo_id='SteelmanLabs/Dexter-1-0.8B',revision='145b45ae6225c1623f0da38c93705b7cb0a6a4c6'))"
