import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../model/data_artifacts.dart';
import '../model/dataset.dart';
import 'bandpass_node.dart';
import 'node_type.dart';

abstract class _MultimodalPlaceholderNodeType extends NodeType {
  String get placeholderDescription;

  @override
  NodeCategory get category => NodeCategory.multimodal;

  @override
  Widget buildBody(
    Map<String, dynamic> params, {
    required Map<String, Dataset> datasets,
    required void Function(void Function()) setState,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(placeholderDescription),
        const SizedBox(height: 12),
        const Text(
          'Placeholder only for now. This node establishes the workflow location and parameter surface without implementing the backend yet.',
          style: TextStyle(color: Colors.black54),
        ),
      ],
    );
  }
}

class DetectPeaksNodeType extends NodeType {
  @override
  String get title => 'Detect R Peaks';

  @override
  NodeCategory get category => NodeCategory.multimodal;

  @override
  String get subcategory => 'Electrocardiography (EKG)';

  @override
  Map<String, dynamic> get defaultParams => <String, dynamic>{
    'signalSource': '',
  };

  @override
  List<PortSpec> get inputs => const <PortSpec>[
    PortSpec(name: 'signal', type: PortType.signal),
  ];

  @override
  List<PortSpec> get outputs => const <PortSpec>[
    PortSpec(name: 'signal', type: PortType.signal),
    PortSpec(name: 'markers', type: PortType.markers),
  ];

  @override
  Widget buildBody(
    Map<String, dynamic> params, {
    required Map<String, Dataset> datasets,
    required void Function(void Function()) setState,
  }) {
    final labels = {
      for (final dataset in datasets.values)
        ...?dataset.timeSeries?.channelLabels,
      if ((params['signalSource'] as String? ?? '').isNotEmpty)
        params['signalSource'] as String,
    }.toList()..sort();
    return NodeParamDropdownField<String>(
      params: params,
      paramKey: 'signalSource',
      labelText: 'EKG channel',
      options: [
        const NodeDropdownOption(value: '', label: 'Auto (ECG / EKG label)'),
        for (final label in labels)
          NodeDropdownOption(value: label, label: label),
      ],
    );
  }

  @override
  Future<void> run(Dataset dataset, Map<String, dynamic> params) async {
    final series = dataset.timeSeries;
    if (series == null) throw StateError('Connect an imported EKG recording.');
    final requested = (params['signalSource'] ?? '').toString();
    final automatic =
        requested.isEmpty ||
        requested == 'ekg' && !series.channelLabels.contains(requested);
    final channels = [
      for (
        int i = 0;
        i < math.min(series.channelCount, series.channelLabels.length);
        i++
      )
        if (automatic
            ? RegExp(
                r'(^|[^a-z])(ekg|ecg)(?![a-z])',
                caseSensitive: false,
              ).hasMatch(series.channelLabels[i])
            : series.channelLabels[i] == requested)
          i,
    ];
    if (channels.length != 1) {
      throw StateError('Select one EKG channel for ${dataset.label}.');
    }
    final label = series.channelLabels[channels.single];
    final rate = series.sampleRate;
    final peaks = await compute(_detectRPeaks, (
      series.channels[channels.single],
      rate,
    ));
    if (peaks.isEmpty) {
      throw StateError(
        'No QRS peaks found on $label. Check the channel and signal quality.',
      );
    }
    final markers = [
      ...series.markers.where(
        (marker) =>
            marker.attributes['brainstory.detector'] != 'ekgRPeak' ||
            marker.attributes['channel'] != label,
      ),
      for (final peak in peaks)
        TimeMarker(
          onsetMicros: (peak.sample * 1000000 / rate).round(),
          label: peak.accepted ? 'QRS anchor' : 'QRS review',
          attributes: {
            'brainstory.detector': 'ekgRPeak',
            'channel': label,
            'sampleIndex': peak.sample,
            'templateCorrelation': peak.correlation,
          },
        ),
    ]..sort((a, b) => a.onsetMicros.compareTo(b.onsetMicros));
    dataset.timeSeries = series.copyWith(markers: markers);
  }
}

