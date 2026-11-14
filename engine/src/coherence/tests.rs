use super::*;
use std::f64::consts::PI;

fn recording() -> Recording {
    let signal: Vec<f64> = (0..1536)
        .map(|i| (2.0 * PI * 10.0 * i as f64 / 128.0).sin())
        .collect();
    Recording {
        channel_labels: vec!["C3".into(), "C4".into()],
        channels: vec![signal.clone(), signal.iter().map(|x| 2.0 * x).collect()],
        sample_rate: 128.0,
        coordinates: None,
    }
}
fn config() -> CoherenceConfig {
    CoherenceConfig {
        channel_labels: Some(vec!["C3".into(), "C4".into()]),
        reference: Reference::None,
        ..Default::default()
    }
}
#[test]
fn shared_oscillation_is_rank_one_with_correct_coherent_power() {
    let result = analyze(&recording(), &config()).unwrap();
    let f = &result.frequencies[result.selected_frequency_index];
    assert_eq!(f.hz, 10.0);
    assert!((f.global_coherence.unwrap() - 1.0).abs() < 1e-10);
    assert!((f.coherence[1].unwrap() - 1.0).abs() < 1e-10);
    assert!((f.coherent_power[1] / f.coherent_power[0] - 4.0).abs() < 1e-8);
    assert!(compare(&result, &result, false).unwrap().radians < 1e-7);
}
#[test]
fn dpss_are_orthonormal_and_match_reference_values() {
    let tapers = dpss::tapers(64, 3.0, 5);
    for i in 0..5 {
        for j in 0..5 {
            let dot: f64 = tapers[i].iter().zip(&tapers[j]).map(|(a, b)| a * b).sum();
            assert!((dot - f64::from(i == j)).abs() < 1e-10);
        }
    }
    // Independently generated SciPy values are checked by the reference script.
    assert!(tapers[0].iter().all(|v| v.is_finite()));
}
#[test]
fn filtering_is_zero_phase_and_suppresses_out_of_band_signal() {
    let fs = 256.0;
    let input: Vec<f64> = (0..4096)
        .map(|i| (2.0 * PI * 10.0 * i as f64 / fs).sin() + (2.0 * PI * 90.0 * i as f64 / fs).sin())
        .collect();
    let output = filter::bandpass(&input, fs, 1.0, 50.0, 3);
    let project = |hz: f64, cos: bool| {
        output
            .iter()
            .enumerate()
            .skip(512)
            .take(3072)
            .map(|(i, x)| {
                let angle = 2.0 * PI * hz * i as f64 / fs;
                x * if cos { angle.cos() } else { angle.sin() }
            })
            .sum::<f64>()
    };
    assert!(project(10.0, true).abs() < project(10.0, false).abs() * 1e-4);
    assert!(project(90.0, false).abs() < project(10.0, false).abs() * 0.01);
}
#[test]
fn clean_windows_and_bad_parameters_are_checked() {
    let mut c = config();
    c.clean_windows = Some(vec![0, 2]);
    assert_eq!(
        analyze(&recording(), &c).unwrap().window_indices,
        vec![0, 2]
    );
    c.clean_windows = Some(vec![0, 0]);
    assert!(analyze(&recording(), &c).is_err());
    c.clean_windows = None;
    c.taper_count = 6;
    assert!(analyze(&recording(), &c).is_err());
    assert!(analyze(&recording(), &CoherenceConfig::default()).is_err());
}
#[test]
fn phase_rotation_does_not_change_subspace_distance() {
    let result = analyze(&recording(), &config()).unwrap();
    let mut rotated = result.clone();
    for z in rotated.frequencies[rotated.selected_frequency_index]
        .leading_mode
        .as_mut()
        .unwrap()
    {
        *z = [-z[1], z[0]];
    }
    assert!(compare(&result, &rotated, false).unwrap().radians < 1e-7);
    rotated.frequencies[rotated.selected_frequency_index].hz = 11.0;
    assert!(compare(&result, &rotated, false).is_err());
    assert!(compare(&result, &rotated, true).is_ok());
}
#[test]
fn paper_defaults_run_on_template_montage_and_report_geometry() {
    let r = recording();
    let full = Recording {
        channel_labels: PAPER_CHANNELS.iter().map(|s| s.to_string()).collect(),
        channels: (0..19)
            .map(|i| r.channels[0].iter().map(|x| x * (i + 1) as f64).collect())
            .collect(),
        ..r
    };
    let result = analyze(&full, &CoherenceConfig::default()).unwrap();
    assert_eq!(result.frequencies.len(), 151);
    assert_eq!(result.window_samples, 384);
    assert!(result.warnings.iter().any(|s| s.contains("template")));
}
#[test]
fn no_peak_is_an_error_not_a_silent_ten_hz_fallback() {
    let fit = SpecparamFit {
        version: "2.0.0rc7".into(),
        settings: Default::default(),
        peaks: vec![],
        aperiodic_parameters: vec![1.0, 1.0],
        frequencies: vec![],
        aperiodic_log10_power: vec![],
        residual_log10_power: vec![],
    };
    assert!(fit.select_peak([8.0, 13.0]).is_err());
}

