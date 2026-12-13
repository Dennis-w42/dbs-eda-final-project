# Hybrid chronic-disease data lake: local prototype

## What is implemented

This directory contains a reproducible, small, **local** data-lake snapshot: genuine public-source NHANES survey transport files, their CDC codebooks, and one unstructured NIDDK article. The three structured data files represent different questionnaire components from the same NHANES 2021-2023 survey cycle. The source documents are retained as acquired, and selected columns / plain article text are materialized as simple curated assets. No prediction, prevalence estimate or clinical insight has been computed. Data collection is not evidence of a deployed cloud service; cloud deployment and any account-specific configuration must be documented separately.

`manifest.json` is the machine-readable catalog: per-asset source URL, snapshot access time in UTC, source version, relative object path, SHA-256, byte count, granularity, fields, use terms, derived lineage and (for tabular assets) row count. Original source documents, including codebooks and narrative article, live under `raw/`; derived projections and extracted text live under `curated/`. Hashes bind records to the exact downloaded bytes. The recorded `snapshot_accessed_at_utc` / per-item `accessed_at_utc` is the common build-start time, not an exact download timestamp for each object. The source service and its pages may change; a new capture is a new version, so do not silently overwrite an earlier manifest.

| Data asset | Scope and grain | Source and release |
|---|---|---|
| `BPQ_L.XPT` | Blood-pressure and cholesterol interview; one survey participant/component; 8,501 rows | CDC/NCHS NHANES Aug 2021-Aug 2023, published Sept. 2024, [codebook](https://wwwn.cdc.gov/Nchs/Data/Nhanes/Public/2021/DataFiles/BPQ_L.htm) |
| `DIQ_L.XPT` | Diabetes interview; one survey participant/component; 11,744 rows | Same cycle; [codebook](https://wwwn.cdc.gov/Nchs/Data/Nhanes/Public/2021/DataFiles/DIQ_L.htm) |
| `DEMO_L.XPT` | Demographics and survey design; one survey participant; 11,933 rows | Same cycle; [codebook](https://wwwn.cdc.gov/Nchs/Data/Nhanes/Public/2021/DataFiles/DEMO_L.htm) |
| `risk_factors_type2.html` | One unstructured public patient-education article, not a patient record | NIDDK, [Risk Factors for Type 2 Diabetes](https://www.niddk.nih.gov/health-information/diabetes/overview/risk-factors-type-2-diabetes), last reviewed July 2022 in page metadata; structured page metadata reports publication and modification on 2026-09-14; HTML and extracted text are preserved |

**Curated field dictionary.** The full field names in each original are in the manifest; full codebooks and response categories are in `raw/nhanes_2021_2023/*_codebook.html`. The CSV projection retains original numeric codes and missing values, with no clinical recoding or synthetic rows:

- `BPQ_L_selected.csv`: `SEQN` (survey respondent number), `BPQ020` (ever told high blood pressure), `BPQ030` (told high blood pressure at least twice), `BPQ150` (takes high blood pressure medication), `BPQ080` (ever told high cholesterol), `BPQ101D` (takes medication to lower cholesterol).
- `DIQ_L_selected.csv`: `SEQN`, `DIQ010` (doctor told participant they have diabetes), `DID040` (age first told), `DIQ160` (ever told prediabetes), `DIQ050` (takes insulin), `DIQ070` (takes diabetes pills).
- `DEMO_L_selected.csv`: `SEQN`, `RIDSTATR` (interview/examination status), `RIAGENDR` (gender code as published), `RIDAGEYR` (age in years, 80 includes 80+), `WTINT2YR` (interview weight), `WTMEC2YR` (exam weight), `SDMVSTRA` and `SDMVPSU` (masked design variables).
- Text: original article HTML and extracted article text including section headings and references. Extraction strips HTML markup and normalizes whitespace; because the article container also includes sharing controls and previous/next navigation, those extraneous elements may appear in the extracted text. This is a basic extraction, not a fully cleaned research corpus. It does not identify people or infer diagnoses. The original HTML remains authoritative, including links and layout.

NHANES uses coded responses, skip patterns, age-specific eligibility, top codes and survey weights. A blank is not necessarily a negative response; follow each codebook. Components have different eligible populations, so row counts need not match. `SEQN` can relate components **within this same NHANES cycle** for statistical analysis, but is not an insurance member identifier. The survey uses complex sample design; weights, strata and PSUs and the appropriate official analytic guidance are necessary for population inference. These public data are neither claims nor a longitudinal panel and cannot by themselves establish causality, future incidence, an individual risk score or suitability for pricing.

## Reproduce and verify

Python 3.10+ is required. Offline integrity verification needs only the Python standard library:

```sh
python3 build_lake.py --verify
```

Verification checks every manifest-listed object's SHA-256. To capture the same public endpoints anew, use a **fresh, empty copy of this directory containing `build_lake.py`**, create a virtual environment there, install `pandas>=2.2,<4`, and run `.venv/bin/python build_lake.py`. Then compare its manifest against this snapshot:

```sh
python3 -m venv .venv
.venv/bin/python -m pip install 'pandas>=2.2,<4'
.venv/bin/python build_lake.py
```

Prefer a fresh directory for every capture. The explicit `--refresh` switch replaces the snapshot in the current directory **one file at a time**; it is not an atomic transaction. A failed refresh can leave mixed old and new files and an obsolete manifest. Preserve the earlier copy first and verify after any refresh; do not treat a failed refresh as a valid snapshot. Network access to CDC and NIDDK is needed. The build validates respondent IDs, requires expected fields, preserves each original XPT and codebook, and checks all manifest hashes after writing. The extracted files are byte-stable for a fixed source response and pandas formatting version; source websites and versions can change.

## Governance and EDA integration

NCHS public-use datasets are for statistical reporting and analysis only; users must not attempt to identify survey participants, or link to individually identifiable data. See the [NCHS data user agreement](https://www.cdc.gov/nchs/policy/data-user-agreement.html). Do **not** connect `SEQN` to Part I `Person`, insured, member, account, policy or claim. For this demonstration, curated survey components may be connected to one another by `SEQN` only within the same NHANES cycle. The NIDDK article is a public educational text, not an individual clinical record. NIDDK asks users to acknowledge its content and disallows implied endorsement; third-party graphics may be separately restricted ([copyright policy](https://www.niddk.nih.gov/copyright)).

The Part I EDA can catalog these as external `data_asset` / versioned `asset_version` records (immutability requires storage policy and operational controls), referencing lake URI and checksum. A human-reviewed topic/measure reference can connect a document or an approved, sufficiently aggregated statistical result to a chronic-condition concept or a population cohort definition, with source, version, period, method, uncertainty and quality attached. This is a **design path**, not an existing linkage or inference. Do not attach raw survey respondents or unreviewed extracted text to insured individuals, or use them directly for individual decisions. Apply access control, encryption, audit logging, source and schema validation, retention and governance review before production use.
