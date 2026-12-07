#!/usr/bin/env bash
set -euo pipefail
set -x

pool_id=${1:?Missing pool_id}
error_rate=${2:?Missing error_rate}
min_length=${3:-}       # --length_filter, for the "Too short" line label
summary_file="${pool_id}_demux_report.csv"

# Reads from Dorado and reads removed by the length filter, from the
# CUTADAPT_FILTER step 1 reports (cutadapt --report=minimal, one per barcode:
# column 2 = reads in, column 7 = reads out). Without reports, these two
# lines are left out of the report.
dorado_reads=0
length_passed_reads=0
n_length_reports=0
for report in *.cutadapt_report.step1.txt; do
    [[ -f "$report" ]] || continue
    read -r reads_in reads_out < <(awk -F'\t' 'NR == 2 {print $2, $7}' "$report") || true
    reads_in=${reads_in:-0}; reads_out=${reads_out:-0}
    dorado_reads=$((dorado_reads + reads_in))
    length_passed_reads=$((length_passed_reads + reads_out))
    n_length_reports=$((n_length_reports + 1))
done
too_short_reads=$((dorado_reads - length_passed_reads))

declare -A barcode_counts=()
total_reads=0
unknown_reads=0
unclassified_me_tagged_reads=0
me_tagged_reads=0
other_barcodes_reads=0

for file in *.fastq.gz; do
    [[ -f "$file" ]] || continue
    barcode="${file%.fastq.gz}"
    reads=$(zcat "$file" 2>/dev/null | awk 'END{print int(NR/4)}' || echo 0)
    reads="${reads//[$'\t\r\n ']}"

    if [[ "$barcode" == "unknown"* ]] || [[ "$barcode" == "unclassified"* ]]; then
        if [[ "$barcode" == "unclassified.ME.tagged" ]]; then
            unclassified_me_tagged_reads=$((unclassified_me_tagged_reads + reads))
        else
            unknown_reads=$((unknown_reads + reads))
        fi
    elif [[ "$barcode" == *".ME.tagged" ]]; then
        me_tagged_reads=$((me_tagged_reads + reads))
    else
        barcode_counts["$barcode"]=$reads
    fi
done

for count in "${barcode_counts[@]}"; do
    total_reads=$((total_reads + count))
done
total_reads=$((total_reads + unknown_reads + unclassified_me_tagged_reads + me_tagged_reads))

num_barcodes=${#barcode_counts[@]}
avg_reads=0
if (( num_barcodes > 0 )); then
    sum_reads=0
    for r in "${barcode_counts[@]}"; do sum_reads=$((sum_reads + r)); done
    avg_reads=$((sum_reads / num_barcodes))
fi

threshold=$((avg_reads / 10))

declare -A final_barcode_counts=()
for barcode in "${!barcode_counts[@]}"; do
    count=${barcode_counts[$barcode]}
    if (( count < threshold )); then
        other_barcodes_reads=$((other_barcodes_reads + count))
    else
        final_barcode_counts["$barcode"]=$count
    fi
done

regular_barcoded_reads=0
for count in "${final_barcode_counts[@]}"; do
    regular_barcoded_reads=$((regular_barcoded_reads + count))
done
regular_barcodes_sum=$regular_barcoded_reads

unknown_pct=$(awk -v u="$unknown_reads" -v t="$total_reads" 'BEGIN{printf "%.2f", (t>0)?u*100/t:0}')
unclassified_me_pct=$(awk -v m="$unclassified_me_tagged_reads" -v t="$total_reads" 'BEGIN{printf "%.2f", (t>0)?m*100/t:0}')
regular_barcoded_pct=$(awk -v r="$regular_barcoded_reads" -v t="$total_reads" 'BEGIN{printf "%.2f", (t>0)?r*100/t:0}')
me_tagged_pct=$(awk -v m="$me_tagged_reads" -v t="$total_reads" 'BEGIN{printf "%.2f", (t>0)?m*100/t:0}')
other_barcodes_pct=$(awk -v o="$other_barcodes_reads" -v t="$total_reads" 'BEGIN{printf "%.2f", (t>0)?o*100/t:0}')

# The reads passing the length filter should be exactly the reads counted below
if (( n_length_reports > 0 && length_passed_reads != total_reads )); then
    echo "WARNING: reads passing the length filter (${length_passed_reads}) differ from Total Reads (${total_reads})" >&2
fi

{
    if (( n_length_reports > 0 )); then
        echo "Reads from Dorado:,${dorado_reads}"
        echo "Too short (< ${min_length:-length_filter} bp; not counted below):,${too_short_reads}"
    fi
    echo "Total Reads:,${total_reads}"
    echo "Total Demuxed Reads:,${regular_barcoded_reads},${regular_barcoded_pct}%"
    echo "ME/P5-tagged Reads (demuxed reads: removed):,${me_tagged_reads},${me_tagged_pct}%"
    echo "Unclassified Reads without ME/P5:,${unknown_reads},${unknown_pct}%"
    echo "Unclassified ME/P5-tagged Reads:,${unclassified_me_tagged_reads},${unclassified_me_pct}%"
    echo "Other Barcodes (count < 10% of avg):,${other_barcodes_reads},${other_barcodes_pct}%"
    echo ""
    echo ""
    echo "Barcode,Read_Count,Percent_of_Total"
    for barcode in $(printf '%s\n' "${!final_barcode_counts[@]}" | sort -V); do
        count=${final_barcode_counts[$barcode]}
        pct=$(awk -v c="$count" -v t="$regular_barcodes_sum" 'BEGIN{printf "%.2f", (t>0)?c*100/t:0}')
        echo "${barcode},${count},${pct}"
    done
} > "$summary_file"

echo "Successfully generated: $summary_file"