#[test]
fn matches_independent_scipy_filter_dpss_and_complex_spectral_reference() {
    let fixture: serde_json::Value =
        serde_json::from_str(include_str!("../../tests/fixtures/coherence_scipy.json")).unwrap();
    let recording: Recording = serde_json::from_value(fixture["recording"].clone()).unwrap();
    let config: CoherenceConfig = serde_json::from_value(fixture["config"].clone()).unwrap();
    let result = analyze(&recording, &config).unwrap();
    let expected: Vec<f64> = serde_json::from_value(fixture["filterExpected"].clone()).unwrap();
    let filtered = filter::bandpass(&recording.channels[0], 128.0, 1.0, 50.0, 3);
    for (a, b) in filtered.iter().zip(expected) {
        assert!((a - b).abs() < 2e-10, "filter {a} vs {b}");
    }
    let tapers = dpss::tapers(384, 3.0, 5);
    for (i, taper) in tapers.iter().enumerate() {
        let expected: Vec<f64> = serde_json::from_value(fixture["tapers"][i].clone()).unwrap();
        let sign = if taper[0] * expected[0] < 0.0 {
            -1.0
        } else {
            1.0
        };
        for (a, b) in taper.iter().zip(expected) {
            assert!((a * sign - b).abs() < 2e-9, "DPSS mode {i}: {a} vs {b}");
        }
    }
    for expected in fixture["reference"].as_array().unwrap() {
        let i = expected["index"].as_u64().unwrap() as usize;
        let actual = &result.frequencies[i];
        let matrix: Vec<[f64; 2]> = serde_json::from_value(expected["matrix"].clone()).unwrap();
        for (a, b) in actual.cross_spectrum.iter().zip(matrix) {
            for j in 0..2 {
                assert!(
                    (a[j] - b[j]).abs() < 2e-9,
                    "cross spectrum bin {i}: {a:?} vs {b:?}"
                );
            }
        }
        let values: Vec<f64> = serde_json::from_value(expected["eigenvalues"].clone()).unwrap();
        for (a, b) in actual.eigenvalues.iter().zip(values) {
            assert!((a - b).abs() < 2e-9, "eigenvalue bin {i}: {a} vs {b}");
        }
        let power: Vec<f64> = serde_json::from_value(expected["coherentPower"].clone()).unwrap();
        for (a, b) in actual.coherent_power.iter().zip(power) {
            assert!((a - b).abs() < 2e-9, "coherent power bin {i}: {a} vs {b}");
        }
    }
}

#[test]
fn json_contract_preserves_defaults_and_rejects_unknown_parameters() {
    let request = serde_json::json!({"operation":"analyze","recording":recording(),"config":{"channelLabels":["C3","C4"],"reference":{"kind":"none"}}});
    let result = execute_json(&request.to_string()).unwrap();
    assert_eq!(result["config"]["filterOrder"], 3);
    assert_eq!(result["frequencies"][30]["hz"], 10.0);
    let bad =
        serde_json::json!({"operation":"analyze","recording":recording(),"config":{"typo":true}});
    assert!(execute_json(&bad.to_string()).is_err());
}

