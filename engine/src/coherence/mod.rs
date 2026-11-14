//! Offline, frequency-resolved EEG coherence. No GUI dependencies.
mod dpss;
mod filter;
mod specparam;

use nalgebra::{Complex, DMatrix, SymmetricEigen};
use realfft::RealFftPlanner;
use serde::{Deserialize, Serialize};
use std::collections::HashSet;

pub use specparam::{SpecparamFit, SpecparamSettings};
type C = Complex<f64>;

pub const PAPER_CHANNELS: [&str; 19] = [
    "Fp1", "F3", "C3", "P3", "F7", "T3", "T5", "O1", "Fz", "Cz", "Pz", "Fp2", "F4", "C4", "P4",
    "F8", "T4", "T6", "O2",
];

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
pub struct Recording {
    pub channel_labels: Vec<String>,
    /// Channel-major, continuous, finite samples in a consistent physical unit.
    pub channels: Vec<Vec<f64>>,
    pub sample_rate: f64,
    /// Optional positions in input-channel order. Converted to unit vectors.
    #[serde(default)]
    pub coordinates: Option<Vec<[f64; 3]>>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(tag = "kind", rename_all = "camelCase", deny_unknown_fields)]
pub enum Reference {
    Laplacian {
        #[serde(default = "default_radius")]
        radius: f64,
    },
    CommonAverage,
    None,
}
fn default_radius() -> f64 {
    0.90
}
impl Default for Reference {
    fn default() -> Self {
        Self::Laplacian {
            radius: default_radius(),
        }
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(tag = "kind", rename_all = "camelCase", deny_unknown_fields)]
pub enum FrequencySelection {
    Fixed {
        #[serde(default = "default_hz")]
        hz: f64,
    },
    /// Fit the recording's channel-averaged PSD using the real specparam package.
    Specparam {
        #[serde(default)]
        settings: SpecparamSettings,
    },
    /// Reuse a fit from the same subject's independently selected recording.
    SpecparamFit {
        fit: SpecparamFit,
        #[serde(default = "default_band")]
        band: [f64; 2],
    },
}
fn default_hz() -> f64 {
    10.0
}
fn default_band() -> [f64; 2] {
    [8.0, 13.0]
}
impl Default for FrequencySelection {
    fn default() -> Self {
        Self::Fixed { hz: 10.0 }
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(default, rename_all = "camelCase", deny_unknown_fields)]
pub struct CoherenceConfig {
    /// None selects the paper's 19 channels, matching labels case-insensitively.
    pub channel_labels: Option<Vec<String>>,
    pub filter_band_hz: [f64; 2],
    /// Analog prototype order; digital bandpass has twice as many poles.
    pub filter_order: usize,
    pub reference: Reference,
    pub detrend: bool,
    pub window_seconds: f64,
    pub step_seconds: f64,
    pub time_bandwidth: f64,
    pub taper_count: usize,
    pub spectrum_band_hz: [f64; 2],
    /// Optional zero-based window indices, after continuous filtering/referencing.
    /// None uses every complete window; this does not imply artifact rejection.
    pub clean_windows: Option<Vec<usize>>,
    pub frequency: FrequencySelection,
}
impl Default for CoherenceConfig {
    fn default() -> Self {
        Self {
            channel_labels: None,
            filter_band_hz: [1.0, 50.0],
            filter_order: 3,
            reference: Reference::default(),
            detrend: true,
            window_seconds: 3.0,
            step_seconds: 3.0,
            time_bandwidth: 3.0,
            taper_count: 5,
            spectrum_band_hz: [0.0, 50.0],
            clean_windows: None,
            frequency: FrequencySelection::default(),
        }
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct FrequencyResult {
    pub hz: f64,
    pub power: Vec<f64>,
    /// C_ij = E[X_i conjugate(X_j)], row-major complex values [real, imaginary].
    pub cross_spectrum: Vec<[f64; 2]>,
    /// Mean per-window magnitude of coherency (Chronux cohmatrixc convention), row-major.
    /// None when either channel has zero power.
    pub coherence: Vec<Option<f64>>,
    /// Magnitude of coherency of the recording-averaged cross-spectrum.
    pub epoch_coherence: Vec<Option<f64>>,
    /// Phase of C_ij in radians; None when cross-power is zero.
    pub phase: Vec<Option<f64>>,
    pub eigenvalues: Vec<f64>,
    pub global_coherence: Option<f64>,
    /// Unit complex leading eigenvector; absent for zero spectral power.
    pub leading_mode: Option<Vec<[f64; 2]>>,
    pub coherent_power: Vec<f64>,
}
#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CoherenceResult {
    pub config: CoherenceConfig,
    pub channel_labels: Vec<String>,
    pub sample_rate: f64,
    pub window_samples: usize,
    pub step_samples: usize,
    pub window_indices: Vec<usize>,
    pub window_centers_seconds: Vec<f64>,
    pub coordinates: Option<Vec<[f64; 3]>>,
    pub frequencies: Vec<FrequencyResult>,
    pub requested_frequency_hz: f64,
    pub selected_frequency_index: usize,
    pub specparam_fit: Option<SpecparamFit>,
    pub warnings: Vec<String>,
}

fn label(s: &str) -> String {
    match s.trim().to_ascii_uppercase().as_str() {
        "T7" => "T3".into(),
        "P7" => "T5".into(),
        "T8" => "T4".into(),
        "P8" => "T6".into(),
        other => other.into(),
    }
}
fn valid_band(b: [f64; 2], nyquist: f64) -> bool {
    b.iter().all(|x| x.is_finite()) && b[0] >= 0.0 && b[1] > b[0] && b[1] <= nyquist
}
fn normalize(v: [f64; 3]) -> Result<[f64; 3], String> {
    let norm = v.iter().map(|x| x * x).sum::<f64>().sqrt();
    if !norm.is_finite() || norm <= 0.0 {
        return Err("Electrode coordinates must be finite nonzero vectors.".into());
    }
    Ok(v.map(|x| x / norm))
}
fn template_position(name: &str) -> Option<[f64; 3]> {
    include_str!("../../../gui/assets/channel_coordinates/standard_1020_coordinates.csv")
        .lines()
        .skip(1)
        .find_map(|line| {
            let fields: Vec<_> = line.split(',').collect();
            if fields.len() != 4 || label(fields[0]) != label(name) {
                return None;
            }
            Some([
                fields[1].parse().ok()?,
                fields[2].parse().ok()?,
                fields[3].parse().ok()?,
            ])
        })
}

pub fn analyze(recording: &Recording, config: &CoherenceConfig) -> Result<CoherenceResult, String> {
    let fs = recording.sample_rate;
    let n = recording.channels.first().map_or(0, Vec::len);
    if !fs.is_finite()
        || fs <= 0.0
        || n < 2
        || recording.channels.len() != recording.channel_labels.len()
        || recording
            .channels
            .iter()
            .any(|c| c.len() != n || c.iter().any(|x| !x.is_finite()))
    {
        return Err(
            "Expected equal-length finite channels, matching labels, and a positive sample rate."
                .into(),
        );
    }
    let mut unique = HashSet::new();
    if recording
        .channel_labels
        .iter()
        .any(|s| s.trim().is_empty() || !unique.insert(label(s)))
    {
        return Err(
            "Input channel labels must be nonempty and unique, including 10-20 aliases.".into(),
        );
    }
    if !valid_band(config.filter_band_hz, fs / 2.0)
        || config.filter_band_hz[0] <= 0.0
        || config.filter_band_hz[1] >= fs / 2.0
        || !(1..=12).contains(&config.filter_order)
        || !valid_band(config.spectrum_band_hz, fs / 2.0)
    {
        return Err("Invalid filter/spectrum band or filter order (1–12); filter cutoffs must be strictly inside Nyquist.".into());
    }
    if !config.window_seconds.is_finite()
        || !config.step_seconds.is_finite()
        || config.window_seconds <= 0.0
        || config.step_seconds <= 0.0
    {
        return Err("Window and step must be finite positive durations.".into());
    }
    let win = (fs * config.window_seconds).round() as usize;
    let step = (fs * config.step_seconds).round() as usize;
    if win < 4
        || win > n
        || step == 0
        || !config.time_bandwidth.is_finite()
        || config.time_bandwidth <= 0.5
        || config.time_bandwidth >= win as f64 / 2.0
        || config.taper_count == 0
        || config.taper_count > win
        || config.taper_count as f64 > (2.0 * config.time_bandwidth - 1.0).floor()
    {
        return Err("Invalid window or multitaper settings; require 1 <= K <= floor(2*NW-1) and NW < samples/2.".into());
    }
    let wanted = config
        .channel_labels
        .clone()
        .unwrap_or_else(|| PAPER_CHANNELS.iter().map(|s| s.to_string()).collect());
    unique.clear();
    if wanted.len() < 2 || wanted.iter().any(|s| !unique.insert(label(s))) {
        return Err("Select at least two distinct channels.".into());
    }
    let indices: Vec<usize> = wanted
        .iter()
        .map(|s| {
            recording
                .channel_labels
                .iter()
                .position(|x| label(x) == label(s))
                .ok_or_else(|| {
                    format!("Missing channel {s}; supply channelLabels for a different montage.")
                })
        })
        .collect::<Result<_, _>>()?;
    let labels: Vec<String> = indices
        .iter()
        .map(|&i| recording.channel_labels[i].clone())
        .collect();
    let mut warnings = Vec::new();
    let coordinates = if let Some(coords) = &recording.coordinates {
        if coords.len() != recording.channels.len() {
            return Err("Coordinate count must match input channels.".into());
        }
        Some(
            indices
                .iter()
                .map(|&i| normalize(coords[i]))
                .collect::<Result<Vec<_>, _>>()?,
        )
    } else if matches!(config.reference, Reference::Laplacian { .. }) {
        warnings.push("Using BrainStory's standard 10-20 template coordinates, not the paper's chanlocs19.mat. Supply coordinates for exact montage geometry.".into());
        Some(
            labels
                .iter()
                .map(|s| {
                    template_position(s)
                        .ok_or_else(|| {
                            format!("No template coordinates for {s}; supply coordinates.")
                        })
                        .and_then(normalize)
                })
                .collect::<Result<Vec<_>, _>>()?,
        )
    } else {
        None
    };
    let mut data: Vec<Vec<f64>> = indices
        .iter()
        .map(|&i| {
            filter::bandpass(
                &recording.channels[i],
                fs,
                config.filter_band_hz[0],
                config.filter_band_hz[1],
                config.filter_order,
            )
        })
        .collect();
    let nc = data.len();
    match config.reference {
        Reference::None => {}
        Reference::CommonAverage => {
            for t in 0..n {
                let mean = data.iter().map(|c| c[t]).sum::<f64>() / nc as f64;
                for c in &mut data {
                    c[t] -= mean;
                }
            }
        }
        Reference::Laplacian { radius } => {
            if !radius.is_finite() || radius <= 0.0 || radius > 2.0 {
                return Err("Laplacian radius must be in (0,2] on unit-sphere coordinates.".into());
            }
            let xyz = coordinates.as_ref().unwrap();
            let old = data.clone();
            for i in 0..nc {
                let neighbors: Vec<usize> = (0..nc)
                    .filter(|&j| {
                        let dist = (0..3)
                            .map(|k| (xyz[i][k] - xyz[j][k]).powi(2))
                            .sum::<f64>()
                            .sqrt();
                        i != j && dist > 0.0 && dist < radius
                    })
                    .collect();
                if neighbors.is_empty() {
                    return Err(format!("No Laplacian neighbors for {}; change montage, coordinates, radius, or reference.",labels[i]));
                }
                for t in 0..n {
                    data[i][t] -=
                        neighbors.iter().map(|&j| old[j][t]).sum::<f64>() / neighbors.len() as f64;
                }
            }
        }
    }
    if config.detrend {
        let center = (n - 1) as f64 / 2.0;
        let xx = (0..n).map(|t| (t as f64 - center).powi(2)).sum::<f64>();
        for c in &mut data {
            let mean = c.iter().sum::<f64>() / n as f64;
            let slope = c
                .iter()
                .enumerate()
                .map(|(i, x)| (i as f64 - center) * x)
                .sum::<f64>()
                / xx;
            for (i, x) in c.iter_mut().enumerate() {
                *x -= mean + slope * (i as f64 - center);
            }
        }
    }
    if data.iter().flatten().any(|x| !x.is_finite()) {
        return Err("Preprocessing produced non-finite samples.".into());
    }
    let nwindows = 1 + (n - win) / step;
    let windows = config
        .clean_windows
        .clone()
        .unwrap_or_else(|| (0..nwindows).collect());
    unique.clear();
    let mut window_set = HashSet::new();
    if windows.is_empty()
        || windows
            .iter()
            .any(|&i| i >= nwindows || !window_set.insert(i))
    {
        return Err("cleanWindows must contain distinct in-range complete window indices.".into());
    }
    if config.clean_windows.is_none() {
        warnings.push("All complete windows analyzed; no artifact rejection was performed.".into());
    }
    let bins: Vec<usize> = (0..=win / 2)
        .filter(|&i| {
            let f = i as f64 * fs / win as f64;
            f >= config.spectrum_band_hz[0] && f <= config.spectrum_band_hz[1]
        })
        .collect();
    if bins.is_empty() {
        return Err("No Fourier bins in spectrum band.".into());
    }
    let tapers = dpss::tapers(win, config.time_bandwidth, config.taper_count);
    let mut planner = RealFftPlanner::<f64>::new();
    let fft = planner.plan_fft_forward(win);
    let mut scratch = fft.make_scratch_vec();
    let mut input = fft.make_input_vec();
    let mut output = fft.make_output_vec();
    let mut matrices = vec![DMatrix::<C>::zeros(nc, nc); bins.len()];
    let mut coherence_sums = vec![vec![0.0; nc * nc]; bins.len()];
    let mut coherence_counts = vec![vec![0usize; nc * nc]; bins.len()];
    for &w in &windows {
        let mut window_matrices = vec![DMatrix::<C>::zeros(nc, nc); bins.len()];
        for taper in &tapers {
            let mut transforms = vec![vec![C::new(0.0, 0.0); bins.len()]; nc];
            for c in 0..nc {
                for t in 0..win {
                    input[t] = data[c][w * step + t] * taper[t];
                }
                fft.process_with_scratch(&mut input, &mut output, &mut scratch)
                    .map_err(|e| e.to_string())?;
                for (b, &idx) in bins.iter().enumerate() {
                    transforms[c][b] = output[idx];
                }
            }
            for b in 0..bins.len() {
                // Chronux convention: unit-L2 DPSS * sqrt(fs), FFT / fs.
                // Positive-frequency spectra are not doubled.
                for i in 0..nc {
                    for j in 0..nc {
                        window_matrices[b][(i, j)] +=
                            transforms[i][b] * transforms[j][b].conj() / (fs * tapers.len() as f64);
                    }
                }
            }
        }
        for b in 0..bins.len() {
            let m = &window_matrices[b];
            matrices[b] += m.scale(1.0 / windows.len() as f64);
            for i in 0..nc {
                for j in 0..nc {
                    let denominator = m[(i, i)].re.max(0.0).sqrt() * m[(j, j)].re.max(0.0).sqrt();
                    if denominator > 0.0 {
                        coherence_sums[b][i * nc + j] +=
                            (m[(i, j)].norm() / denominator).clamp(0.0, 1.0);
                        coherence_counts[b][i * nc + j] += 1;
                    }
                }
            }
        }
    }
    let frequencies: Vec<FrequencyResult> = matrices
        .into_iter()
        .zip(&bins)
        .enumerate()
        .map(|(b, (m, &i))| {
            let mut result = decompose(m, i as f64 * fs / win as f64)?;
            result.coherence = coherence_sums[b]
                .iter()
                .zip(&coherence_counts[b])
                .map(|(sum, &count)| (count > 0).then(|| sum / count as f64))
                .collect();
            Ok(result)
        })
        .collect::<Result<_, String>>()?;
    let (requested, fit) = match &config.frequency {
        FrequencySelection::Fixed { hz } => (*hz, None),
        FrequencySelection::Specparam { settings } => {
            let fit = specparam::fit(&frequencies, settings)?;
            let hz = fit.select_peak(settings.band)?;
            (hz, Some(fit))
        }
        FrequencySelection::SpecparamFit { fit, band } => {
            (fit.select_peak(*band)?, Some(fit.clone()))
        }
    };
    if !requested.is_finite()
        || requested < frequencies[0].hz
        || requested > frequencies.last().unwrap().hz
    {
        return Err("Requested frequency is outside the computed Fourier range.".into());
    }
    let selected = frequencies
        .iter()
        .enumerate()
        .min_by(|(_, a), (_, b)| {
            (a.hz - requested)
                .abs()
                .total_cmp(&(b.hz - requested).abs())
        })
        .unwrap()
        .0;
    if frequencies[selected].leading_mode.is_none() {
        return Err("No spectral power at selected frequency.".into());
    }
    Ok(CoherenceResult {
        config: config.clone(),
        channel_labels: labels,
        sample_rate: fs,
        window_samples: win,
        step_samples: step,
        window_indices: windows.clone(),
        window_centers_seconds: windows
            .iter()
            .map(|&i| (i * step) as f64 / fs + win as f64 / (2.0 * fs))
            .collect(),
        coordinates,
        frequencies,
        requested_frequency_hz: requested,
        selected_frequency_index: selected,
        specparam_fit: fit,
        warnings,
    })
}

fn decompose(m: DMatrix<C>, hz: f64) -> Result<FrequencyResult, String> {
    let nc = m.nrows();
    if m.iter().any(|x| !x.re.is_finite() || !x.im.is_finite()) {
        return Err("Non-finite cross-spectrum.".into());
    }
    let power: Vec<f64> = (0..nc).map(|i| m[(i, i)].re.max(0.0)).collect();
    let mut cross_spectrum = Vec::new();
    let mut coherence = Vec::new();
    let mut phase = Vec::new();
    for i in 0..nc {
        for j in 0..nc {
            let z = m[(i, j)];
            cross_spectrum.push([z.re, z.im]);
            let denom = power[i].sqrt() * power[j].sqrt();
            coherence.push((denom > 0.0).then(|| (z.norm() / denom).clamp(0.0, 1.0)));
            phase.push((z.norm() > 0.0).then(|| z.arg()));
        }
    }
    // Relative convergence keeps results invariant to volts versus microvolts.
    let scale = power.iter().copied().fold(0.0_f64, f64::max);
    let scaled = if scale > 0.0 { m.scale(1.0 / scale) } else { m };
    let eigen = SymmetricEigen::try_new(scaled, 1e-12, 10000)
        .ok_or("Hermitian eigendecomposition failed to converge.")?;
    let mut order: Vec<usize> = (0..nc).collect();
    order.sort_by(|&i, &j| eigen.eigenvalues[j].total_cmp(&eigen.eigenvalues[i]));
    let eigenvalues: Vec<f64> = order
        .iter()
        .map(|&i| eigen.eigenvalues[i].max(0.0) * scale)
        .collect();
    let total = eigenvalues.iter().sum::<f64>();
    let leading_mode = (total > 0.0).then(|| {
        let v = eigen.eigenvectors.column(order[0]);
        let anchor = v
            .iter()
            .max_by(|a, b| a.norm().total_cmp(&b.norm()))
            .unwrap();
        let rotation = anchor.conj() / anchor.norm();
        v.iter()
            .map(|x| {
                let z = x * rotation;
                [z.re, z.im]
            })
            .collect::<Vec<_>>()
    });
    let coherent_power = leading_mode
        .as_ref()
        .map(|v| {
            v.iter()
                .map(|z| eigenvalues[0] * (z[0] * z[0] + z[1] * z[1]))
                .collect()
        })
        .unwrap_or_else(|| vec![0.0; nc]);
    Ok(FrequencyResult {
        hz,
        power,
        cross_spectrum,
        epoch_coherence: coherence.clone(),
        coherence,
        phase,
        eigenvalues: eigenvalues.clone(),
        global_coherence: (total > 0.0).then(|| eigenvalues[0] / total),
        leading_mode,
        coherent_power,
    })
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ModeDistance {
    pub radians: f64,
    pub normalized: f64,
    pub left_hz: f64,
    pub right_hz: f64,
}
/// Compare selected rank-one complex subspaces, invariant to global phase.
/// Require identical channel order and preprocessing; differing frequencies are opt-in.
pub fn compare(
    left: &CoherenceResult,
    right: &CoherenceResult,
    allow_different_frequencies: bool,
) -> Result<ModeDistance, String> {
    if left
        .channel_labels
        .iter()
        .map(|s| label(s))
        .collect::<Vec<_>>()
        != right
            .channel_labels
            .iter()
            .map(|s| label(s))
            .collect::<Vec<_>>()
        || serde_json::to_value(&left.config.reference).unwrap()
            != serde_json::to_value(&right.config.reference).unwrap()
        || left.coordinates != right.coordinates
        || left.config.filter_band_hz != right.config.filter_band_hz
        || left.config.filter_order != right.config.filter_order
        || left.config.detrend != right.config.detrend
    {
        return Err("Subspace comparison requires the same ordered montage, geometry, reference and preprocessing.".into());
    }
    let l = left
        .frequencies
        .get(left.selected_frequency_index)
        .ok_or("Invalid left frequency index.")?;
    let r = right
        .frequencies
        .get(right.selected_frequency_index)
        .ok_or("Invalid right frequency index.")?;
    if !allow_different_frequencies && (l.hz - r.hz).abs() > 1e-8 {
        return Err(
            "Selected frequencies differ; explicitly allow individual-frequency comparisons."
                .into(),
        );
    }
    let a = l.leading_mode.as_ref().ok_or("Missing left mode.")?;
    let b = r.leading_mode.as_ref().ok_or("Missing right mode.")?;
    if a.len() != left.channel_labels.len() || b.len() != a.len() {
        return Err("Mode dimensions do not match montage.".into());
    }
    let norm = |v: &Vec<[f64; 2]>| {
        v.iter()
            .map(|z| z[0] * z[0] + z[1] * z[1])
            .sum::<f64>()
            .sqrt()
    };
    let denom = norm(a) * norm(b);
    if !denom.is_finite() || denom <= 0.0 {
        return Err("Invalid mode norm.".into());
    }
    let dot: C = a
        .iter()
        .zip(b)
        .map(|(x, y)| C::new(x[0], x[1]).conj() * C::new(y[0], y[1]))
        .sum();
    let radians = (dot.norm() / denom).clamp(0.0, 1.0).acos();
    Ok(ModeDistance {
        radians,
        normalized: radians / std::f64::consts::FRAC_PI_2,
        left_hz: l.hz,
        right_hz: r.hz,
    })
}

#[cfg(test)]
mod tests;

#[derive(Deserialize)]
#[serde(tag = "operation", rename_all = "camelCase", deny_unknown_fields)]
enum Request {
    Analyze {
        recording: Recording,
        #[serde(default)]
        config: CoherenceConfig,
    },
    Compare {
        left: CoherenceResult,
        right: CoherenceResult,
        #[serde(default, rename = "allowDifferentFrequencies")]
        allow_different_frequencies: bool,
    },
}

/// Shared JSON contract for the native API and offline command-line runner.
pub fn execute_json(input: &str) -> Result<serde_json::Value, String> {
    let request: Request = serde_json::from_str(input).map_err(|e| e.to_string())?;
    match request {
        Request::Analyze { recording, config } => {
            serde_json::to_value(analyze(&recording, &config)?)
        }
        Request::Compare {
            left,
            right,
            allow_different_frequencies,
        } => serde_json::to_value(compare(&left, &right, allow_different_frequencies)?),
    }
    .map_err(|e| e.to_string())
}
