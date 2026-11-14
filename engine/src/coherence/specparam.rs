use super::FrequencyResult;
use serde::{Deserialize, Serialize};
use std::io::Write;
use std::process::{Command, Stdio};

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(default, rename_all = "camelCase", deny_unknown_fields)]
pub struct SpecparamSettings {
    pub python: String,
    pub fit_range: [f64; 2],
    pub band: [f64; 2],
    pub peak_width_limits: [f64; 2],
    pub max_peaks: usize,
    pub min_peak_height: f64,
    pub peak_threshold: f64,
    pub aperiodic_mode: String,
}
impl Default for SpecparamSettings {
    fn default() -> Self {
        Self {
            python: "python3".into(),
            fit_range: [2.0, 40.0],
            band: [8.0, 13.0],
            peak_width_limits: [1.0, 12.0],
            max_peaks: 6,
            min_peak_height: 0.0,
            peak_threshold: 2.0,
            aperiodic_mode: "fixed".into(),
        }
    }
}
#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
pub struct Peak {
    pub center_frequency_hz: f64,
    pub amplitude: f64,
    pub bandwidth_hz: f64,
}
#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
pub struct SpecparamFit {
    pub version: String,
    pub settings: SpecparamSettings,
    pub peaks: Vec<Peak>,
    pub aperiodic_parameters: Vec<f64>,
    pub frequencies: Vec<f64>,
    pub aperiodic_log10_power: Vec<f64>,
    pub residual_log10_power: Vec<f64>,
}
impl SpecparamFit {
    pub fn select_peak(&self, band: [f64; 2]) -> Result<f64, String> {
        if self.version.is_empty()
            || !band.iter().all(|x| x.is_finite())
            || band[0] <= 0.0
            || band[1] <= band[0]
            || self.peaks.iter().any(|p| {
                !p.center_frequency_hz.is_finite()
                    || !p.amplitude.is_finite()
                    || !p.bandwidth_hz.is_finite()
                    || p.bandwidth_hz <= 0.0
            })
        {
            return Err("Invalid specparam fit or peak-selection band.".into());
        }
        self.peaks.iter().filter(|p|p.center_frequency_hz>=band[0] && p.center_frequency_hz<=band[1] && p.amplitude>0.0)
            .max_by(|a,b|a.amplitude.total_cmp(&b.amplitude))
            .map(|p|p.center_frequency_hz).ok_or_else(|| "Specparam found no fitted peak in the requested band; no fixed-frequency fallback was applied.".into())
    }
}

pub fn fit(
    spectrum: &[FrequencyResult],
    settings: &SpecparamSettings,
) -> Result<SpecparamFit, String> {
    let finite = |b: [f64; 2]| b.iter().all(|x| x.is_finite()) && b[0] > 0.0 && b[1] > b[0];
    if !finite(settings.fit_range)
        || !finite(settings.band)
        || !finite(settings.peak_width_limits)
        || settings.band[0] < settings.fit_range[0]
        || settings.band[1] > settings.fit_range[1]
        || settings.fit_range[0] < spectrum[0].hz
        || settings.fit_range[1] > spectrum.last().unwrap().hz
        || settings.max_peaks == 0
        || !settings.min_peak_height.is_finite()
        || settings.min_peak_height < 0.0
        || !settings.peak_threshold.is_finite()
        || settings.peak_threshold <= 0.0
        || !["fixed", "knee"].contains(&settings.aperiodic_mode.as_str())
    {
        return Err(
            "Invalid specparam settings or fit range outside the computed spectrum.".into(),
        );
    }
    let selected: Vec<_> = spectrum
        .iter()
        .filter(|f| f.hz >= settings.fit_range[0] && f.hz <= settings.fit_range[1])
        .collect();
    if selected.len() < 4 {
        return Err("Specparam requires at least four spectral bins.".into());
    }
    let frequencies: Vec<f64> = selected.iter().map(|f| f.hz).collect();
    let power: Vec<f64> = selected
        .iter()
        .map(|f| f.power.iter().sum::<f64>() / f.power.len() as f64)
        .collect();
    if power.iter().any(|x| !x.is_finite() || *x <= 0.0) {
        return Err("Specparam requires strictly positive spectral power.".into());
    }
    let payload = serde_json::to_vec(
        &serde_json::json!({"frequencies":frequencies,"power":power,"settings":settings}),
    )
    .map_err(|e| e.to_string())?;
    let mut child = Command::new(&settings.python)
        .args(["-c", include_str!("specparam_adapter.py")])
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()
        .map_err(|e| {
            format!(
                "Cannot start specparam interpreter '{}': {e}",
                settings.python
            )
        })?;
    if let Err(e) = child.stdin.take().unwrap().write_all(&payload) {
        let _ = child.kill();
        let _ = child.wait();
        return Err(format!("Cannot send spectrum to specparam: {e}"));
    }
    let result = child.wait_with_output().map_err(|e| e.to_string())?;
    if !result.status.success() {
        return Err(format!("Specparam failed: {}. Install engine/requirements-coherence.txt in the selected interpreter.",String::from_utf8_lossy(&result.stderr).trim()));
    }
    serde_json::from_slice(&result.stdout).map_err(|e| format!("Invalid specparam response: {e}"))
}
