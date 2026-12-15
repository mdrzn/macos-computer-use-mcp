"""Transcribe a short mono WAV locally with Cohere Transcribe 2."""
import os
import sys
from pathlib import Path

os.environ["HF_HUB_OFFLINE"] = "1"
from mlx_audio.stt import load

model = load(str((Path(__file__).resolve().parents[1]/".refs/voice/modello").resolve()))
result = model.generate(sys.argv[1], language=sys.argv[2] if len(sys.argv)>2 else "it",
                        transcript_mode="verbatim")
print(result.text.strip())
