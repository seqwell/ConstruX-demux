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

# Conda environment that run.sh activates before running the script; it must
# contain dorado, cutadapt, python3 and samtools:
#   construx-demux-nf  created by setup_conda_env.sh (default)
#   construx-demux     created by standalone/setup_conda_env_standalone.sh
# Set it to nothing (CONDA_ENV="", or CONDA_ENV= on the command line) if you
# have already activated the environment yourself or installed the tools
# without conda: run.sh then activates nothing and uses the dorado, cutadapt
# and samtools your terminal already finds.
CONDA_ENV="construx-demux-nf"

# The standalone/ folder of your ConstruX-demux copy (contains construx_demux_standalone.sh)
SCRIPT_DIR="/path/to/ConstruX-demux/standalone"

# ===================================================================

set -euo pipefail

# KEY=value arguments override the settings above
SETTINGS="INPUT OUTDIR THREADS CONDA_ENV SCRIPT_DIR"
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
        echo "ERROR: conda not found. Set CONDA_ENV= (nothing after the =) to use the dorado, cutadapt and samtools your terminal already finds" >&2
        exit 1
    fi
fi

# Filtering and barcode settings keep the script's validated defaults
# (same as the pipeline). See "Advanced options" in standalone/README.md.
bash "$SCRIPT_DIR/construx_demux_standalone.sh" \
    -i "$INPUT" \
    -o "$OUTDIR" \
    -t "$THREADS"
