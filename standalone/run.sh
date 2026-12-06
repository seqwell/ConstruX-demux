#!/usr/bin/env bash
# run.sh - launcher for construx_demux_standalone.sh
#
# 1. Copy this file next to your data, e.g.
#      cp /path/to/ConstruX-demux/standalone/run.sh my_run.sh
# 2. Edit the settings below (at least INPUT, OUTDIR and SCRIPT_DIR).
# 3. Run:  bash my_run.sh

# ======================= EDIT THESE SETTINGS =======================

# Input: a folder of FASTQ or BAM files (e.g. MinKNOW fastq_pass / bam_pass),
# or a single .fastq(.gz) / .bam file
INPUT="/path/to/fastq_pass"

# Output folder (created; must not already contain results)
OUTDIR="demux_out"

# Number of threads
THREADS=4

# Optional (defaults match the ConstruX-demux pipeline)
MIN_LENGTH=150        # minimum read length in bp
ERROR_RATE=0.106      # maximum error rate for ME/P5 detection

# Conda environment with dorado, cutadapt, python3, samtools
# (created by setup_conda_env.sh; leave empty if the tools are already on your PATH)
CONDA_ENV="construx-demux-nf"

# The standalone/ folder of your ConstruX-demux copy (contains construx_demux_standalone.sh)
SCRIPT_DIR="/path/to/ConstruX-demux/standalone"

# ===================================================================

set -euo pipefail

if [[ "$INPUT" == /path/to/* || "$SCRIPT_DIR" == /path/to/* ]]; then
    echo "ERROR: edit INPUT, OUTDIR and SCRIPT_DIR at the top of $0 first" >&2
    exit 1
fi
if [[ ! -f "$SCRIPT_DIR/construx_demux_standalone.sh" ]]; then
    echo "ERROR: construx_demux_standalone.sh not found in $SCRIPT_DIR; set SCRIPT_DIR in $0" >&2
    exit 1
fi

if [[ -n "$CONDA_ENV" ]]; then
    if command -v conda > /dev/null; then
        eval "$(conda shell.bash hook)"
        conda activate "$CONDA_ENV" || { echo "ERROR: could not activate conda environment '$CONDA_ENV'" >&2; exit 1; }
    else
        echo "ERROR: conda not found; install the tools on your PATH and set CONDA_ENV=\"\" in $0" >&2
        exit 1
    fi
fi

bash "$SCRIPT_DIR/construx_demux_standalone.sh" \
    -i "$INPUT" \
    -o "$OUTDIR" \
    -t "$THREADS" \
    -l "$MIN_LENGTH" \
    -e "$ERROR_RATE"
