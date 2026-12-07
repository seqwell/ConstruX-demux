process DEMUX_SUMMARIZE {
    //publishDir path: "${params.outdir}/demux_summary", mode: 'copy', pattern: '*.csv'
       
    input:
     path(fq_files)
     path(length_reports)   // CUTADAPT_FILTER step 1 reports: reads before / after the length filter

    output:
     path("*.csv")

    script:
    """
    summarize_barcodes.sh "${params.pool_ID}" "${params.error_rate}" "${params.length_filter}"
    """
}

