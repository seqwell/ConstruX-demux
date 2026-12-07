# ConstruX-demux standalone script (no Nextflow, no containers)

`construx_demux_standalone.sh` demultiplexes Oxford Nanopore data from seqWell **ConstruX** libraries with a single shell script, for computers where Nextflow, Docker or Singularity are not available or not wanted. It runs the same core steps as the pipeline and gives the same per-barcode read counts:

1. **Dorado demux** with the seqWell 384 barcodes, read from the left (5′) end of each read.
2. **Combine** Dorado's output into one file per barcode.
3. **Filter** with cutadapt: drop reads shorter than 150 bp, then set aside reads that still contain an ME or P5 adapter (mostly chimeras, which would otherwise cause crosstalk between samples).
4. **Demux report**: reads and percentage per barcode and the demux rate, with the same rows and rules as the pipeline's report, including the "Other Barcodes" line.

Input can be **FASTQ** (`.fastq`, `.fq`, gzipped or not) or **unaligned BAM**, typically MinKNOW's `fastq_pass` / `bam_pass` folders.

- **FASTQ input:** the MinKNOW header fields (run ID, channel, start time, flow cell, basecall model) are restored in the output reads as SAM tags, as in the pipeline.
- **BAM input:** you also get a filtered BAM per barcode, containing only the clean reads with all their BAM tags.

The pipeline additionally checks inputs, splits large files, and makes read-length plots and NanoStat/MultiQC reports. Use it when Nextflow is available.

---

## Files

```
ConstruX-demux/
├── standalone/
│   ├── construx_demux_standalone.sh   # the script
│   ├── run.sh                     # launcher: settings in the file or as KEY=value
│   ├── test.sh                    # runs the script on test_data/
│   ├── setup_conda_env_standalone.sh   # minimal conda environment (Option B)
│   └── README.md
├── bin/                           # shared with the pipeline:
│   ├── extract_fastq_tags.py      #   saves the MinKNOW header fields
│   └── reheader_reads.py          #   restores them after Dorado
├── assets/                        # shared with the pipeline:
│   ├── barcodes.384.fa            #   seqWell 384 barcode sequences
│   └── arrangement.toml           #   how the barcodes sit in the reads
└── test_data/                     # shared with the pipeline: fastq_pass/, bam_pass/
```

The script uses the pipeline's `bin/`, `assets/` and `test_data/`, so the two always use the same barcodes and helper scripts. It finds them one folder up from its own location, so keep `construx_demux_standalone.sh` in `standalone/`: a copy on its own in another folder stops with "barcode FASTA not found" or "bin/... not found". There is no need to copy it anyway. Call it by its full path from the folder you want the results in (see [Running](#running)). Copying `run.sh` is fine, because its `SCRIPT_DIR` setting points back to `standalone/`.

---

## Installation

You need `dorado` (2.1.1), `cutadapt`, `python3` and, for BAM input, `samtools`. Install them in a dedicated conda environment rather than globally or in a shared environment, so the versions match the pipeline and do not interfere with other tools.

### Option A: the pipeline's conda environment (recommended)

From the repository folder:

```bash
bash setup_conda_env.sh
conda activate construx-demux-nf
```

This creates the `construx-demux-nf` environment from `environment.yml` and adds Dorado 2.1.1 for your system (macOS Apple Silicon, Linux x86-64 or arm64). The same environment also runs the pipeline with `-profile conda`.

### Option B: a minimal environment

If you only need the standalone script, `setup_conda_env_standalone.sh` creates a smaller environment, `construx-demux`, with only Python 3.12, cutadapt 5.0 and samtools 1.21, and adds Dorado 2.1.1 for your system (macOS Apple Silicon, Linux x86-64 or arm64). From the repository folder:

```bash
bash standalone/setup_conda_env_standalone.sh
conda activate construx-demux
```

It ends by printing the version of every tool. Running it again is safe: an existing environment and Dorado installation are kept. A different environment name can be given as an argument, e.g. `bash standalone/setup_conda_env_standalone.sh my_env`.

