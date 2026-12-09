# Changelog

## v1.3.1 (2026-12-09)

### Export
- CSV files with `;` as separator now use the decimal comma, as Excel expects in Italian, Spanish and French. Previously Excel read `104.750` as 104750 and could turn `1.5` into a date. With `,` as separator the decimal mark is still `.`. Identifiers (`SampleId`, treatment, pot, ...) are never changed.
- CSV files start with a UTF-8 byte order mark, so Excel shows accented sample names (`Prè_1`) correctly.
- Charts are downloaded through a Blob instead of a `data:` URI, like the CSV files, so large figures are not limited by the URI length.

### Statistics
- Pots are told apart by treatment as detected from the sample name. Previously, when two treatments were given the same custom name, pot 1 of one and pot 1 of the other were averaged as a single pot, halving *n* and changing SD and SE in the summary table, the chart and the replicate balance.

### Interface
- Deselecting every chart parameter and clicking "Generate chart" shows an error instead of drawing all parameters.
- "Deselect all" columns or chart parameters is kept when the language changes.
- Changing the naming scheme, the manual roles or a custom treatment name after step 4 clears the following steps and shows a note to apply the change again. Previously the final file, table and chart kept the old treatments without warning.
- Including a sample again in step 5 removes the "All samples are excluded" error.
- After the example data, your own files use the naming scheme you chose instead of the scheme of the example.
- The name of the loaded file stays in the file field when the language changes.
- Manual scheme: when no part has the Treatment role, the full sample name is used as treatment and a warning is shown. Previously the treatment was empty. The hint now says that all Treatment parts are joined, adjacent or not.
- "Report issues on GitHub" opens the issues page of the repository instead of the author's profile.

### Repository
- Removed unused code: translations of a collapsible guide that was never built, an unused JavaScript variable, CSS rules that matched nothing, a check that was always false and the `anonymize_ip` option, which has no effect in Google Analytics 4.
- Step 4 builds its table with one function for all schemes, and the list of identifier columns is defined once.
- 13 new tests, including one that every translated text is used.

## v1.3 (2026-11-11)

### Quality control
- New step 5: flags duplicate scans (same `SampleId`), missing values, zeros in length, areas, diameter and volume, possible outliers per treatment and unbalanced replicates. Flags never exclude samples by themselves.
- Samples can be excluded one by one, or older duplicate scans in one click (the most recent scan is kept, by date and time when readable). Excluded samples are left out of the final file, the summary table and the chart, and `<name>_qc.csv` lists flags and exclusions.
- Possible outliers: more than 5 MAD from the median on a log scale, for length, surface area, diameter and volume, in treatments with at least 5 samples.
- The following steps are renumbered 6 to 8.

### Loading files
- Several WinRhizo files can be loaded at once and are merged by column name. Columns missing in a file are left empty and listed in a warning, and `source_file` records the file of each sample. Output names use the first file name plus `_merged`.

### Derived traits
- `TipsPerLength(1/cm)` and `ForksPerLength(1/cm)` (Tips or Forks divided by Length) can be selected in step 2. They are not selected by default and are empty when length is zero or missing.

### Export and preferences
- CSV separator: `;` (default) or `,`, for every downloaded CSV.
- Language, palette, sample naming scheme and CSV separator are remembered in the browser between visits. The content of the file is never stored.

## v1.2 (2026-11-04)

### Example data
- "Try with example data" link in step 1: loads a synthetic dataset (4 treatments, 24 samples) with the right sample name scheme, so the app can be tried without a WinRhizo file. It is labelled as synthetic.

### Summary table
- New step 6: n, mean, SD and SE per treatment and parameter, computed on the same experimental unit as the chart (pots, when present), downloadable as `<name>_summary.csv`. SD and SE are empty when n = 1. The chart becomes step 7.

### Exploratory chart
- Chart type: bars, boxplot or points. Boxplot and points use an axis fitted to the data range; bars still start at 0.
- Treatment order can be changed, and it also applies to the summary table. Names that look like a control (`CTRL`, `Control`, `Testimone`, ...) now come first by default. Previously the order was always alphabetical.
- "% of control" view: values are divided by the mean of the first treatment in the list. Panels where that mean is missing or not positive show a message.
- Color palette: NPG (default), Okabe-Ito (colorblind-friendly) or grayscale. A treatment keeps its color when the order changes.
- Download as PDF and SVG as well as PNG, always matching the chart on screen.

