use std::f64::consts::PI;

/// Leading DPSS vectors from the symmetric tridiagonal commuting operator.
/// Sturm bisection and inverse iteration avoid a dense sample_count² matrix.
pub fn tapers(n: usize, nw: f64, k: usize) -> Vec<Vec<f64>> {
    let cosine = (2.0 * PI * nw / n as f64).cos();
    let d: Vec<f64> = (0..n)
        .map(|i| ((n as f64 - 1.0 - 2.0 * i as f64) / 2.0).powi(2) * cosine)
        .collect();
    let e: Vec<f64> = (1..n).map(|i| (i * (n - i)) as f64 / 2.0).collect();
    let bound = (n * n) as f64;
    let tiny = 1e-18;
    let mut out: Vec<Vec<f64>> = Vec::new();
    for mode in 0..k {
        let (mut lo, mut hi) = (-bound, bound);
        for _ in 0..80 {
            let x = (lo + hi) / 2.0;
            let mut p = d[0] - x;
            let mut count = usize::from(p < 0.0);
            for i in 1..n {
                if p.abs() < tiny {
                    p = -tiny;
                }
                p = d[i] - x - e[i - 1] * e[i - 1] / p;
                count += usize::from(p < 0.0);
            }
            if count <= n - 1 - mode {
                lo = x;
            } else {
                hi = x;
            }
        }
        let lambda = (lo + hi) / 2.0 + 1e-9;
        let mut v: Vec<f64> = (0..n)
            .map(|i| ((i + 1) * (mode + 1)) as f64)
            .map(f64::sin)
            .collect();
        for _ in 0..8 {
            let mut a = d.iter().map(|x| x - lambda).collect::<Vec<_>>();
            for i in 1..n {
                if a[i - 1].abs() < tiny {
                    a[i - 1] = tiny;
                }
                let factor = e[i - 1] / a[i - 1];
                a[i] -= factor * e[i - 1];
                v[i] -= factor * v[i - 1];
            }
            if a[n - 1].abs() < tiny {
                a[n - 1] = tiny;
            }
            v[n - 1] /= a[n - 1];
            for i in (0..n - 1).rev() {
                v[i] = (v[i] - e[i] * v[i + 1]) / a[i];
            }
            for prior in &out {
                let dot: f64 = v.iter().zip(prior).map(|(x, y)| x * y).sum();
                for (x, y) in v.iter_mut().zip(prior) {
                    *x -= dot * y;
                }
            }
            let norm = v.iter().map(|x| x * x).sum::<f64>().sqrt();
            for x in &mut v {
                *x /= norm;
            }
        }
        out.push(v);
    }
    out
}