typedef QrsMatch = ({int sample, double correlation, bool accepted});

List<QrsMatch> _detectRPeaks((List<double>, double) input) => alignQrsAnchors(
  input.$1,
  input.$2,
  _detectQrsCandidates(input.$1, input.$2),
);

List<int> detectRPeakSamples(List<double> signal, double rate) =>
    _detectRPeaks((signal, rate))
        .where((match) => match.accepted)
        .map((match) => match.sample)
        .toList(growable: false);

/// Find coarse beat locations; their local extrema are not final anchors.
List<int> _detectQrsCandidates(List<double> signal, double rate) {
  if (!rate.isFinite || rate < 50) {
    throw ArgumentError('R-peak detection requires at least 50 Hz.');
  }
  if (signal.length < rate || signal.any((sample) => !sample.isFinite)) {
    throw ArgumentError(
      'R-peak detection needs at least one second of finite EKG samples.',
    );
  }
  final filtered = applyBandpassFilter(
    signal,
    sampleRate: rate,
    lowCutHz: 5,
    highCutHz: 20,
    steepness: .5,
  );
  final energy = Float64List(signal.length);
  final half = math.max(1, (rate * .06).round());
  double sum = 0;
  for (int i = 1; i < signal.length; i++) {
    final slope = filtered[i] - filtered[i - 1];
    energy[i] = slope * slope;
  }
  final envelope = Float64List(signal.length);
  for (int i = 0; i < signal.length; i++) {
    sum += energy[i];
    if (i > 2 * half) sum -= energy[i - 2 * half - 1];
    if (i >= half) envelope[i - half] = math.max(0, sum);
  }
  final warmup = envelope.sublist(
    0,
    math.min(envelope.length, (rate * 4).round()),
  )..sort();
  double noise = warmup[warmup.length ~/ 2];
  double beat = warmup[(warmup.length * .95).floor()];
  final refractory = (rate * .25).round();
  final refinement = (rate * .075).round();
  final peaks = <int>[];
  for (int i = half; i < signal.length - half - 1; i++) {
    final level = envelope[i];
    if (level <= envelope[i - 1] || level < envelope[i + 1]) continue;
    if (level <= noise + .25 * math.max(0, beat - noise)) {
      noise += .125 * (level - noise);
      continue;
    }
    final start = math.max(0, i - refinement);
    final stop = math.min(signal.length - 1, i + refinement);
    int peak = start;
    double best = -1;
    for (int j = start; j <= stop; j++) {
      final baseline =
          signal[start] +
          (signal[stop] - signal[start]) * (j - start) / (stop - start);
      final magnitude = (signal[j] - baseline).abs();
      if (magnitude > best) {
        best = magnitude;
        peak = j;
      }
    }
    if (peaks.isNotEmpty && peak - peaks.last < refractory) continue;
    peaks.add(peak);
    beat += .125 * (level - beat);
  }
  return peaks;
}