If the Dorado download fails (for example because the link changed), copy the link for your system from the [Dorado README](https://github.com/nanoporetech/dorado) and run `DORADO_URL=<link> bash standalone/setup_conda_env_standalone.sh`. Demultiplexing does not need a GPU or basecalling models.

With this environment, use `CONDA_ENV=construx-demux` with `run.sh` (its default is `construx-demux-nf`).

### Check the installation

```bash
dorado --version      # 2.1.1+...
cutadapt --version    # 5.0
samtools --version | head -1
```

### Run the test

From the repository folder, with the environment active:

```bash
bash standalone/test.sh
```

This demultiplexes `test_data/fastq_pass` and `test_data/bam_pass` and writes `test_out_fastq/` and `test_out_bam/` in the current folder. It ends with:

```
=== Both tests finished
FASTQ: test_out_fastq/demux_report.csv  (... barcode FASTQ files)
BAM:   test_out_bam/demux_report.csv    (... barcode BAM files)
```

To run the test again, delete `test_out_fastq/` and `test_out_bam/` first. An optional number sets the threads, e.g. `bash standalone/test.sh 8`.

---

## Running

**From the command line**, with the environment active. Go to the folder where you want the results, and call the script by its full path; it can be run on data anywhere, from any folder:

```bash
cd /path/to/my_run                        # e.g. the folder that holds fastq_pass/
bash /path/to/ConstruX-demux/standalone/construx_demux_standalone.sh \
    -i fastq_pass \
    -o demux_out \
    -t 8
# results: /path/to/my_run/demux_out/
```

| Option | Meaning | Default |
|---|---|---|
| `-i` | Input: a folder of FASTQ files, a folder of BAM files, or a single FASTQ or BAM file. A folder must contain one type only. | required |
| `-o` | Output folder (must not already contain results) | required |
| `-t` | Threads | `4` |

The input type (FASTQ or BAM) is detected automatically. Only files directly inside the input folder are used, not files in sub-folders.

**With the launcher** (`run.sh`), if you prefer named settings to options. It activates the conda environment for you. Either copy it next to your data and edit the settings at its top (`INPUT`, `OUTDIR`, `SCRIPT_DIR`, and optionally `THREADS`, `CONDA_ENV`):

```bash
cp /path/to/ConstruX-demux/standalone/run.sh my_run.sh
# edit my_run.sh
bash my_run.sh
```

or give the settings as `KEY=value` arguments, which override the values in the file:

```bash
bash /path/to/ConstruX-demux/standalone/run.sh \
    INPUT=fastq_pass OUTDIR=demux_out \
    SCRIPT_DIR=/path/to/ConstruX-demux/standalone THREADS=8
```

`CONDA_ENV` is the conda environment that `run.sh` activates before running the script. It defaults to `construx-demux-nf` (Option A); use `CONDA_ENV=construx-demux` for the Option B environment. If you have already activated the environment yourself, or installed the tools without conda, give `CONDA_ENV=` with nothing after the `=`: `run.sh` then activates nothing and uses the `dorado`, `cutadapt` and `samtools` your terminal already finds.

### Advanced options

The read filtering and barcode settings default to the values validated for ConstruX libraries, the same as the pipeline's. Keep them unless seqWell advises otherwise; changing them changes which reads are kept and makes results no longer comparable with the pipeline. They can only be changed by calling the script directly (`run.sh` does not pass them):

| Option | Meaning | Default |
|---|---|---|
| `-l` | Minimum read length in bp (pipeline: `--length_filter`) | `150` |
| `-e` | Maximum error rate for ME/P5 detection (pipeline: `--error_rate`) | `0.106` |
| `-b` | Barcode FASTA (pipeline: `--barcodes`) | `assets/barcodes.384.fa` |
| `-a` | Barcode arrangement (pipeline: `--arrangement_toml`) | `assets/arrangement.toml` |

`-b` and `-a` are only needed for a different barcode set; pass both together.

**Examples:**
```bash
S=/path/to/ConstruX-demux/standalone

# MinKNOW FASTQ folder
bash $S/construx_demux_standalone.sh -i run1/fastq_pass -o run1_demux -t 8

# MinKNOW BAM folder (also writes filtered BAMs)
bash $S/construx_demux_standalone.sh -i run1/bam_pass -o run1_demux_bam -t 8

# one merged FASTQ file
bash $S/construx_demux_standalone.sh -i run1_all.fastq.gz -o run1_demux
```

The output folder is created where you run the command (or at the path you give). The script prints its progress (steps 0–4) and, at the end, the first lines of the demux report.

---

## Results

```
demux_out/
├── demux_report.csv                        # read counts and rates (see below)
├── demuxed_fastq/                          # the reads to use
│   ├── barcode001/
│   │   └── barcode001.seqWell.fastq.gz
│   ├── ...
│   └── unknown.fastq.gz                    # reads without an identified barcode
├── demuxed_bam/                            # BAM input only: filtered BAMs, all tags kept
│   ├── barcode001/
│   │   ├── barcode001.seqWell.bam
│   │   └── barcode001.seqWell.bam.bai
│   └── ...
├── other/
│   └── ME_tagged_fastq/                    # set aside because they contain ME or P5
│       ├── barcode001.ME.tagged.fastq.gz
│       └── ...
├── intermediate/                           # Dorado output and combined reads; can be deleted
└── logs/                                   # logs of each tool, for troubleshooting
```

**Use the files in `demuxed_fastq/`** (and `demuxed_bam/` for BAM input). Barcodes with no reads left after filtering have no folder. `intermediate/` can be deleted once you have checked the results.

The folder and file names are the same as the pipeline's, so downstream scripts work on either output. The pipeline also writes flat copies (`demuxed_fastq_flat/`, `demuxed_bam_flat/`) and read-length and MultiQC reports; the script does not.

### The demux report

`demux_report.csv` opens in Excel or any spreadsheet program. Example (illustrative numbers):

```
Reads from Dorado:,4588
Too short (< 150 bp; not counted below):,106
Total Reads:,4482
Total Demuxed Reads:,3870,86.35%
ME/P5-tagged Reads (demuxed reads: removed):,14,0.31%
Unclassified Reads without ME/P5:,566,12.63%
Unclassified ME/P5-tagged Reads:,14,0.31%
Other Barcodes (count < 10% of avg):,18,0.40%

Barcode,Read_Count,Percent_of_Total_Demuxed,Percent_of_Total
barcode001,52,1.34%,1.16%
...
```

| Line | Meaning |
|---|---|
| Reads from Dorado | all reads in the input |
| Too short | reads below `-l` bp; not included in the lines below |
| Total Reads | reads of at least `-l` bp; the base for all percentages |
| Total Demuxed Reads | clean reads assigned to a barcode, excluding Other Barcodes; the percentage is the **demux rate** |
| ME/P5-tagged Reads | reads with a barcode that were set aside because they contain an adapter |
| Unclassified Reads without ME/P5 | reads without an identified barcode (`demuxed_fastq/unknown.fastq.gz`) |
| Unclassified ME/P5-tagged Reads | reads without an identified barcode that contain an adapter (`other/ME_tagged_fastq/unclassified.ME.tagged.fastq.gz`) |
| Other Barcodes | clean reads in barcodes with fewer than 10% of the average barcode read count (see below) |
| Percent_of_Total_Demuxed | the barcode's share of Total Demuxed Reads |
| Percent_of_Total | the barcode's share of Total Reads |

**Other Barcodes.** The average is taken over all barcodes that have clean reads (whole numbers, rounded down), and a barcode with fewer clean reads than one tenth of it is counted on this line instead of in the table and in Total Demuxed Reads. These are usually barcodes that were not used in the pool. Their reads are still in `demuxed_fastq/`, so check the table against your sample sheet before using a file.

The rows, labels and rules are the same as in the pipeline's demux report (`bin/summarize_barcodes.sh`), so the numbers can be compared directly. The script adds the `Percent_of_Total` column; its `Percent_of_Total_Demuxed` is the column the pipeline calls `Percent_of_Total`.

### Read headers

- **FASTQ input:** each read keeps its ID, and the original MinKNOW information is added as tab-separated SAM tags, e.g.
  `@ab3adcb8-…  RG:Z:<run ID>  ch:i:100  st:Z:<start time>  fn:Z:<flow cell>  …  bv:Z:<basecall model>`
- **Modified-base calls** (`MM`/`ML` tags) are only carried through with BAM input; any in a FASTQ header are left out, because their positions no longer match the reads after the barcode is trimmed.
- **BAM input:** the FASTQ keeps the main tags (`qs`, `ch`, `rn`, `st`, `RG`, `fn`, `BC`, and `MM`/`ML` if present) but not the large signal move table. The filtered BAM in `demuxed_bam/` keeps every tag.

---

## Troubleshooting

| Message | What to do |
|---|---|
| `ERROR: '<tool>' not found on PATH` | Activate the environment (`conda activate construx-demux-nf`, or `construx-demux` for Option B) or install the missing tool. |
| `ERROR: ... contains both FASTQ and BAM files` | Point `-i` at a folder with one file type only. |
| `ERROR: no .fastq/.fq(.gz) or .bam files found` | Check the path; files in sub-folders are not used. Use the folder that contains the files. |
| `ERROR: ... already contains results` | Choose a new `-o`, or delete the old output folder. |
| `ERROR: barcode FASTA not found` / `arrangement TOML not found` | Run the script from the `standalone/` folder of the repository (it uses `../assets/`), or pass `-b` and `-a`. |
| `ERROR: .../bin/... not found` | Same: the script uses the repository's `bin/` folder, so it cannot be copied out on its own. |
| `ERROR: set INPUT and SCRIPT_DIR ...` (run.sh) | Edit the settings at the top of your copy of `run.sh`, or give them as `KEY=value` arguments. |
| `ERROR: unknown argument ...` (run.sh) | Use `KEY=value` with one of the setting names listed in the message (e.g. `OUTDIR`, not `OUTPUT`). |
| `ERROR: Dorado produced no output files` | See `logs/dorado.log`; often a wrong barcode or arrangement file. |
| Very low demux rate | Check that the data are seqWell ConstruX libraries basecalled with hac or sup, and that `-b` / `-a` (if given) are a matching pair. |
