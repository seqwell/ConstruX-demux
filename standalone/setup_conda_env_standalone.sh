#!/usr/bin/env bash
# setup_conda_env_standalone.sh - create a small conda environment with only
# the tools the standalone script needs, and add Dorado, which is not
# available as a conda package.
#
#   1. conda create: python 3.12, cutadapt 5.0, samtools 1.21
#      (skipped if the environment already exists)
#   2. download Oxford Nanopore's Dorado build for this computer into the env
#      (skipped if the same Dorado version is already there)
#   3. check the version of every tool
#
# For the full pipeline (-profile conda) use ../setup_conda_env.sh instead;
# its environment (construx-demux-nf) also runs the standalone script.
#
# Usage:
#   bash standalone/setup_conda_env_standalone.sh [environment name]
#   (default name: construx-demux)
#
# Supported: macOS (Apple Silicon), Linux x86-64, Linux arm64.
# If the Dorado download link changes, set DORADO_URL to the link for your
# system (see https://github.com/nanoporetech/dorado), e.g.
#   DORADO_URL=https://.../dorado-2.1.1-linux-x64.tar.gz bash standalone/setup_conda_env_standalone.sh

set -euo pipefail

# Keep these versions the same as in ../environment.yml and ../setup_conda_env.sh
DORADO_VERSION="2.1.1"
PACKAGES=(python=3.12 cutadapt=5.0 samtools=1.21)   # python 3.12: cutadapt 5.0 is not built for newer Python on Apple Silicon

ENV_NAME="${1:-construx-demux}"

command -v conda > /dev/null || { echo "ERROR: conda not found; install Miniforge or Miniconda first" >&2; exit 1; }
eval "$(conda shell.bash hook)"

log() { echo "[setup] $*"; }

# ---------------------------------------------------------------------------
# 1. Create the environment
# ---------------------------------------------------------------------------
if conda env list | awk '{print $1}' | grep -qx "$ENV_NAME"; then
    log "conda environment '$ENV_NAME' already exists - not recreating it"
    log "(to start fresh: conda env remove -n $ENV_NAME, then run this script again)"
else
    log "creating conda environment '$ENV_NAME': ${PACKAGES[*]}"
    conda create -y -n "$ENV_NAME" -c conda-forge -c bioconda "${PACKAGES[@]}"
fi
conda activate "$ENV_NAME"

# ---------------------------------------------------------------------------
# 2. Add Dorado
# ---------------------------------------------------------------------------
case "$(uname -s)-$(uname -m)" in
    Darwin-arm64)   PLATFORM="osx-arm64";   EXT="zip" ;;
    Linux-x86_64)   PLATFORM="linux-x64";   EXT="tar.gz" ;;
    Linux-aarch64)  PLATFORM="linux-arm64"; EXT="tar.gz" ;;
    *) echo "ERROR: no Dorado build for $(uname -s) $(uname -m) (supported: macOS Apple Silicon, Linux x86-64/arm64)" >&2; exit 1 ;;
esac
NAME="dorado-${DORADO_VERSION}-${PLATFORM}"
URL="${DORADO_URL:-https://cdn.oxfordnanoportal.com/software/analysis/${NAME}.${EXT}}"
DEST="$CONDA_PREFIX/opt"

current=""
if [[ -x "$CONDA_PREFIX/bin/dorado" ]]; then
    current=$("$CONDA_PREFIX/bin/dorado" --version 2>&1 | tail -n 1 || true)
fi
if [[ "$current" == "$DORADO_VERSION"* ]]; then
    log "Dorado $current is already installed in '$ENV_NAME' - skipping download"
else
    log "downloading Dorado $DORADO_VERSION ($PLATFORM)"
    mkdir -p "$DEST"
    archive="$DEST/$NAME.$EXT"
    if ! curl -fL --retry 3 -o "$archive" "$URL"; then
        rm -f "$archive"
        echo "ERROR: could not download $URL" >&2
        echo "       Copy the link for your system from https://github.com/nanoporetech/dorado and rerun with DORADO_URL=<link>" >&2
        exit 1
    fi
    log "unpacking"
    rm -rf "${DEST:?}/$NAME"
    if [[ "$EXT" == "zip" ]]; then
        unzip -q "$archive" -d "$DEST" || { echo "ERROR: $archive is not a valid zip file (wrong link?)" >&2; exit 1; }
    else
        tar -xzf "$archive" -C "$DEST" || { echo "ERROR: $archive is not a valid tar.gz file (wrong link?)" >&2; exit 1; }
    fi
    rm -f "$archive"
    [[ -x "$DEST/$NAME/bin/dorado" ]] || { echo "ERROR: $DEST/$NAME/bin/dorado not found after unpacking" >&2; exit 1; }
    # macOS blocks downloaded programs until the quarantine flag is removed
    if [[ "$PLATFORM" == osx-* ]]; then
        xattr -dr com.apple.quarantine "$DEST/$NAME" 2> /dev/null || true
    fi
    # keep the folder (dorado needs its lib/ next to bin/); link the command into the env
    ln -sf "$DEST/$NAME/bin/dorado" "$CONDA_PREFIX/bin/dorado"
fi

# ---------------------------------------------------------------------------
# 3. Check every tool
# ---------------------------------------------------------------------------
log "checking tools in '$ENV_NAME'"
failed=0
check() {   # name, command
    local out
    if out=$(eval "$2" 2>&1 | grep -v '^\s*$' | tail -n 1); then
        printf '  %-10s %s\n' "$1" "$out"
    else
        printf '  %-10s FAILED: %s\n' "$1" "$out"; failed=1
    fi
}
check dorado   "dorado --version"
check cutadapt "cutadapt --version"
check samtools "samtools --version | head -n 1"
check python   "python3 --version"

if [[ $failed -ne 0 ]]; then
    echo "ERROR: some tools did not run; see the lines marked FAILED" >&2
    exit 1
fi

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cat <<EOF

[setup] done. To run the standalone script with this environment:

  conda activate $ENV_NAME
  bash $HERE/construx_demux_standalone.sh -i <fastq_pass> -o <outdir> -t 8

or with the launcher:

  bash $HERE/run.sh INPUT=<fastq_pass> OUTDIR=<outdir> SCRIPT_DIR=$HERE CONDA_ENV=$ENV_NAME

EOF
