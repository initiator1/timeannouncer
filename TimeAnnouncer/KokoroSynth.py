#!/usr/bin/env python3
from __future__ import annotations

import argparse
import json
import re
import sys
from importlib.metadata import PackageNotFoundError, version
from typing import TYPE_CHECKING

import numpy as np
import soundfile as sf

if TYPE_CHECKING:
    from kokoro import KPipeline

SAMPLE_RATE = 24000


class RepairRequired(RuntimeError):
    pass


def make_pipeline(lang_code: str) -> KPipeline:
    try:
        torch_version = version("torch")
    except PackageNotFoundError:
        torch_version = ""
    release = re.fullmatch(r"(\d+)\.(\d+)\.\d+(?:\+[a-zA-Z0-9.]+)?", torch_version)
    series = tuple(map(int, release.groups())) if release else ()
    # Keep this check aligned with the PyTorch requirement in setup-kokoro.sh.
    if series < (2, 10) or series == (2, 14):
        raise RepairRequired("Use Repair Kokoro Install to update PyTorch before using Kokoro.")

    from kokoro import KPipeline

    return KPipeline(lang_code=lang_code, repo_id="hexgrad/Kokoro-82M")


def synthesize_with_pipeline(
    pipeline: KPipeline,
    text: str,
    voice: str,
    output: str,
    speed: float,
    leading_silence: float = 0,
) -> None:
    generator = pipeline(text, voice=voice, speed=speed, split_pattern=r"\n+")

    chunks = []
    for _, _, audio in generator:
        chunks.append(np.asarray(audio, dtype=np.float32))

    if not chunks:
        raise RuntimeError("Kokoro returned no audio chunks")

    audio = chunks[0] if len(chunks) == 1 else np.concatenate(chunks)
    if leading_silence:
        audio = np.pad(audio, (round(leading_silence * SAMPLE_RATE), 0))
    sf.write(output, audio, SAMPLE_RATE)


def synthesize(text: str, voice: str, output: str, lang_code: str, speed: float) -> None:
    pipeline = make_pipeline(lang_code)
    synthesize_with_pipeline(pipeline, text, voice, output, speed)


def run_server(lang_code: str, default_voice: str, default_speed: float) -> int:
    try:
        pipeline = make_pipeline(lang_code)
    except RepairRequired:
        print(json.dumps({"ready": False, "error": "repair_required"}), flush=True)
        return 1
    print(json.dumps({"ready": True}), flush=True)

    for raw_line in sys.stdin:
        raw_line = raw_line.strip()
        if not raw_line:
            continue

        try:
            request = json.loads(raw_line)
            synthesize_with_pipeline(
                pipeline,
                text=request["text"],
                voice=request.get("voice", default_voice),
                output=request["output"],
                speed=float(request.get("speed", default_speed)),
                leading_silence=float(request.get("leadingSilence", 0)),
            )
            print(json.dumps({"ok": True}), flush=True)
        except Exception as exc:
            print(json.dumps({"ok": False, "error": str(exc)}), flush=True)

    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description="Synthesize speech with Kokoro 82M")
    parser.add_argument("--server", action="store_true")
    parser.add_argument("--text")
    parser.add_argument("--voice", default="af_heart")
    parser.add_argument("--output")
    parser.add_argument("--lang-code", default="a")
    parser.add_argument("--speed", type=float, default=1.0)
    args = parser.parse_args()

    if args.server:
        return run_server(args.lang_code, args.voice, args.speed)

    if not args.text or not args.output:
        parser.error("--text and --output are required unless --server is used")

    try:
        synthesize(args.text, args.voice, args.output, args.lang_code, args.speed)
    except Exception as exc:
        print(str(exc), file=sys.stderr)
        return 1

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
