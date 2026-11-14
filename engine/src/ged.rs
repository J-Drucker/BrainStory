use nalgebra::{DMatrix, SymmetricEigen};
use serde::Serialize;

const EIGENVALUE_FLOOR_RATIO: f64 = 1.0e-10;

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct GedResult {
    pub filters: Vec<Vec<f64>>,
    pub component_maps: Vec<Vec<f64>>,
    pub eigenvalues: Vec<f64>,
    pub signal_sample_count: usize,
    pub reference_sample_count: usize,
    pub numerical_rank: usize,
    pub regularization: f64,
}

pub fn generalized_eigendecomposition(
    signal_channels: &[Vec<f64>],
    reference_channels: &[Vec<f64>],
    component_count: usize,
    regularization: f64,
) -> Result<GedResult, String> {
    let channel_count = signal_channels.len();
    if channel_count < 2 || reference_channels.len() != channel_count {
        return Err(
            "GED requires matching signal and reference data with at least two channels.".into(),
        );
    }
    if !regularization.is_finite() || !(0.0..=1.0).contains(&regularization) {
        return Err("GED regularization must be between 0 and 1.".into());
    }
    let signal_sample_count = rectangular_sample_count(signal_channels, "signal")?;
    let reference_sample_count = rectangular_sample_count(reference_channels, "reference")?;
    if signal_sample_count <= channel_count || reference_sample_count <= channel_count {
        return Err("GED requires more samples than channels in both contrast groups.".into());
    }

    let signal_covariance = covariance(signal_channels, signal_sample_count)?;
    let reference_covariance = covariance(reference_channels, reference_sample_count)?;
    let mean_reference_eigenvalue = reference_covariance.trace() / channel_count as f64;
    if !mean_reference_eigenvalue.is_finite() || mean_reference_eigenvalue <= 0.0 {
        return Err("GED reference covariance has no usable variance.".into());
    }
    let regularized_reference = reference_covariance.scale(1.0 - regularization)
        + DMatrix::identity(channel_count, channel_count)
            .scale(regularization * mean_reference_eigenvalue);

    let reference_eigen = SymmetricEigen::new(regularized_reference);
    let largest_reference_eigenvalue = reference_eigen
        .eigenvalues
        .iter()
        .copied()
        .fold(f64::NEG_INFINITY, f64::max);
    if !largest_reference_eigenvalue.is_finite() || largest_reference_eigenvalue <= 0.0 {
        return Err("GED reference covariance is not positive definite.".into());
    }
    let floor = (largest_reference_eigenvalue * EIGENVALUE_FLOOR_RATIO).max(f64::MIN_POSITIVE);
    let numerical_rank = reference_eigen
        .eigenvalues
        .iter()
        .filter(|value| value.is_finite() && **value > floor)
        .count();
    if numerical_rank == 0 {
        return Err("GED reference covariance has zero numerical rank.".into());
    }
    let inverse_roots = reference_eigen.eigenvalues.map(|value| {
        if value.is_finite() && value > floor {
            1.0 / value.sqrt()
        } else {
            0.0
        }
    });
    let whitening = &reference_eigen.eigenvectors
        * DMatrix::from_diagonal(&inverse_roots)
        * reference_eigen.eigenvectors.transpose();
    let whitened_signal = whitening.transpose() * &signal_covariance * &whitening;
    let signal_eigen = SymmetricEigen::new(whitened_signal);
    let mut order: Vec<usize> = (0..channel_count).collect();
    order.sort_by(|left, right| {
        signal_eigen.eigenvalues[*right].total_cmp(&signal_eigen.eigenvalues[*left])
    });
    let requested = if component_count == 0 {
        numerical_rank
    } else {
        component_count
    };
    let output_count = requested.min(numerical_rank).min(channel_count);
    if output_count == 0 {
        return Err("GED must retain at least one component.".into());
    }

    let mut filters = Vec::with_capacity(output_count);
    let mut component_maps = Vec::with_capacity(output_count);
    let mut eigenvalues = Vec::with_capacity(output_count);
    for eigen_index in order.into_iter().take(output_count) {
        let mut filter = &whitening * signal_eigen.eigenvectors.column(eigen_index);
        let norm = filter.norm();
        if !norm.is_finite() || norm <= f64::EPSILON {
            return Err("GED produced an invalid spatial filter.".into());
        }
        filter /= norm;
        let largest_weight_index = filter
            .iter()
            .enumerate()
            .max_by(|(_, left), (_, right)| left.abs().total_cmp(&right.abs()))
            .map(|(index, _)| index)
            .unwrap_or(0);
        if filter[largest_weight_index] < 0.0 {
            filter *= -1.0;
        }
        let map = &signal_covariance * &filter;
        filters.push(filter.iter().copied().collect());
        component_maps.push(map.iter().copied().collect());
        eigenvalues.push(signal_eigen.eigenvalues[eigen_index]);
    }

    Ok(GedResult {
        filters,
        component_maps,
        eigenvalues,
        signal_sample_count,
        reference_sample_count,
        numerical_rank,
        regularization,
    })
}