## v1.1.1 (2026-11-04)

### Reading the WinRhizo file
- Files that are not UTF-8 (Windows-1252 or Latin-1, e.g. `Prè_1`) are converted when loaded. They previously stopped with the error `input string is invalid`.

### Treatments and replicates
- A sample that does not match the selected scheme no longer changes the replicates of the other samples. Its replicate columns stay empty and a warning is shown (schemes 1 and 2).
- Manual scheme: doubled, leading and trailing separators (`A__1.2`, `_A_1.2`) count as one or are ignored, so they no longer end up as pot or plant values.
- Missing replicates appear as empty cells instead of `NA` in the step 4 table.

### Exploratory chart
- Long format: samples with an empty `pot`, `plant` or `replicate` are no longer lost. With the default roles of the manual scheme, the chart could show a single bar with n=1.
- Long format: text columns can no longer be selected as parameters, and parameters are listed in the same order as in wide format.
- Jitter points are reproducible: the same data give the same figure.

### Interface
- The format label (wide/long) follows the generated file instead of the toggle.
- "Deselect all" followed by "Clean" shows an error instead of silently using the default columns.
- The selected columns counter is translated in all 4 languages.
- Errors in steps 4 to 6, including chart errors, are shown as a message on the page.

### Privacy
- No request reaches Google before consent: the Montserrat web font is no longer downloaded, and `gtag.js` is loaded only after consent to tracking.
- The privacy text now describes what the page contacts: the file stays in the browser, a connection is needed only to open the page, and Google Analytics is loaded only with consent.

### Repository
- Added `tests/run-tests.R` and a synthetic example file, `tests/data/example_winrhizo.txt`.
- Removed unused code.

## v1.1 (2026-10-18)

### Statistics
- **Exploratory chart: no more pseudoreplication.** With the Pot/Plant scheme (including the manual scheme) plants from the same pot are first averaged per pot; mean, SE and jitter points are computed across pots (biological replicates). In v1.0 the SE treated plants as replicates and was therefore underestimated.
- X-axis labels now show the number of replicates, e.g. `CTRL (n=3)`.
- Explanatory note (in all 4 languages) above the chart when a `pot` column is present.
- No error bar is drawn when n = 1 (previously a zero-length arrow was drawn).

### Reading the WinRhizo file
- The first column is always renamed `SampleId`, whatever the WinRhizo version (`RHIZO 2019a`, `RHIZO 2021a`, ...). In v1.0 only `RHIZO 2021a` was recognized; with other versions the sample identifier was excluded.
- Data rows are detected from their content (numeric values in the morphological columns) instead of a fixed position: no sample is lost and no spurious row is added when there are not exactly 4 sub-header rows.
- Decimal commas (`12,345`) are automatically converted to points.
- A UTF-8 BOM at the start of the file is handled.

### Interface
- When changing language, sample ID scheme or the roles in the manual scheme, the following stay visible and consistent: selected columns, custom treatment names, long/jitter toggles, chart parameters. In v1.0 the controls were reset to their defaults while the app kept using the previous choices.
- IDs of the "custom treatment" fields are based on row and upload: sample IDs such as `A.1` and `A_1` no longer share the same field, and a new file no longer inherits the custom names of the previous one.
- Label of scheme 2 aligned with the recommended convention: `Treatment.Pot.Plant`.

### Export
- Distinct file names for each step: `_clean.csv` (step 3), `_treatments.csv` (step 4), `_final.csv` (step 5).
- CSV: quotes are added only to fields containing `;`, quotes or line breaks.

### Repository
- `CITATION.cff` added: GitHub shows a "Cite this repository" button and Zenodo reads the citation metadata from it.
- Removed the obsolete `App.R` prototype (superseded by `CleanRhizo.qmd`) and a stale Quarto freeze cache.
- `_quarto.yml` renders only `CleanRhizo.qmd`, so `README.md` and `CHANGELOG.md` are not published as site pages.

## v1.0 (2026-08-11)
- First public release. DOI: [10.5281/zenodo.21894027](https://doi.org/10.5281/zenodo.21894027)
