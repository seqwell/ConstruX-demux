#!/usr/bin/env bash
# construx_demux_standalone.sh - ConstruX-demux standalone script: runs without Nextflow or containers
#
# Same core steps as the ConstruX-demux pipeline:
#   1. dorado demux        seqWell 384 barcodes, read from the left end
#   2. combine per barcode
#   3. cutadapt            drop reads shorter than -l, then set aside reads
#                          that still contain ME or P5 (either orientation, anywhere)
#   4. demux report        same rows and rules as the pipeline's report,
#                          including the "Other Barcodes" line
#
# FASTQ input: the MinKNOW header fields (run ID, channel, start time, flow
#   cell, model, ...) are saved before Dorado and restored afterwards as SAM
#   tags, as in the pipeline (bin/extract_fastq_tags.py, bin/reheader_reads.py).
# BAM input: also writes filtered per-barcode BAMs (clean reads only, all BAM
#   tags kept). The FASTQs keep selected tags only (no move table).
#
# Output (same folder and file names as the pipeline):
#   <outdir>/demux_report.csv
#   <outdir>/demuxed_fastq/barcodeNNN/barcodeNNN.seqWell.fastq.gz, unknown.fastq.gz
#   <outdir>/demuxed_bam/barcodeNNN/barcodeNNN.seqWell.bam(.bai)   BAM input only
#   <outdir>/other/ME_tagged_fastq/*.ME.tagged.fastq.gz            set aside
#   <outdir>/intermediate/   Dorado output and combined reads; can be deleted
#   <outdir>/logs/
#
# Not included (pipeline only): input checks, splitting, read-length plots,
#   NanoStat/MultiQC.
#
# Requires on PATH: dorado, cutadapt, python3, gzip, awk; samtools (>= 1.12)
#   for BAM input. Uses the pipeline's bin/ (helper scripts) and assets/
#   (barcode files), so keep this script in the standalone/ folder of the
#   ConstruX-demux repository.
#
# Usage:
#   standalone/construx_demux_standalone.sh -i <fastq_pass folder | reads.fastq.gz | bam_pass folder | reads.bam> \
#       -o <outdir> [-t 4] [-l 150] [-e 0.106] [-b barcodes.fa] [-a arrangement.toml]
#   -b / -a default to assets/barcodes.384.fa and assets/arrangement.toml

set -euo pipefail

usage() { sed -n '2,37p' "$0" | sed 's/^# \{0,1\}//'; exit 1; }

# This script lives in <repo>/standalone/ and shares bin/ and assets/ with the pipeline
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
BIN="$REPO_DIR/bin"

INPUT=""; OUT=""; MINLEN=150; ERR=0.106; THREADS=4
BC="$REPO_DIR/assets/barcodes.384.fa"
ARR="$REPO_DIR/assets/arrangement.toml"
while getopts "i:o:b:a:l:e:t:h" opt; do
    case "$opt" in
        i) INPUT="$OPTARG" ;;  o) OUT="$OPTARG" ;;
        b) BC="$OPTARG" ;;     a) ARR="$OPTARG" ;;
        l) MINLEN="$OPTARG" ;; e) ERR="$OPTARG" ;;
        t) THREADS="$OPTARG" ;; *) usage ;;
    esac
done
[[ -n "$INPUT" && -n "$OUT" ]] || usage
[[ -e "$INPUT" ]] || { echo "ERROR: input not found: $INPUT" >&2; exit 1; }
[[ -f "$BC"    ]] || { echo "ERROR: barcode FASTA not found: $BC" >&2; exit 1; }
[[ -f "$ARR"   ]] || { echo "ERROR: arrangement TOML not found: $ARR" >&2; exit 1; }
if [[ -e "$OUT/demux_report.csv" ]]; then
    echo "ERROR: $OUT already contains results; choose a new -o" >&2; exit 1
fi

# ---------------------------------------------------------------------------
# Input type: all FASTQ or all BAM (a folder: files directly inside it)
# ---------------------------------------------------------------------------
fq_re='\.(fastq|fq)(\.gz)?$'
if [[ -d "$INPUT" ]]; then
    n_fq=$(find "$INPUT" -maxdepth 1 -type f | grep -Ec "$fq_re" || true)
    n_bam=$(find "$INPUT" -maxdepth 1 -type f -name '*.bam' | wc -l | tr -d ' ')
