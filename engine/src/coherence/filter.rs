use nalgebra::Complex;
use std::f64::consts::PI;

/// Butterworth lowpass prototype -> analog bandpass -> bilinear transform.
/// `order=3` gives six digital poles, matching butter(3, [low high]).
pub fn bandpass(input: &[f64], fs: f64, low: f64, high: f64, order: usize) -> Vec<f64> {
    let lo = (PI * low / fs).tan();
    let hi = (PI * high / fs).tan();
    let width = hi - lo;
    let center2 = lo * hi;
    let mut poles = Vec::new();
    for k in 0..order {
        let p = Complex::from_polar(1.0, PI * (2 * k + 1 + order) as f64 / (2 * order) as f64);
        let b = p * width;
        let root = (b * b - Complex::new(4.0 * center2, 0.0)).sqrt();
        for s in [(b + root) / 2.0, (b - root) / 2.0] {
            poles.push((Complex::new(1.0, 0.0) + s) / (Complex::new(1.0, 0.0) - s));
        }
    }
    let mut sections: Vec<[f64; 5]> = Vec::new();
    while !poles.is_empty() {
        let p = poles.remove(0);
        let j = poles
            .iter()
            .enumerate()
            .min_by(|(_, a), (_, b)| (**a - p.conj()).norm().total_cmp(&(**b - p.conj()).norm()))
            .unwrap()
            .0;
        let q = poles.remove(j);
        sections.push([1.0, 0.0, -1.0, -(p + q).re, (p * q).re]);
    }
    let omega = 2.0 * center2.sqrt().atan();
    let z = Complex::from_polar(1.0, -omega);
    for s in &mut sections {
        let gain = ((Complex::new(s[0], 0.0) + z * s[1] + z * z * s[2])
            / (Complex::new(1.0, 0.0) + z * s[3] + z * z * s[4]))
            .norm();
        for x in &mut s[..3] {
            *x /= gain;
        }
    }
    // MATLAB filtfilt's usual odd reflection length: 3 * (max(len(a),len(b))-1).
    let pad = (6 * order).min(input.len() - 1);
    let mut data = Vec::with_capacity(input.len() + 2 * pad);
    for i in (1..=pad).rev() {
        data.push(2.0 * input[0] - input[i]);
    }
    data.extend_from_slice(input);
    for i in 1..=pad {
        data.push(2.0 * input[input.len() - 1] - input[input.len() - 1 - i]);
    }
    for _ in 0..2 {
        for s in &sections {
            // Steady-state initial conditions for a constant endpoint.
            let x = data[0];
            let y = x * (s[0] + s[1] + s[2]) / (1.0 + s[3] + s[4]);
            let mut z1 = y - s[0] * x;
            let mut z2 = s[2] * x - s[4] * y;
            for v in &mut data {
                let x = *v;
                *v = s[0] * x + z1;
                z1 = s[1] * x - s[3] * *v + z2;
                z2 = s[2] * x - s[4] * *v;
            }
        }
        data.reverse();
    }
    data[pad..pad + input.len()].to_vec()
}
