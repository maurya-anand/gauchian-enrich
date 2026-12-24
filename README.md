# Gauchian-enrich

[![DOI](https://img.shields.io/badge/DOI-10.5281%2Fzenodo.16366907-blue?style=flat-square)](https://doi.org/10.5281/zenodo.16366907)&nbsp;&nbsp;
[![Gauchian-enrich (RRID:SCR_027296)](https://img.shields.io/badge/RRID-Gauchian--enrich%20(RRID%3ASCR_027296)-blue?style=flat-square)](https://scicrunch.org/resolver/RRID:SCR_027296)&nbsp;&nbsp;
[![bio.tools](https://img.shields.io/badge/bio.tools-gauchian--enrich-blue?style=flat-square)](https://bio.tools/gauchian-enrich)

An annotator for the GBA1 variant calls produced by [Illumina/Gauchian](https://github.com/Illumina/Gauchian).

Gauchian reports which variants a sample carries, in its own notation and without genomic coordinates. `gauchian_enrich` resolves each of those names to a position on hg38, appends the cDNA and protein consequence and the reference and alternative alleles, and tallies how many samples in the cohort carry each variant.

## Quick start

```bash
docker pull ghcr.io/maurya-anand/gauchian-enrich

mkdir -p results
docker run -u $(id -u):$(id -g) -i --rm \
    -v ${PWD}/results:/results \
    ghcr.io/maurya-anand/gauchian-enrich \
    gauchian_enrich -i /example/gauchian_calls.tsv -o /results
```

The image ships a small example at `/example/gauchian_calls.tsv`, so this runs without any input of your own. It writes `results/gauchian_calls.annotated.tsv` and `results/gauchian_calls.counts.tsv`, which should match the files committed in `example/`.

To annotate your own Gauchian output, mount the directory holding it and name the file:

```bash
docker run -u $(id -u):$(id -g) -i --rm \
    -v ${PWD}:/data -v ${PWD}/results:/results \
    ghcr.io/maurya-anand/gauchian-enrich \
    gauchian_enrich -i /data/your_gauchian_output.tsv -o /results
```

## Installation

### With Docker

The `docker pull` in Quick start is the whole installation. The image carries TransVar, the hg38 reference, its index and the annotation database.

### Without Docker

To install locally without Docker, use the provided `Makefile`.

1. Install one of `micromamba`, `mamba` or `conda`. [Miniforge](https://github.com/conda-forge/miniforge) provides `mamba` and `conda` together. `transvar`, `samtools`, `wget`, `perl` and `Parallel::ForkManager` come from the environment created in step 2.

2. Run the following command to install and configure the utility:

```bash
make install
```

`make install` uses whichever of `micromamba`, `mamba` or `conda` it finds, in that order. It creates an environment named `ge-env` from `container/requirements.yaml`, the file the Docker image is built from.

It then downloads the hg38 reference into `anno/`, 940 MB to fetch and 3.3 GB on disk, indexes it with `samtools faidx`, unpacks the annotation database alongside it and writes `anno/transvar.cfg`. Re-running skips whatever is already done.

To keep that data elsewhere, set `ANNO_DIR`:

```bash
make install ANNO_DIR=/data/gauchian-enrich
```

Relative paths are resolved to absolute ones. `make uninstall` reads the path back out of the environment and does not need `ANNO_DIR` again.

Nothing is written outside the environment and this directory. Your `~/.transvar.cfg` is left alone.

3. Activate the environment and run the tool:

```bash
conda activate ge-env
gauchian_enrich --help
```

Or without activating, where `-n` names the environment:

```bash
mamba run -n ge-env gauchian_enrich --help
```

To remove everything:

```bash
make uninstall
```

That deletes the `ge-env` environment and the reference, index, annotation database and config under `anno/`, or under whatever `ANNO_DIR` the install used. Files you put in `anno/` yourself are kept, and so is a `~/.transvar.cfg` this tool did not write. Your conda installation is untouched.

## Input

A Gauchian `.tsv` file, given with `-i`. Four columns are required, found by name rather than by position:

| column | used for |
|---|---|
| `Sample` | the sample identifier, carried into both output files |
| `CN(GBA+GBAP1)` | copy number of GBA1 plus GBAP1; any value other than 4 is reported in the counts file |
| `GBAP1-like_variant_exon9-11` | variant calls phased to the GBAP1-like region |
| `other_unphased_variants` | variant calls that could not be phased |

Every other column is copied into the annotated output untouched. Gauchian writes seven columns. An extra `ID` column, or any other addition, needs no adjustment. A missing `Sample`, `CN(GBA+GBAP1)` or `GBAP1-like_variant_exon9-11` stops the run with a message naming the column and exits non-zero.

Gauchian writes `None` for an absent value, never an empty field. The two alleles in `GBAP1-like_variant_exon9-11` are joined with `/`, so `L483P/` is one allele carrying L483P and one carrying nothing.

### What gets annotated

Gauchian names variants in several notations, and not everything it reports is a variant with a position. Each kind is handled as follows.

| Gauchian reports | example | what this tool does |
|---|---|---|
| a cDNA change with its protein change | `c.1093G>A(p.Glu365Lys)` | annotates the cDNA change; the protein change is used only if the cDNA change cannot be resolved |
| a cDNA change alone | `c.115+1G>A` | annotates the cDNA change; the protein field stays empty |
| a cDNA range missing its underscore | `c.680681delinsGG` | repairs the range to `c.680_681delinsGG` and annotates it |
| a protein change in one-letter form | `L483P`, `A495P`, `D448H` | annotates the protein change |
| a recombinant allele | `RecNciI`, `RecTL` | reported under its own name, without coordinates |
| a recombinant allele carrying a variant | `c.1263del+RecTL` | split in two: the variant is annotated, the recombinant allele is reported |
| no variant | `None` | the row is carried through with the annotation fields empty |

A protein change can be produced by more than one DNA change, so the cDNA change is preferred wherever Gauchian gives both.

Five names in Gauchian's data files are missing the underscore an HGVS range requires: `c.222224del`, `c.403404del`, `c.595596del`, `c.680681delinsGG` and `c.9394insG`. The tool splits the position digits in half and keeps the result only if the protein residue it resolves to matches the one Gauchian reported.

Recombinant alleles are stretches of GBA1 replaced by GBAP1 sequence, not changes at a single position. They are recorded under their own name in both output files, with `recombinant_allele` in the `info` field.

## Output

Two files per run, written into the directory given with `-o` and named from `--prefix`, which defaults to the input file's basename:

| file | contents |
|---|---|
| `<prefix>.annotated.tsv` | the input with eleven annotation fields appended, one row per variant |
| `<prefix>.counts.tsv` | how many samples carry each variant |

Both files cover the whole input, and their names come from the input filename.

### `<prefix>.annotated.tsv`

The input columns come first, unchanged, followed by eleven annotation fields:

| field | contents |
|---|---|
| `input` | the variant this row is about, as submitted for annotation. A recombinant allele row carries the label itself |
| `transcript` | the RefSeq accession the coordinates below are given against |
| `gene` | `GBA` |
| `strand` | `-`, since GBA1 lies on the reverse strand |
| `coordinates(gDNA/cDNA/protein)` | the change at all three levels, slash separated, such as `chr1:g.155236376C>T/c.1093G>A/p.E365K`. A `.` in any position means the change has no representation at that level, as an intronic variant has no protein change |
| `region` | where the variant falls in the transcript, such as `inside_[cds_in_exon_9]` |
| `info` | semicolon-separated detail: consequence class (`CSQN`), reference and alternative codon, and database cross-references. A recombinant allele row carries `recombinant_allele` |
| `CHROM` | chromosome |
| `POS` | position in VCF convention, left-anchored, which for an insertion or deletion differs from the HGVS position shown in `coordinates` |
| `REF` | reference allele |
| `ALT` | alternative allele |

One input row becomes one output row per variant. A sample carrying three variants appears on three rows with its original columns repeated, so the row count is not the sample count.

A sample with no variants, and a variant that could not be resolved, get eleven empty fields. A recombinant allele carries its label in `input` and `recombinant_allele` in `info`. Every row has the same number of columns.

Rows are written by parallel workers and arrive in no particular order. Sort before comparing two runs.

### `<prefix>.counts.tsv`

| Variant | Sample_count | Sample |
|---|---|---|
| CN(GBA+GBAP1) = 3 | 1 | SAMPLE-004 |
| CN(GBA+GBAP1) = None | 2 | SAMPLE-005,SAMPLE-006 |
| RecNciI | 1 | SAMPLE-003 |
| c.115+1G>A | 1 | SAMPLE-007 |
| p.L483P | 2 | SAMPLE-001,SAMPLE-002 |

The `Variant` column holds four kinds of key:

- a protein change, taken from the annotated coordinates;
- the cDNA change, where the variant has no protein consequence;
- a recombinant allele name;
- `CN(GBA+GBAP1) = n`, for any sample whose copy number is not 4, including `None` for a sample Gauchian could not assess at all.

A sample reported as `None` in every column appears under `CN(GBA+GBAP1) = None`, so every sample in the input is accounted for.

## Annotation source

| | |
|---|---|
| reference genome | hg38 (GRCh38) |
| transcript set | RefSeq, longest transcript |
| annotator | [TransVar](https://github.com/zwdzwd/transvar) 2.5.10.20211024 |

Coordinates are reported against `NM_001005741.2` when resolved from a cDNA change and `NM_001005742.2` when resolved from a protein change, so one file can name both. For GBA1 the two give identical gDNA, cDNA and protein coordinates, and each row names the transcript its values came from. Neither is MANE Select `NM_000157.4`, which ClinVar and most clinical reports cite.

The annotator version is pinned in `container/requirements.yaml`, which both the Docker image and `make install` build from.

## Command-line options

- `--input` or `-i`: the input `.tsv` file generated by the Gauchian tool. Required.
- `--output` or `-o`: the directory to write the output files into. Defaults to the current directory. The directory has to exist already; the tool will not create it.
- `--prefix` or `-p`: the basename to give both output files. Defaults to the input file's name with its extension removed.
- `--force` or `-f`: overwrite output files that already exist. Without it the tool refuses to start and names the files it found.
- `--help` or `-h`: display usage instructions.
- `--version` or `-v`: display the version of the `gauchian_enrich` tool.

Errors go to standard error and exit non-zero. `--help` and `--version` print to standard output and exit 0.

## Limitations

- Recombinant alleles have no single position and are reported by name without coordinates.
- The tool resolves Gauchian's variant names to coordinates. It does not re-call variants or assess pathogenicity.
- The reported transcript is not MANE Select.
- A variant name outside Gauchian's vocabulary may not resolve. The row is carried through with empty annotation fields.
- Row order in the annotated file is not deterministic.

## References

- Toffoli, M., Chen, X., Sedlazeck, F.J. et al. Comprehensive short and long read sequencing analysis for the Gaucher and Parkinson's disease-associated GBA gene. Commun Biol 5, 670 (2022). [https://doi.org/10.1038/s42003-022-03610-7](https://doi.org/10.1038/s42003-022-03610-7)
- Zhou, W., Chen, T., Chong, Z. et al. TransVar: a multilevel variant annotator for precision genomics. Nat Methods 12, 1002-1003 (2015). [https://doi.org/10.1038/nmeth.3622](https://doi.org/10.1038/nmeth.3622)

## Citation

If you use this tool for your analysis, please cite `gauchian-enrich` as follows:

> SciCrunch ID: [Gauchian-enrich (RRID:SCR_027296)](https://scicrunch.org/resolver/RRID:SCR_027296)
>
> bio.tools ID: [biotools:gauchian-enrich](https://bio.tools/gauchian-enrich)
>
> Anand Maurya. (2026). maurya-anand/gauchian-enrich: v2.0.0 (v2.0.0). Zenodo. [https://doi.org/10.5281/zenodo.25612008](https://doi.org/10.5281/zenodo.25612008)