#[test]
fn native_api_reports_null_and_malformed_input() {
    use std::ffi::{CStr, CString};
    for request in [None, Some(CString::new("{}").unwrap())] {
        let ptr = crate::ffi::brainstory_coherence(
            request.as_ref().map_or(std::ptr::null(), |s| s.as_ptr()),
        );
        let result: serde_json::Value =
            serde_json::from_str(unsafe { CStr::from_ptr(ptr) }.to_str().unwrap()).unwrap();
        assert_eq!(result["ok"], false);
        crate::ant_cnt::brainstory_engine_free_string(ptr);
    }
}

#[test]
#[ignore = "requires an interpreter with engine/requirements-coherence.txt; set BRAINSTORY_TEST_PYTHON"]
fn real_specparam_selects_aperiodic_adjusted_peak_and_handles_no_peak() {
    let python = std::env::var("BRAINSTORY_TEST_PYTHON").unwrap_or_else(|_| "python3".into());
    // Construct a known power-law plus Gaussian in log10 power, independent of
    // spectral estimation, so raw 1/f power cannot determine the selected peak.
    let mut spectrum = Vec::new();
    for i in 1..=150 {
        let f = i as f64 / 3.0;
        let log_power = 2.0 - 1.5 * f.log10() + 0.8 * (-(f - 11.0).powi(2) / 2.0).exp();
        let power = 10.0_f64.powf(log_power);
        spectrum
            .push(decompose(DMatrix::from_diagonal_element(2, 2, C::new(power, 0.0)), f).unwrap());
    }
    let settings = SpecparamSettings {
        python,
        ..Default::default()
    };
    let fit = specparam::fit(&spectrum, &settings).unwrap();
    assert!((fit.select_peak([8.0, 13.0]).unwrap() - 11.0).abs() < 0.05);
    assert!((fit.aperiodic_parameters[1] - 1.5).abs() < 0.02);
    assert!(fit.select_peak([20.0, 25.0]).is_err());
    assert!(fit.residual_log10_power.iter().any(|x| *x > 0.7));
}

#[test]
fn spectral_modes_and_coherence_do_not_depend_on_amplitude_units() {
    let fixture: serde_json::Value =
        serde_json::from_str(include_str!("../../tests/fixtures/coherence_scipy.json")).unwrap();
    let mut recording: Recording = serde_json::from_value(fixture["recording"].clone()).unwrap();
    let config: CoherenceConfig = serde_json::from_value(fixture["config"].clone()).unwrap();
    let a = analyze(&recording, &config).unwrap();
    for c in &mut recording.channels {
        for x in c {
            *x *= 1e-6;
        }
    }
    let b = analyze(&recording, &config).unwrap();
    assert!(compare(&a, &b, false).unwrap().radians < 1e-7);
    let i = a.selected_frequency_index;
    assert!(
        (a.frequencies[i].global_coherence.unwrap() - b.frequencies[i].global_coherence.unwrap())
            .abs()
            < 1e-10
    );
}

#[test]
fn common_average_and_laplacian_remove_shared_reference_signal() {
    let mut r = recording();
    r.channels[1] = r.channels[0].clone();
    let mut c = config();
    c.reference = Reference::CommonAverage;
    assert!(analyze(&r, &c).unwrap_err().contains("No spectral power"));
    c.reference = Reference::Laplacian { radius: 0.9 };
    r.coordinates = Some(vec![[0.0, 0.0, 1.0], [0.2, 0.0, 1.0]]);
    assert!(analyze(&r, &c).unwrap_err().contains("No spectral power"));
    r.coordinates = Some(vec![[0.0, 0.0, 1.0], [0.0, 0.0, -1.0]]);
    assert!(analyze(&r, &c)
        .unwrap_err()
        .contains("No Laplacian neighbors"));
}

#[test]
fn per_window_coherence_is_distinct_from_recording_coherence() {
    let mut r = recording();
    for (i, x) in r.channels[1].iter_mut().enumerate() {
        if (i / 384) % 2 == 1 {
            *x *= -1.0;
        }
    }
    let mut c = config();
    c.detrend = false;
    let result = analyze(&r, &c).unwrap();
    let f = &result.frequencies[result.selected_frequency_index];
    assert!(f.coherence[1].unwrap() > 0.99);
    assert!(f.epoch_coherence[1].unwrap() < 0.05);
}