elif [[ "$INPUT" =~ $fq_re ]]; then n_fq=1; n_bam=0
elif [[ "$INPUT" == *.bam ]];   then n_fq=0; n_bam=1
else n_fq=0; n_bam=0; fi
if   [[ $n_fq -gt 0 && $n_bam -eq 0 ]]; then MODE=fastq
elif [[ $n_bam -gt 0 && $n_fq -eq 0 ]]; then MODE=bam
elif [[ $n_fq -gt 0 && $n_bam -gt 0 ]]; then echo "ERROR: $INPUT contains both FASTQ and BAM files; use one type" >&2; exit 1
else echo "ERROR: no .fastq/.fq(.gz) or .bam files found in $INPUT" >&2; exit 1; fi

need=(dorado cutadapt gzip awk)
if [[ $MODE == fastq ]]; then need+=(python3); else need+=(samtools); fi
for tool in "${need[@]}"; do
    command -v "$tool" > /dev/null || { echo "ERROR: '$tool' not found on PATH" >&2; exit 1; }
done
if [[ $MODE == fastq ]]; then
    for s in extract_fastq_tags.py reheader_reads.py; do
        [[ -f "$BIN/$s" ]] || { echo "ERROR: $BIN/$s not found (run the script from its standalone/ folder in the ConstruX-demux repository)" >&2; exit 1; }
    done
fi

mkdir -p "$OUT"/{intermediate/dorado,intermediate/combined,demuxed_fastq,other/ME_tagged_fastq,logs}
[[ $MODE == bam ]] && mkdir -p "$OUT/demuxed_bam"
log() { echo "[$(date +%H:%M:%S)] $*"; }
log "input type: $MODE"

# ---------------------------------------------------------------------------
# 0. FASTQ input: save the MinKNOW header fields (Dorado drops them)
# ---------------------------------------------------------------------------
if [[ $MODE == fastq ]]; then
    log "0/4 saving read header fields"
    mkdir -p "$OUT/logs/tags"
    if [[ -d "$INPUT" ]]; then
        find "$INPUT" -maxdepth 1 -type f | grep -E "$fq_re" > "$OUT/logs/input_files.txt"
    else
        echo "$INPUT" > "$OUT/logs/input_files.txt"
    fi
    i=0
    while IFS= read -r f; do
        i=$((i + 1))
        python3 "$BIN/extract_fastq_tags.py" "$f" "$OUT/logs/tags/input_$i.tsv" 2>> "$OUT/logs/reheader.log"
    done < "$OUT/logs/input_files.txt"
fi

# ---------------------------------------------------------------------------
# 1. Dorado demux (FASTQ output for FASTQ input, BAM output for BAM input)
# ---------------------------------------------------------------------------
log "1/4 dorado demux"
emit=(); [[ $MODE == fastq ]] && emit=(--emit-fastq)
dorado demux "$INPUT" \
    --kit-name sw \
    --barcode-arrangement "$ARR" \
    --barcode-sequences "$BC" \
    ${emit[@]+"${emit[@]}"} \
    --threads "$THREADS" \
    --output-dir "$OUT/intermediate/dorado" \
    2> "$OUT/logs/dorado.log"