/// Transfers one representative beat's anchor using signed correlation.
List<QrsMatch> alignQrsAnchors(
  List<double> signal,
  double rate,
  List<int> candidates,
) {
  final radius = math.max(2, (rate * .075).round());
  final search = math.max(1, (rate * .065).round());
  const minimumCorrelation = .8;
  bool fits(int center) =>
      center - radius >= 0 && center + radius < signal.length;
  List<double> shapeAt(int center) {
    final start = signal[center - radius];
    final end = signal[center + radius];
    return List.generate(
      2 * radius + 1,
      (i) =>
          signal[center - radius + i] -
          (start + (end - start) * i / (2 * radius)),
    );
  }

  (int, double) align(List<double> shape, int candidate) {
    final templateEnergy = shape.fold(0.0, (sum, value) => sum + value * value);
    int bestSample = candidate;
    double bestScore = 0;
    for (int shift = -search; shift <= search; shift++) {
      final center = candidate + shift;
      if (!fits(center)) continue;
      final start = signal[center - radius];
      final step = (signal[center + radius] - start) / (2 * radius);
      double dot = 0, energy = 0;
      for (int i = 0; i < shape.length; i++) {
        final value = signal[center - radius + i] - (start + step * i);
        dot += shape[i] * value;
        energy += value * value;
      }
      if (energy == 0 || templateEnergy == 0) continue;
      final score = dot / math.sqrt(energy * templateEnergy);
      if (score > bestScore ||
          (score == bestScore &&
              shift.abs() < (bestSample - candidate).abs())) {
        bestScore = score;
        bestSample = center;
      }
    }
    return (bestSample, bestScore.clamp(0.0, 1.0));
  }

  // Pick a representative beat with broad agreement, not the largest spike.
  final eligible = candidates.where(fits).toList(growable: false);
  final count = math.min(12, eligible.length);
  final seeds = [
    for (int i = 0; i < count; i++)
      eligible[count == 1 ? 0 : i * (eligible.length - 1) ~/ (count - 1)],
  ];
  List<double>? template;
  double bestSupport = -1;
  for (final seed in seeds) {
    final shape = shapeAt(seed);
    double support = 0;
    for (final other in seeds) {
      if (other == seed) continue;
      final (_, score) = align(shape, other);
      if (score >= minimumCorrelation) support += score;
    }
    if (support > bestSupport) {
      bestSupport = support;
      template = shape;
    }
  }
  final matches = <QrsMatch>[];
  for (final candidate in candidates) {
    final (sample, score) = template == null
        ? (candidate, 0.0)
        : align(template, candidate);
    final accepted = score >= minimumCorrelation;
    matches.add((
      sample: accepted ? sample : candidate,
      correlation: score,
      accepted: accepted,
    ));
  }
  return matches;
}

class InterbeatIntervalNodeType extends _MultimodalPlaceholderNodeType {
  @override
  String get title => 'Interbeat-interval (IBI)';

  @override
  String get subcategory => 'Electrocardiography (EKG)';

  @override
  Map<String, dynamic> get defaultParams => <String, dynamic>{
    'units': 'milliseconds',
  };

  @override
  List<PortSpec> get inputs => const <PortSpec>[
    PortSpec(name: 'markers', type: PortType.markers),
  ];

  @override
  List<PortSpec> get outputs => const <PortSpec>[
    PortSpec(name: 'table', type: PortType.metadata),
  ];

  @override
  String get placeholderDescription =>
      'Placeholder for converting detected EKG peaks into an interbeat-interval series.';

  @override
  Future<void> run(Dataset dataset, Map<String, dynamic> params) async {
    dataset.ram['multimodal.ekg.ibi.params'] = <String, dynamic>{
      'units': params['units'] ?? 'milliseconds',
      'implemented': false,
    };
  }
}

class HeartRateVariabilityNodeType extends _MultimodalPlaceholderNodeType {
  @override
  String get title => 'Heart rate variability (HRV)';

  @override
  String get subcategory => 'Electrocardiography (EKG)';

  @override
  Map<String, dynamic> get defaultParams => <String, dynamic>{
    'domain': 'time_domain',
  };

  @override
  List<PortSpec> get inputs => const <PortSpec>[
    PortSpec(name: 'table', type: PortType.metadata),
  ];

  @override
  List<PortSpec> get outputs => const <PortSpec>[
    PortSpec(name: 'table', type: PortType.metadata),
  ];

  @override
  String get placeholderDescription =>
      'Placeholder for heart-rate-variability features derived from interbeat intervals.';

  @override
  Future<void> run(Dataset dataset, Map<String, dynamic> params) async {
    dataset.ram['multimodal.ekg.hrv.params'] = <String, dynamic>{
      'domain': params['domain'] ?? 'time_domain',
      'implemented': false,
    };
  }
}
