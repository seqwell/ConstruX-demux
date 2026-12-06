#!/usr/bin/env bash
# run.sh - launcher for construx_demux_standalone.sh
#
# Either edit the settings below and run it:
#   cp /path/to/ConstruX-demux/standalone/run.sh my_run.sh
#   (edit INPUT, OUTDIR and SCRIPT_DIR in my_run.sh)
#   bash my_run.sh
#
# or give any setting as KEY=value on the command line; these override
# the values in the file:
#   bash run.sh INPUT=fastq_pass OUTDIR=demux_out \
#       SCRIPT_DIR=/path/to/ConstruX-demux/standalone THREADS=8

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

# KEY=value arguments override the settings above
SETTINGS="INPUT OUTDIR THREADS MIN_LENGTH ERROR_RATE CONDA_ENV SCRIPT_DIR"
for arg in "$@"; do
    key="${arg%%=*}"
    if [[ "$arg" != *=* || " $SETTINGS " != *" $key "* ]]; then
        echo "ERROR: unknown argument '$arg'" >&2
        echo "       use KEY=value with KEY one of: $SETTINGS" >&2
        [[ "$key" == "OUTPUT" ]] && echo "       (did you mean OUTDIR?)" >&2
        exit 1
    fi
    printf -v "$key" '%s' "${arg#*=}"
done

# Expand a leading ~ in paths: the shell does not do this inside quotes,
# and zsh does not do it after KEY= on the command line
for key in INPUT OUTDIR SCRIPT_DIR; do
    val="${!key}"
    [[ "$val" == "~" || "$val" == "~/"* ]] && printf -v "$key" '%s' "$HOME${val:1}"
done

if [[ "$INPUT" == /path/to/* || "$SCRIPT_DIR" == /path/to/* ]]; then
    echo "ERROR: set INPUT and SCRIPT_DIR, either at the top of $0 or as" >&2
    echo "       KEY=value arguments, e.g.  bash $0 INPUT=fastq_pass SCRIPT_DIR=/path/to/ConstruX-demux/standalone" >&2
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
