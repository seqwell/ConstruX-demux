#!/usr/bin/env bash
# test.sh - run construx_demux_standalone.sh on the pipeline's test data (FASTQ and BAM).
# Writes test_out_fastq/ and test_out_bam/ in the folder you run it from.
#
# Usage (from the repository folder): bash standalone/test.sh [threads]

set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DATA="$(cd "$HERE/.." && pwd)/test_data"
THREADS="${1:-4}"

for t in fastq bam; do
    if [[ -e "test_out_$t" ]]; then
        echo "ERROR: test_out_$t already exists here; delete it to rerun the test" >&2
        exit 1
    fi
done

echo "=== Test 1/2: FASTQ input ($DATA/fastq_pass)"
bash "$HERE/construx_demux_standalone.sh" -i "$DATA/fastq_pass" -o test_out_fastq -t "$THREADS"
echo
echo "=== Test 2/2: BAM input ($DATA/bam_pass)"
bash "$HERE/construx_demux_standalone.sh" -i "$DATA/bam_pass" -o test_out_bam -t "$THREADS"
echo
echo "=== Both tests finished"
echo "FASTQ: test_out_fastq/demux_report.csv  ($(ls test_out_fastq/demuxed_fastq/*/*.seqWell.fastq.gz | wc -l | tr -d ' ') barcode FASTQ files)"
echo "BAM:   test_out_bam/demux_report.csv    ($(ls test_out_bam/demuxed_bam/*/*.seqWell.bam | wc -l | tr -d ' ') barcode BAM files)"
