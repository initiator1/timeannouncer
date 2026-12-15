#!/usr/bin/env bash
set -euo pipefail

if [ "$(uname -m)" != arm64 ]; then
  echo "Kokoro setup requires an Apple silicon Mac running natively. You can use System Voice without setup." >&2
  exit 1
fi

# Resolve KokoroSynth.py whether this runs from the git checkout OR from inside
# a shipped .app bundle (2026-07-26 fix). The released DMG contains 25 files and
# no `scripts/` directory, yet the app's own dialog told users to run
# "./scripts/setup-kokoro.sh from the project directory" — a directory a
# downloader does not have. Two of three advertised voices were unreachable for
# every real user. The venv itself always lived under Application Support, so
# only this path resolution and the dialog text were repo-bound.
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if [ -f "${SCRIPT_DIR}/../TimeAnnouncer/KokoroSynth.py" ]; then
  SYNTH_PY="${SCRIPT_DIR}/../TimeAnnouncer/KokoroSynth.py"   # git checkout
elif [ -f "${SCRIPT_DIR}/KokoroSynth.py" ]; then
  SYNTH_PY="${SCRIPT_DIR}/KokoroSynth.py"                     # inside the .app
else
  echo "Cannot find KokoroSynth.py beside this script or in ../TimeAnnouncer." >&2
  exit 1
fi

KOKORO_DIR="${HOME}/Library/Application Support/TimeAnnouncer/Kokoro"
VENV_DIR="${KOKORO_DIR}/venv"
TEST_OUTPUT="${KOKORO_DIR}/setup-test.wav"
REQUIREMENTS=("kokoro>=0.9.4" "soundfile" "misaki[en]" "torch>=2.10,!=2.14.*")

supports_kokoro() {
  "$1" -c 'import platform, sys; sys.exit(not (platform.machine() == "arm64" and (3, 10) <= sys.version_info[:2] < (3, 13)))'
}

is_kokoro_environment() {
  local python="${VENV_DIR}/bin/python"
  [ -x "$python" ] && supports_kokoro "$python" &&
    "$python" -c 'import sys; sys.exit(sys.prefix == sys.base_prefix)'
}

if [ -e "${VENV_DIR}" ] || [ -L "${VENV_DIR}" ]; then
  if ! is_kokoro_environment; then
    echo "The Python environment at ${VENV_DIR} is incomplete or unsupported. Move it aside, then run setup again." >&2
    exit 1
  fi
elif ! command -v uv >/dev/null 2>&1; then
  if ! command -v python3.11 >/dev/null 2>&1 || ! supports_kokoro python3.11; then
    echo "Install Python 3.11 with brew install python@3.11, or install uv with brew install uv. Then run setup again." >&2
    exit 1
  fi
fi

mkdir -p "${KOKORO_DIR}"

if ! command -v espeak-ng >/dev/null 2>&1; then
  if command -v brew >/dev/null 2>&1; then
    brew install espeak-ng
  else
    echo "espeak-ng is required. Install it with Homebrew: brew install espeak-ng" >&2
    exit 1
  fi
fi

if [ ! -x "${VENV_DIR}/bin/python" ]; then
  if command -v uv >/dev/null 2>&1; then
    uv venv --python 3.11 "${VENV_DIR}"
  else
    python3.11 -m venv "${VENV_DIR}"
  fi
fi

is_kokoro_environment || exit 1
if command -v uv >/dev/null 2>&1; then
  uv pip install --reinstall --python "${VENV_DIR}/bin/python" "${REQUIREMENTS[@]}"
else
  if ! "${VENV_DIR}/bin/python" -m pip --version >/dev/null 2>&1; then
    "${VENV_DIR}/bin/python" -m ensurepip
  fi
  "${VENV_DIR}/bin/python" -m pip --require-virtualenv install --force-reinstall "${REQUIREMENTS[@]}"
fi

export VIRTUAL_ENV="${VENV_DIR}"
export PATH="${VENV_DIR}/bin:${PATH}"

"${VENV_DIR}/bin/python" "${SYNTH_PY}" \
  --text "It's ten thirty." \
  --voice af_heart \
  --output "${TEST_OUTPUT}"

echo "Kokoro is ready: ${VENV_DIR}/bin/python"
echo "Test audio: ${TEST_OUTPUT}"
