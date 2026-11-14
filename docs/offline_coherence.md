# Offline coherence

The headless coherence pipeline lives in `engine/src/coherence`. The desktop
application can call `computeOfflineCoherence` and `compareOfflineCoherence`
from `gui/lib/platform/offline_coherence.dart`. They run off the UI isolate.
There is no new viewer, graph node, or configuration panel in this change.
A native C entry point and a JSON command-line runner expose the same backend.
The browser engine does not currently support this pipeline.

## Default processing

| Stage | Default |
|---|---|
| Montage | Paper's 19-channel order: Fp1 F3 C3 P3 F7 T3 T5 O1 Fz Cz Pz Fp2 F4 C4 P4 F8 T4 T6 O2 |
| Filter | Butterworth analog prototype order 3, 1–50 Hz; six-pole digital bandpass; forward/backward filtering with odd reflection and steady-state initialization |
| Reference | Local Laplacian: channel minus mean of neighbors at unit-sphere Euclidean distance strictly below 0.90 |
| Detrend | Remove linear trend from each continuous referenced channel |
| Windows | Complete non-overlapping 3-second windows, no zero padding |
| Tapers | Symmetric unit-L2 DPSS, time-bandwidth 3, five tapers, equal weighting |
| Output frequencies | Fourier bins from 0 to 50 Hz, inclusive; spacing 1/3 Hz at exact 3-second windows |
| Selected frequency | Nearest Fourier bin to 10 Hz |
| Uncertainty | Point estimates only; no bootstrap inference |

Defaults are optional: an empty configuration uses all of the above. Input
must have a sampling rate strictly greater than 100 Hz for the 50-Hz filter
cutoff. For other rates choose explicit cutoffs. Window/step sample counts are
rounded and reported in the result; a trailing incomplete window is discarded.
Unknown configuration fields are errors, so misspellings cannot silently
change an analysis.

Labels are case-insensitive; T7/T8/P7/P8 are accepted as T3/T4/T5/T6. Missing
paper channels are errors rather than a silent change of montage. Set
`channelLabels` explicitly for a different montage. Channel selection happens
before filtering and referencing.

Provide electrode coordinates in input-channel order when available. Vectors
are normalized to a unit sphere. Without coordinates, the Laplacian uses
BrainStory's existing standard 10-20 coordinate asset and emits a warning.
This is not guaranteed to match the paper's `chanlocs19.mat` geometry. An
electrode without neighbors is an error; adjust the montage, geometry, radius,
or reference explicitly. Alternatives are `commonAverage` and `none`.

Filtering and detrending occur on continuous data, before windows are selected.
Set `cleanWindows` to distinct zero-based indices of manually or externally
accepted windows. Omission uses every complete window and emits a warning:
**no automatic artifact rejection is performed**. Do not concatenate disjoint
clean windows and treat them as a continuous input recording.

## Results and conventions

For each window and taper, the engine computes a complex FFT and
`C[i,j] = X[i] * conjugate(X[j])`. It averages cross-spectra across tapers and
accepted windows before the recording-level Hermitian eigendecomposition.
Scaling is unit-L2 DPSS FFT products divided by sample rate, matching the
Chronux positive-frequency convention (positive frequencies are not doubled).
Power has input-amplitude-squared / Hz units.

Each output frequency includes:

- Channel power: diagonal of the recording-averaged cross-spectrum.
- Complex cross-spectrum: row-major `[real, imaginary]` pairs.
- `coherence`: magnitude of coherency calculated per window and averaged,
  matching the paper's pairwise Chronux convention. It is not squared.
- `epochCoherence`: magnitude of coherency from the recording-averaged matrix.
- `phase`: phase of the recording-averaged cross-spectrum, in radians.
- Descending eigenvalues, leading complex unit eigenvector, and coherent power
  `lambda1 * abs(v1[channel])^2`.
- Global coherence: leading eigenvalue divided by total eigenvalue power.

Undefined coherence/phase is JSON null. Zero-power frequencies have no leading
mode; selecting one is an error. Tiny negative numerical eigenvalues are
clamped to zero. Decomposition uses relative scaling to preserve results for
volts and microvolts. Leading vectors are phase-anchored for reproducible
serialization, but comparisons use phase-invariant subspace angles.

Results contain resolved configuration, retained labels/positions, selected
windows and centers, actual sample counts, requested frequency, actual bin,
optional specparam fit, and warnings. They can be serialized for later reuse.
These are deterministic point estimates. They do **not** reproduce the paper's
frequency-domain bootstrap distributions, ROC analysis, or clinical inference.
Validation is against independent numerical fixtures, not the paper's EEG data.

## Subject-specific frequencies

Set `frequency.kind` to `specparam`. This invokes the actual pinned
`specparam==2.0.0rc7` package using a selected Python executable; it does not use
BrainStory's preliminary Dart FOOOF approximation. Filtering, spectra,
coherence, and mode decomposition remain Rust. Fixed-frequency analysis needs
no Python installation.