fn rectangular_sample_count(channels: &[Vec<f64>], name: &str) -> Result<usize, String> {
    let sample_count = channels.first().map_or(0, Vec::len);
    if sample_count == 0 || channels.iter().any(|channel| channel.len() != sample_count) {
        return Err(format!(
            "GED {name} channels must be nonempty and equal length."
        ));
    }
    if channels.iter().flatten().any(|value| !value.is_finite()) {
        return Err(format!("GED {name} data contains a non-finite value."));
    }
    Ok(sample_count)
}

fn covariance(channels: &[Vec<f64>], sample_count: usize) -> Result<DMatrix<f64>, String> {
    let channel_count = channels.len();
    let mut centered = DMatrix::zeros(channel_count, sample_count);
    for (channel_index, channel) in channels.iter().enumerate() {
        let mean = channel.iter().sum::<f64>() / sample_count as f64;
        for (sample_index, value) in channel.iter().enumerate() {
            centered[(channel_index, sample_index)] = value - mean;
        }
    }
    let covariance = (&centered * centered.transpose()) / (sample_count - 1) as f64;
    if covariance.iter().any(|value| !value.is_finite()) {
        return Err("GED covariance calculation produced a non-finite value.".into());
    }
    Ok(covariance)
}

#[cfg(test)]
mod tests {
    use super::generalized_eigendecomposition;

    #[test]
    fn ranks_the_signal_enhanced_channel_first() {
        let sample_count = 512;
        let signal = vec![
            (0..sample_count)
                .map(|index| (index as f64 * 0.11).sin() * 4.0)
                .collect(),
            (0..sample_count)
                .map(|index| (index as f64 * 0.17).sin())
                .collect(),
        ];
        let reference = vec![
            (0..sample_count)
                .map(|index| (index as f64 * 0.11).sin())
                .collect(),
            (0..sample_count)
                .map(|index| (index as f64 * 0.17).sin())
                .collect(),
        ];

        let result = generalized_eigendecomposition(&signal, &reference, 2, 0.01).unwrap();

        assert_eq!(result.filters.len(), 2);
        assert!(result.eigenvalues[0] > result.eigenvalues[1]);
        assert!(result.filters[0][0].abs() > result.filters[0][1].abs());
    }

    #[test]
    fn regularization_handles_a_rank_deficient_reference() {
        let signal = vec![vec![1.0, 2.0, 3.0, 4.0], vec![4.0, 2.0, 1.0, 3.0]];
        let reference = vec![vec![1.0, 2.0, 3.0, 4.0], vec![2.0, 4.0, 6.0, 8.0]];

        let result = generalized_eigendecomposition(&signal, &reference, 1, 0.01).unwrap();

        assert_eq!(result.filters.len(), 1);
        assert!(result.eigenvalues[0].is_finite());
    }

    #[test]
    fn changing_voltage_units_preserves_rank_and_contrast() {
        let signal = vec![vec![1.0, 2.0, 3.0, 4.0], vec![4.0, 2.0, 1.0, 3.0]];
        let reference = vec![vec![1.0, 3.0, 2.0, 4.0], vec![2.0, 1.0, 4.0, 3.0]];
        let original = generalized_eigendecomposition(&signal, &reference, 0, 0.01).unwrap();
        let scaled = |channels: &[Vec<f64>]| {
            channels
                .iter()
                .map(|row| row.iter().map(|value| value * 1e-9).collect())
                .collect::<Vec<Vec<f64>>>()
        };
        let converted =
            generalized_eigendecomposition(&scaled(&signal), &scaled(&reference), 0, 0.01).unwrap();
        assert_eq!(original.numerical_rank, converted.numerical_rank);
        for (a, b) in original.eigenvalues.iter().zip(&converted.eigenvalues) {
            assert!((a - b).abs() < 1e-9);
        }
    }
}