# ---------------------------------------------------------------------------
# 2. Combine Dorado's files per barcode (flat or nested output layout)
# ---------------------------------------------------------------------------
log "2/4 combining per barcode"
lists="$OUT/logs/lists"; mkdir -p "$lists"
key_for() {   # barcodeNNN / unclassified / nothing, from file name or folders
    local path="$1" base comp n parent
    base=$(basename "$path")
    if [[ "$base" =~ [Bb]arcode0*([0-9]+) ]]; then n=$((10#${BASH_REMATCH[1]})); printf 'barcode%03d\n' "$n"; return; fi
    if [[ "$base" == *unclassified* ]]; then echo unclassified; return; fi
    parent=$(dirname "$path")
    while [[ "$parent" != "." && "$parent" != "/" && "$parent" != "$OUT/intermediate/dorado" ]]; do
        comp=$(basename "$parent")
        if [[ "$comp" =~ ^([A-Za-z0-9-]+_)?[Bb]arcode0*([0-9]+)$ ]]; then n=$((10#${BASH_REMATCH[2]})); printf 'barcode%03d\n' "$n"; return; fi
        if [[ "$comp" == unclassified || "$comp" == *_unclassified ]]; then echo unclassified; return; fi
        parent=$(dirname "$parent")
    done
}
if [[ $MODE == fastq ]]; then
    find_expr=( \( -name '*.fastq' -o -name '*.fastq.gz' -o -name '*.fq' -o -name '*.fq.gz' \) )
else
    find_expr=( -name '*.bam' )
fi
unassigned=0
while IFS= read -r f; do
    k=$(key_for "$f")
    if [[ -n "$k" ]]; then echo "$f" >> "$lists/$k.list"; else unassigned=$((unassigned + 1)); echo "WARNING: no barcode for $f" >&2; fi
done < <(find "$OUT/intermediate/dorado" -type f "${find_expr[@]}")
ls "$lists"/*.list > /dev/null 2>&1 || { echo "ERROR: Dorado produced no output files; see $OUT/logs/dorado.log" >&2; exit 1; }
[[ $unassigned -eq 0 ]] || { echo "ERROR: $unassigned Dorado file(s) could not be assigned to a barcode" >&2; exit 1; }

for list in "$lists"/*.list; do
    k=$(basename "$list" .list)
    if [[ $MODE == fastq ]]; then
        while IFS= read -r f; do
            case "$f" in *.gz) gzip -cd "$f" ;; *) cat "$f" ;; esac
        done < "$list" | gzip > "$OUT/intermediate/combined/$k.raw.fastq.gz"
        # restore the MinKNOW header fields as SAM tags
        python3 "$BIN/reheader_reads.py" "$OUT/intermediate/combined/$k.raw.fastq.gz" "$OUT/intermediate/combined/$k.fastq.gz" \
            "$OUT"/logs/tags/*.tsv 2>> "$OUT/logs/reheader.log"
        rm -f "$OUT/intermediate/combined/$k.raw.fastq.gz"
    else
        # merge the barcode's BAMs, then FASTQ with selected tags (no move table)
        files=(); while IFS= read -r f; do files+=("$f"); done < "$list"
        samtools merge -f -@ "$THREADS" -o "$OUT/intermediate/combined/$k.bam" "${files[@]}" 2>> "$OUT/logs/samtools.log"
        samtools fastq -@ "$THREADS" -T qs,ch,rn,st,RG,fn,BC,MM,ML "$OUT/intermediate/combined/$k.bam" 2>> "$OUT/logs/samtools.log" \
            | gzip > "$OUT/intermediate/combined/$k.fastq.gz"
    fi
done

# ---------------------------------------------------------------------------
# 3. cutadapt: length filter, then set aside reads containing ME or P5
#    (BAM input: the clean reads are also written as a filtered BAM)
# ---------------------------------------------------------------------------
log "3/4 cutadapt (length >= ${MINLEN} bp, ME/P5 removal, error rate ${ERR})"
printf 'name\tinput_reads\tafter_length_filter\tme_p5_tagged\tclean\n' > "$OUT/logs/counts.tsv"
for fq in "$OUT"/intermediate/combined/*.fastq.gz; do
    k=$(basename "$fq" .fastq.gz)
    # pipeline names: barcodeNNN/barcodeNNN.seqWell.fastq.gz; unclassified -> unknown.fastq.gz
    if [[ $k == unclassified ]]; then
        clean_fq="$OUT/demuxed_fastq/unknown.fastq.gz"
        clean_bam="$OUT/demuxed_bam/unknown.bam"
    else
        mkdir -p "$OUT/demuxed_fastq/$k"
        clean_fq="$OUT/demuxed_fastq/$k/$k.seqWell.fastq.gz"
        clean_bam="$OUT/demuxed_bam/$k/$k.seqWell.bam"
    fi
    tagged_fq="$OUT/other/ME_tagged_fastq/$k.ME.tagged.fastq.gz"
    tmp="$OUT/logs/$k.len.fastq.gz"
    cutadapt -j "$THREADS" --minimum-length "$MINLEN" --report=minimal \
        -o "$tmp" "$fq" > "$OUT/logs/$k.step1.txt" 2>> "$OUT/logs/cutadapt.log"
    cutadapt -j "$THREADS" \
        -b AGATGTGTATAAGAGACAG -b CTGTCTCTTATACACATCT \
        -b AATGATACGGCGACCACCGAGATCTACAC -b GTGTAGATCTCGGTGGTCGCCGTATCATT \
        -e "$ERR" -O 19 --action=none --report=minimal \
        --untrimmed-output "$clean_fq" \
        -o "$tagged_fq" \
        "$tmp" > "$OUT/logs/$k.step2.txt" 2>> "$OUT/logs/cutadapt.log"
    rm -f "$tmp"
    # minimal report, row 2: col2 = in_reads, col7 = out_reads, col8 = w/adapters
    in1=$(awk -F'\t' 'NR==2 {print $2}' "$OUT/logs/$k.step1.txt")
    out1=$(awk -F'\t' 'NR==2 {print $7}' "$OUT/logs/$k.step1.txt")
    tag=$(awk -F'\t' 'NR==2 {print $8}' "$OUT/logs/$k.step2.txt")
    printf '%s\t%s\t%s\t%s\t%s\n' "$k" "$in1" "$out1" "$tag" "$((out1 - tag))" >> "$OUT/logs/counts.tsv"
    # do not keep empty files
    for f in "$clean_fq" "$tagged_fq"; do
        [[ "$(gzip -cd "$f" | head -c 1 | wc -c)" -eq 0 ]] && rm -f "$f"
    done
    [[ -f "$clean_fq" || $k == unclassified ]] || rmdir "$OUT/demuxed_fastq/$k"
    # BAM input: keep only the clean reads in the barcode's BAM (all tags kept)
    if [[ $MODE == bam && -f "$clean_fq" ]]; then
        mkdir -p "$(dirname "$clean_bam")"
        gzip -cd "$clean_fq" | awk 'NR % 4 == 1 { sub(/^@/, ""); sub(/[ \t].*/, ""); print }' \
            > "$OUT/logs/$k.clean_ids.txt"
        samtools view -@ "$THREADS" -b -N "$OUT/logs/$k.clean_ids.txt" \
            -o "$clean_bam" "$OUT/intermediate/combined/$k.bam" 2>> "$OUT/logs/samtools.log"
        samtools index "$clean_bam" 2>> "$OUT/logs/samtools.log"
    fi
done

# ---------------------------------------------------------------------------
# 4. Demux report: same rows, labels and rules as the pipeline's report
#    (bin/summarize_barcodes.sh). Percentages are of Total Reads, i.e. all
#    reads passing the length filter. "Other Barcodes": barcodes whose clean
#    read count is below 10% of the average over all barcodes with clean
#    reads (integer arithmetic, as in the pipeline) are taken out of the
#    demuxed total and the barcode table and reported on one line. These are
#    usually barcodes not used in the pool.
# ---------------------------------------------------------------------------
log "4/4 demux report"
awk -F'\t' -v minlen="$MINLEN" -v report="$OUT/demux_report.csv" '
    NR == 1 { next }
    {
        dorado += $2; total += $3
        if ($1 == "unclassified") { uncl_clean += $5; uncl_tagged += $4 }
        else {
            tagged += $4
            if ($5 > 0) { n[$1] = $5; sum += $5; nbc++ }   # no clean reads: no file, not in the average (as in the pipeline)
        }
    }
    function pct(x, d) { return d ? sprintf("%.2f%%", 100 * x / d) : "0.00%" }
    END {
        other = 0; demux = 0; tagged += 0; uncl_clean += 0; uncl_tagged += 0
        avg = nbc ? int(sum / nbc) : 0
        threshold = int(avg / 10)
        for (b in n) {
            if (n[b] < threshold) { other += n[b]; delete n[b] }
            else demux += n[b]
        }
        print "Reads from Dorado:," dorado                                        > report
        print "Too short (< " minlen " bp; not counted below):," dorado - total  > report
        print "Total Reads:," total                                               > report
        print "Total Demuxed Reads:," demux "," pct(demux, total)                 > report
        print "ME/P5-tagged Reads (demuxed reads: removed):," tagged "," pct(tagged, total) > report
        print "Unclassified Reads without ME/P5:," uncl_clean "," pct(uncl_clean, total)   > report
        print "Unclassified ME/P5-tagged Reads:," uncl_tagged "," pct(uncl_tagged, total)  > report
        print "Other Barcodes (count < 10% of avg):," other "," pct(other, total)         > report
        print ""                                                                  > report
        print "Barcode,Read_Count,Percent_of_Total_Demuxed,Percent_of_Total"          > report
        close(report)
        cmd = "sort >> \"" report "\""
        for (b in n) printf "%s,%d,%s,%s\n", b, n[b], pct(n[b], demux), pct(n[b], total) | cmd
        close(cmd)
    }' "$OUT/logs/counts.tsv"

log "done: $OUT/demux_report.csv"
head -n 8 "$OUT/demux_report.csv"
echo "Demuxed reads:  $OUT/demuxed_fastq/"
[[ $MODE == bam ]] && echo "Filtered BAMs:  $OUT/demuxed_bam/"
echo "Set aside (ME/P5-tagged): $OUT/other/ME_tagged_fastq/"
echo "Intermediate files (can be deleted): $OUT/intermediate/"