Install the optional dependency into your chosen environment:

```sh
/path/to/python -m pip install -r engine/requirements-coherence.txt
```

Example configuration fragment:

```json
{
  "frequency": {
    "kind": "specparam",
    "settings": {
      "python": "/path/to/environment/bin/python",
      "fitRange": [2.0, 40.0],
      "band": [8.0, 13.0],
      "peakWidthLimits": [1.0, 12.0],
      "maxPeaks": 6,
      "minPeakHeight": 0.0,
      "peakThreshold": 2.0,
      "aperiodicMode": "fixed"
    }
  }
}
```

All settings except `python` may be omitted to use these defaults; `python`
also defaults to `python3`. The model receives the mean linear PSD across
retained channels. Specparam internally fits log10 power, with a smooth
aperiodic background (linear in log-log space in fixed mode) and Gaussian
oscillatory peaks. Do not pre-log the input. `knee` mode is also available.

The highest fitted Gaussian amplitude above the aperiodic background within
`band` supplies the subject-specific center frequency. The coherent mode is
read from the nearest computed Fourier bin. Both requested center and actual
bin are retained. The fit includes package version, settings, all peaks,
aperiodic parameters, and background-subtracted log10 power. Bandwidth is twice
the fitted Gaussian standard deviation. No peak in the band is an explicit
error; there is no silent 10-Hz fallback.

A recording supplies one fit; the engine does not infer subject identity. To
hold a subject's frequency fixed across visits, fit an explicitly selected
recording and reuse its returned `specparamFit`:

```json
{"frequency": {"kind": "specparamFit", "fit": "<returned fit object>", "band": [8.0, 13.0]}}
```

Replace the illustrative string with the actual JSON object. The caller is
responsible for ensuring this fit belongs to the intended subject. Use
training/baseline data for this choice when an experiment requires it.

## Rust, native, and desktop APIs

Rust callers use `coherence::analyze(&Recording, &CoherenceConfig)` and
`coherence::compare(&left, &right, allow_different_frequencies)`.

Comparison requires identical ordered channel identities, reference, geometry,
filter and detrending settings. By default it also requires the same actual
frequency. Set `allowDifferentFrequencies=true` explicitly to compare individual
peak modes at different frequencies. Output includes both frequencies, the
principal angle in radians (0 to pi/2), and the normalized angle (0 to 1).
For multiple controls, compare against each control then summarize distances
explicitly; the API does not invent a cohort reference.

Native callers send UTF-8 JSON to `brainstory_coherence` and release its response
using `brainstory_engine_free_string`. Results use `{ "ok": true, "result": ... }`
or `{ "ok": false, "error": ... }`. Desktop calls propagate errors and do not
silently fall back to another implementation.

## Command-line runner

```sh
cargo run --release --manifest-path engine/Cargo.toml --bin brainstory-coherence \
  < request.json > result.json
```

An analysis request has this structure (arrays abbreviated; supply continuous
channel-major data and all 19 channels for the default montage):

```json
{
  "operation": "analyze",
  "recording": {
    "channelLabels": ["C3", "C4"],
    "channels": [[0.1, 0.2], [0.3, 0.4]],
    "sampleRate": 256.0
  },
  "config": {
    "channelLabels": ["C3", "C4"],
    "reference": {"kind": "none"}
  }
}
```

The abbreviated samples are too short to run. Config may be omitted entirely
for a full paper-montage recording. Other configurable fields are
`filterBandHz`, `filterOrder`, `detrend`, `windowSeconds`, `stepSeconds`,
`timeBandwidth`, `taperCount`, `spectrumBandHz`, and `cleanWindows`.

A comparison request contains `operation: "compare"`, `left` and `right` result
objects (the `result` contents, not the outer response envelope), and optional
`allowDifferentFrequencies`. Invalid requests exit nonzero with a JSON error.

## Verification

```sh
cargo test --manifest-path engine/Cargo.toml
BRAINSTORY_TEST_PYTHON=/path/to/python cargo test --manifest-path engine/Cargo.toml \
  real_specparam -- --ignored
```

Committed SciPy fixtures verify bidirectional Butterworth output, DPSS tapers,
complex cross-spectra, eigenvalues, and coherent power. Regenerate independently
with `engine/tests/generate_coherence_reference.py` using NumPy/SciPy. Other
tests cover reference cancellation, amplitude-unit invariance, rank-one
signals, phase invariance, per-window versus epoch coherence, validation, and
the native JSON contract. The opt-in test executes the real specparam package.

Sources: [specparam model](https://specparam-tools.github.io/generated/specparam.SpectralModel.html),
[algorithm](https://specparam-tools.github.io/auto_tutorials/plot_03-Algorithm.html).
