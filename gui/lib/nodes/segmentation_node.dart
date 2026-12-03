import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../model/data_artifacts.dart';
import '../model/dataset.dart';
import 'node_type.dart';

class SegmentationNodeType extends NodeType {
  @override
  bool get supportsIncrementalStaleRecompute => true;

  @override
  String get title => 'Segmentation';

  @override
  NodeCategory get category => NodeCategory.markerFunctions;

  @override
  Map<String, dynamic> get defaultParams => <String, dynamic>{
    'mode': 'events',
    'includedMarkers': <String, dynamic>{},
    'considerBadMarkers': <String, dynamic>{},
    'eventWindowStartMs': -200.0,
    'eventWindowStopMs': 800.0,
    'eventApplyBaseline': true,
    'eventBaselineConfigured': false,
    'eventBaselineStartMs': -200.0,
    'eventBaselineStopMs': 0.0,
    'blockConcatenate': false,
    'blockInvert': false,
    'equalWindowWidthMs': 1000.0,
    'equalWindowOverlapPercent': 0.0,
    'windowMarkerName': 'FFT Window',
  };

  @override
  List<PortSpec> get inputs => const <PortSpec>[
    PortSpec(name: 'signal', type: PortType.signal),
    PortSpec(name: 'markers', type: PortType.markers),
    PortSpec(name: 'segments', type: PortType.metadata),
  ];

  @override
  List<PortSpec> get outputs => const <PortSpec>[
    PortSpec(name: 'segments', type: PortType.metadata),
  ];

  @override
  Widget buildBody(
    Map<String, dynamic> params, {
    required Map<String, Dataset> datasets,
    required void Function(void Function()) setState,
  }) {
    params.putIfAbsent('mode', () => 'events');
    params.putIfAbsent('includedMarkers', () => <String, dynamic>{});
    params.putIfAbsent('considerBadMarkers', () => <String, dynamic>{});
    params.putIfAbsent('eventWindowStartMs', () => -200.0);
    params.putIfAbsent('eventWindowStopMs', () => 800.0);
    params.putIfAbsent('eventApplyBaseline', () => true);
    params.putIfAbsent('eventBaselineConfigured', () => false);
    params.putIfAbsent('eventBaselineStartMs', () => -200.0);
    params.putIfAbsent('eventBaselineStopMs', () => 0.0);
    params.putIfAbsent('blockConcatenate', () => false);
    params.putIfAbsent('blockInvert', () => false);
    params.putIfAbsent('equalWindowWidthMs', () => 1000.0);
    params.putIfAbsent('equalWindowOverlapPercent', () => 0.0);
    params.putIfAbsent('windowMarkerName', () => 'FFT Window');

    final List<Dataset> datasetList = datasets.values.toList()
      ..sort((Dataset a, Dataset b) => a.label.compareTo(b.label));
    final List<dynamic> selectedIds =
        params['selectedDatasetIds'] as List<dynamic>? ?? <dynamic>[];
    final Dataset? activeDataset = _resolveActiveDataset(
      datasetList,
      selectedIds,
    );
    final TimeSeriesData? timeSeries = activeDataset?.timeSeries;
    final List<TimeMarker> markers =
        timeSeries?.markers ?? const <TimeMarker>[];

    return SizedBox(
      width: 760,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Expanded(
            child: RadioGroup<String>(
              groupValue: params['mode']?.toString() ?? 'events',
              onChanged: (String? value) {
                if (value != null) {
                  setState(() {
                    params['mode'] = value;
                  });
                }
              },
              child: Column(
                children: <Widget>[
                  _SegmentationModeSection(
                    value: 'events',
                    title: 'Events',
                    description: 'Create segments around marker events.',
                    options: _eventOptions(params: params, setState: setState),
                  ),
                  const Divider(height: 24),
                  _SegmentationModeSection(
                    value: 'blocks',
                    title: 'Blocks',
                    description: 'Create segments from included marker spans.',
                    options: _blockOptions(params: params, setState: setState),
                  ),
                  const Divider(height: 24),
                  _SegmentationModeSection(
                    value: 'equal_windows',
                    title: 'Equal Windows',
                    description:
                        'Split the recording, or each parent segment, into uniform windows.',
                    options: _equalWindowOptions(
                      params: params,
                      setState: setState,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              children: <Widget>[
                _RightPanelSection(
                  title: activeDataset == null
                      ? 'Marker Overview'
                      : 'Marker Overview: ${activeDataset.label}',
                  child: _MarkerOverview(
                    dataset: activeDataset,
                    markers: markers,
                  ),
                ),
                const SizedBox(height: 14),
                _RightPanelSection(
                  title: 'Include / Exclude Markers',
                  height: 320,
                  child: _MarkerSelectionPanel(
                    dataset: activeDataset,
                    markers: markers,
                    includedMarkers: Map<String, dynamic>.from(
                      params['includedMarkers'] as Map? ?? <String, dynamic>{},
                    ),
                    considerBadMarkers: Map<String, dynamic>.from(
                      params['considerBadMarkers'] as Map? ??
                          <String, dynamic>{},
                    ),
                    onIncludedChanged: (Map<String, dynamic> nextMap) =>
                        setState(() {
                          params['includedMarkers'] = nextMap;
                        }),
                    onBadChanged: (Map<String, dynamic> nextMap) =>
                        setState(() {
                          params['considerBadMarkers'] = nextMap;
                        }),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Future<void> run(Dataset dataset, Map<String, dynamic> params) async {
    if (params['_hasSegmentInput'] == true) {
      if (dataset.segmentedTimeSeries == null) {
        throw StateError(
          'Run the connected parent segmentation before creating daughter segments.',
        );
      }
      await _runWithinParentSegments(dataset, params);
      return;
    }
    final TimeSeriesData? timeSeries = dataset.timeSeries;
    if (timeSeries == null || timeSeries.channels.isEmpty) {
      dataset.segmentedTimeSeries = null;
      dataset.ram['segmentation.config'] = Map<String, dynamic>.from(params);
      return;
    }

    final String mode = (params['mode'] ?? 'events').toString();
    final Map<String, dynamic> includedMarkers = Map<String, dynamic>.from(
      params['includedMarkers'] as Map? ?? <String, dynamic>{},
    );
    final Map<String, dynamic>? previousRunParams =
        _previousRunParamsForDataset(params, dataset.id);
    final List<SignalSegmentData> segments;

    switch (mode) {
      case 'equal_windows':
        final String windowMarkerName =
            params['windowMarkerName']?.toString().trim().isNotEmpty == true
            ? params['windowMarkerName'].toString().trim()
            : 'FFT Window';
        segments = _buildEventSegments(
          timeSeries: timeSeries,
          includedMarkers: <String, dynamic>{
            markerKeyForKindAndLabel(
              kind: MarkerType.window,
              label: windowMarkerName,
            ): true,
          },
          windowStartMs: 0.0,
          windowStopMs:
              (params['equalWindowWidthMs'] as num?)?.toDouble() ?? 1000.0,
        );
        break;
      case 'blocks':
        segments = _buildBlockSegments(
          timeSeries: timeSeries,
          includedMarkers: includedMarkers,
          concatenate: params['blockConcatenate'] as bool? ?? false,
          invert: params['blockInvert'] as bool? ?? false,
        );
        break;
      case 'events':
      default:
        final List<SignalSegmentData> eventSegments =
            _canReuseEventSegmentsForBaselineOnlyChange(
              params: params,
              previousRunParams: previousRunParams,
              existingSegmented: dataset.segmentedTimeSeries,
            )
            ? _reuseExistingEventSegments(dataset.segmentedTimeSeries!)
            : _buildEventSegments(
                timeSeries: timeSeries,
                includedMarkers: includedMarkers,
                windowStartMs:
                    (params['eventWindowStartMs'] as num?)?.toDouble() ??
                    -200.0,
                windowStopMs:
                    (params['eventWindowStopMs'] as num?)?.toDouble() ?? 800.0,
              );
        segments = params['eventApplyBaseline'] as bool? ?? true
            ? _baselineCorrectEventSegments(
                timeSeries: timeSeries,
                segments: eventSegments,
                baselineStartMs:
                    (params['eventBaselineStartMs'] as num?)?.toDouble() ??
                    -200.0,
                baselineStopMs:
                    (params['eventBaselineStopMs'] as num?)?.toDouble() ?? 0.0,
              )
            : eventSegments;
        break;
    }

    dataset.segmentedTimeSeries = SegmentedTimeSeriesData(
      segments: segments,
      sampleRate: timeSeries.sampleRate,
      channelLabels: timeSeries.channelLabels,
      source: timeSeries.source,
      sourceTimeSeries: timeSeries,
    );
    dataset.ram['segmentation.precomputedConditionAverages'] =
        _precomputeConditionAverages(segmented: dataset.segmentedTimeSeries!);
    dataset.ram['segmentation.config'] = Map<String, dynamic>.from(params);
  }

  Future<void> _runWithinParentSegments(
    Dataset dataset,
    Map<String, dynamic> params,
  ) async {
    final SegmentedTimeSeriesData parents = dataset.segmentedTimeSeries!;
    if (!parents.sampleRate.isFinite || parents.sampleRate <= 0) {
      throw StateError('Parent segments require a positive sample rate.');
    }
    final TimeSeriesData? source =
        dataset.timeSeries ?? parents.sourceTimeSeries;
    final List<SignalSegmentData> children = <SignalSegmentData>[];
    final bool equalWindows = params['mode'] == 'equal_windows';
    for (final SignalSegmentData parent in parents.segments) {
      final List<List<double>> samples = parents.channelSamplesForSegment(
        parent,
      );
      if (samples.isEmpty || samples.first.isEmpty) continue;
      final double fs = parents.sampleRate;
      final List<List<int>> spans = parent.sourceSampleSpans.isNotEmpty
          ? parent.sourceSampleSpans
          : <List<int>>[
              <int>[
                (parent.startSeconds * fs).round(),
                (parent.startSeconds * fs).round() + samples.first.length,
              ],
            ];
      final List<TimeMarker> markers = <TimeMarker>[];
      int offset = 0;
      for (final List<int> span in spans) {
        for (final TimeMarker marker
            in source?.markers ?? const <TimeMarker>[]) {
          final int onset = marker.onsetSamples(fs);
          final int stop = onset + marker.durationSamples(fs);
          if ((params['mode'] ?? 'events') == 'events') {
            final int startOffset =
                (((params['eventWindowStartMs'] as num?)?.toDouble() ?? -200) *
                        fs /
                        1000)
                    .round();
            final int stopOffset =
                (((params['eventWindowStopMs'] as num?)?.toDouble() ?? 800) *
                        fs /
                        1000)
                    .round();
            if (onset < span[0] ||
                onset >= span[1] ||
                onset + startOffset < span[0] ||
                onset + stopOffset > span[1]) {
              continue;
            }
            markers.add(
              marker.copyWith(
                onsetMicros: ((offset + onset - span[0]) / fs * 1000000)
                    .round(),
              ),
            );
            continue;
          }
          if (marker.durationMicros > 0) {
            final int startInSpan = math.max(span[0], onset);
            final int stopInSpan = math.min(span[1], stop);
            if (stopInSpan <= startInSpan) continue;
            markers.add(
              marker.copyWith(
                onsetMicros: ((offset + startInSpan - span[0]) / fs * 1000000)
                    .round(),
                durationMicros: ((stopInSpan - startInSpan) / fs * 1000000)
                    .round(),
              ),
            );
          } else if (onset >= span[0] && onset < span[1]) {
            markers.add(
              marker.copyWith(
                onsetMicros: ((offset + onset - span[0]) / fs * 1000000)
                    .round(),
              ),
            );
          }
        }
        offset += span[1] - span[0];
      }
      if (equalWindows) {
        final String windowLabel =
            params['windowMarkerName']?.toString().trim().isNotEmpty == true
            ? params['windowMarkerName'].toString().trim()
            : 'FFT Window';
        markers.removeWhere(
          (TimeMarker marker) =>
              marker.markerType == MarkerType.window &&
              marker.label == windowLabel,
        );
        final int width =
            (((params['equalWindowWidthMs'] as num?)?.toDouble() ?? 1000) *
                    fs /
                    1000)
                .round()
                .clamp(1, 1 << 30);
        final double overlap =
            ((params['equalWindowOverlapPercent'] as num?)?.toDouble() ?? 0)
                .clamp(0, 99.9);
        final int step = (width * (1 - overlap / 100)).round().clamp(1, width);
        for (
          int start = 0;
          start + width <= samples.first.length;
          start += step
        ) {
          markers.add(
            TimeMarker(
              onsetMicros: (start / fs * 1000000).round(),
              label: windowLabel,
              markerType: MarkerType.window,
            ),
          );
        }
      }
      final TimeSeriesData localSeries = TimeSeriesData(
        channelSamples: samples,
        sampleRate: fs,
        channelLabels: parents.channelLabels,
        channelCoordinates:
            source?.channelCoordinates ?? const <String, ChannelCoordinate>{},
        markers: markers,
        source: parents.source,
      );
      final Dataset local = Dataset(dataset.id)..timeSeries = localSeries;
      await run(local, <String, dynamic>{
        ...params,
        '_hasSegmentInput': false,
        '_lastRunParamsByDataset': <String, dynamic>{},
      });
      final SegmentedTimeSeriesData segmented = local.segmentedTimeSeries!;
      for (final SignalSegmentData child in segmented.segments) {
        final List<List<int>> localSpans = child.sourceSampleSpans.isNotEmpty
            ? child.sourceSampleSpans
            : <List<int>>[
                <int>[
                  (child.startSeconds * fs).round(),
                  (child.stopSeconds * fs).round(),
                ],
              ];
        final List<List<int>> mapped = <List<int>>[];
        for (final List<int> localSpan in localSpans) {
          int position = 0;
          for (final List<int> span in spans) {
            final int start = math.max(localSpan[0], position);
            final int stop = math.min(
              localSpan[1],
              position + span[1] - span[0],
            );
            if (stop > start) {
              mapped.add(<int>[
                span[0] + start - position,
                span[0] + stop - position,
              ]);
            }
            position += span[1] - span[0];
          }
        }
        if (mapped.isEmpty) continue;
        double? anchor;
        if (child.anchorTimeSeconds != null) {
          final int localAnchor = (child.anchorTimeSeconds! * fs).round();
          int position = 0;
          for (final List<int> span in spans) {
            if (localAnchor >= position &&
                localAnchor < position + span[1] - span[0]) {
              anchor = (span[0] + localAnchor - position) / fs;
              break;
            }
            position += span[1] - span[0];
          }
        }
        children.add(
          child.copyWith(
            channelSamples: segmented.channelSamplesForSegment(child),
            clearSourceWindow: true,
            sourceSampleSpans: mapped,
            startSeconds: mapped.first[0] / fs,
            stopSeconds: mapped.last[1] / fs,
            anchorTimeSeconds: anchor,
            label: equalWindows ? parent.label : child.label,
          ),
        );
      }
    }
    dataset.segmentedTimeSeries = SegmentedTimeSeriesData(
      segments: children,
      sampleRate: parents.sampleRate,
      channelLabels: parents.channelLabels,
      source: parents.source,
      sourceTimeSeries: source,
    );
    dataset.ram['segmentation.precomputedConditionAverages'] =
        _precomputeConditionAverages(segmented: dataset.segmentedTimeSeries!);
    dataset.ram['segmentation.config'] = Map<String, dynamic>.from(params);
  }

  Dataset? _resolveActiveDataset(
    List<Dataset> datasets,
    List<dynamic> selectedIds,
  ) {
    if (datasets.isEmpty) {
      return null;
    }
    for (final dynamic id in selectedIds) {
      for (final Dataset dataset in datasets) {
        if (dataset.id == id) {
          return dataset;
        }
      }
    }
    return datasets.first;
  }
}

Map<String, dynamic> _precomputeConditionAverages({
  required SegmentedTimeSeriesData segmented,
}) {
  final Map<String, List<SignalSegmentData>> segmentsByLabel =
      <String, List<SignalSegmentData>>{};
  for (final SignalSegmentData segment in segmented.segments) {
    segmentsByLabel
        .putIfAbsent(segment.label, () => <SignalSegmentData>[])
        .add(segment);
  }

  final Map<String, dynamic> averages = <String, dynamic>{};
  for (final MapEntry<String, List<SignalSegmentData>> entry
      in segmentsByLabel.entries) {
    final List<List<List<double>>> materialized = entry.value
        .map(segmented.channelSamplesForSegment)
        .where((List<List<double>> samples) => samples.isNotEmpty)
        .toList(growable: false);
    if (materialized.isEmpty) {
      continue;
    }
    final int channelCount = materialized
        .map((List<List<double>> segmentChannels) => segmentChannels.length)
        .reduce(math.min);
    if (channelCount == 0) {
      continue;
    }
    final int sampleCount = materialized
        .map(
          (List<List<double>> segmentChannels) => segmentChannels
              .take(channelCount)
              .map((List<double> channel) => channel.length)
              .reduce(math.min),
        )
        .reduce(math.min);
    if (sampleCount == 0) {
      continue;
    }

    final List<List<double>> meanChannels = List<List<double>>.generate(
      channelCount,
      (int channelIndex) => List<double>.filled(sampleCount, 0.0),
      growable: false,
    );
    for (final List<List<double>> segmentChannels in materialized) {
      for (int channelIndex = 0; channelIndex < channelCount; channelIndex++) {
        final List<double> channel = segmentChannels[channelIndex];
        for (int sampleIndex = 0; sampleIndex < sampleCount; sampleIndex++) {
          meanChannels[channelIndex][sampleIndex] += channel[sampleIndex];
        }
      }
    }

    final double denominator = materialized.length.toDouble();
    for (int channelIndex = 0; channelIndex < channelCount; channelIndex++) {
      for (int sampleIndex = 0; sampleIndex < sampleCount; sampleIndex++) {
        meanChannels[channelIndex][sampleIndex] /= denominator;
      }
    }

    averages[entry.key] = <String, dynamic>{
      'segmentCount': materialized.length,
      'sampleCount': sampleCount,
      'channelCount': channelCount,
      'sampleRate': segmented.sampleRate,
      'channelLabels': segmented.channelLabels
          .take(channelCount)
          .toList(growable: false),
      'meanChannels': meanChannels,
    };
  }
  return averages;
}

Map<String, dynamic>? _previousRunParamsForDataset(
  Map<String, dynamic> params,
  String datasetId,
) {
  final Map<String, dynamic> byDataset = Map<String, dynamic>.from(
    params['_lastRunParamsByDataset'] as Map? ?? const <String, dynamic>{},
  );
  final dynamic rawParams = byDataset[datasetId];
  if (rawParams is Map) {
    return Map<String, dynamic>.from(rawParams);
  }
  return null;
}

bool _canReuseEventSegmentsForBaselineOnlyChange({
  required Map<String, dynamic> params,
  required Map<String, dynamic>? previousRunParams,
  required SegmentedTimeSeriesData? existingSegmented,
}) {
  if (previousRunParams == null ||
      existingSegmented == null ||
      existingSegmented.segments.isEmpty ||
      (params['mode'] ?? 'events').toString() != 'events' ||
      (previousRunParams['mode'] ?? 'events').toString() != 'events') {
    return false;
  }

  const Set<String> baselineKeys = <String>{
    'eventApplyBaseline',
    'eventBaselineConfigured',
    'eventBaselineStartMs',
    'eventBaselineStopMs',
  };
  final bool baselineChanged = baselineKeys.any(
    (String key) =>
        !_paramValuesEquivalent(params[key], previousRunParams[key]),
  );
  if (!baselineChanged) {
    return false;
  }

  const Set<String> ignoredKeys = <String>{
    'eventApplyBaseline',
    'eventBaselineConfigured',
    'eventBaselineStartMs',
    'eventBaselineStopMs',
    'considerBadMarkers',
    'selectedDatasetIds',
    'storagePolicy',
  };
  final Set<String> keys = <String>{
    ...params.keys.where((String key) => !key.startsWith('_')),
    ...previousRunParams.keys.where((String key) => !key.startsWith('_')),
  }..removeAll(ignoredKeys);

  for (final String key in keys) {
    if (!_paramValuesEquivalent(params[key], previousRunParams[key])) {
      return false;
    }
  }
  return true;
}

bool _paramValuesEquivalent(dynamic left, dynamic right) {
  if (left is num && right is num) {
    return (left.toDouble() - right.toDouble()).abs() < 0.000001;
  }
  if (left is Map || right is Map || left is List || right is List) {
    return left.toString() == right.toString();
  }
  return left == right;
}

List<SignalSegmentData> _reuseExistingEventSegments(
  SegmentedTimeSeriesData segmented,
) {
  return segmented.segments
      .map((SignalSegmentData segment) {
        if (segment.sourceStartSample != null &&
            segment.sourceStopSampleExclusive != null) {
          return segment.copyWith(channelSamples: const <List<double>>[]);
        }
        final int startSample = (segment.startSeconds * segmented.sampleRate)
            .round();
        final int stopSample = (segment.stopSeconds * segmented.sampleRate)
            .round();
        return segment.copyWith(
          channelSamples: const <List<double>>[],
          sourceStartSample: startSample,
          sourceStopSampleExclusive: stopSample,
        );
      })
      .toList(growable: false);
}

List<SignalSegmentData> _buildEventSegments({
  required TimeSeriesData timeSeries,
  required Map<String, dynamic> includedMarkers,
  required double windowStartMs,
  required double windowStopMs,
}) {
  final double sampleRate = timeSeries.sampleRate;
  final List<SignalSegmentData> segments = <SignalSegmentData>[];
  final double startOffsetSeconds = windowStartMs / 1000.0;
  final double stopOffsetSeconds = windowStopMs / 1000.0;

  for (final TimeMarker marker in timeSeries.markers) {
    if (!_markerIncluded(marker, includedMarkers)) {
      continue;
    }
    final int anchorIndex = marker.onsetSamples(sampleRate);
    final int startIndex =
        anchorIndex + (startOffsetSeconds * sampleRate).round();
    final int stopIndex =
        anchorIndex + (stopOffsetSeconds * sampleRate).round();
    final SignalSegmentData? segment = _extractSegment(
      timeSeries: timeSeries,
      startIndex: startIndex,
      stopIndex: stopIndex,
      label: marker.label,
      kind: marker.kind,
      anchorTimeSeconds: anchorIndex / sampleRate,
    );
    if (segment != null) {
      segments.add(segment);
    }
  }

  return segments;
}

bool segmentOverlapsSelectedBadMarker({
  required SignalSegmentData segment,
  required TimeSeriesData sourceTimeSeries,
  required Set<String> badMarkerKeys,
}) {
  if (badMarkerKeys.isEmpty || sourceTimeSeries.sampleRate <= 0) {
    return false;
  }
  final double sampleRate = sourceTimeSeries.sampleRate;
  final int segmentStart =
      segment.sourceStartSample ?? (segment.startSeconds * sampleRate).round();
  final int segmentStop =
      segment.sourceStopSampleExclusive ??
      (segment.stopSeconds * sampleRate).round();
  if (segmentStop <= segmentStart) {
    return false;
  }

  for (final TimeMarker marker in sourceTimeSeries.markers) {
    if (!badMarkerKeys.contains(markerKeyForMarker(marker))) {
      continue;
    }
    final int markerStart = marker.onsetSamples(sampleRate);
    final int markerDuration = marker.durationSamples(sampleRate);
    if (markerDuration <= 0) {
      if (markerStart >= segmentStart && markerStart < segmentStop) {
        return true;
      }
      continue;
    }
    final int markerStop = markerStart + markerDuration;
    if (markerStart < segmentStop && markerStop > segmentStart) {
      return true;
    }
  }
  return false;
}

List<SignalSegmentData> _baselineCorrectEventSegments({
  required TimeSeriesData timeSeries,
  required List<SignalSegmentData> segments,
  required double baselineStartMs,
  required double baselineStopMs,
}) {
  if (timeSeries.channels.isEmpty || timeSeries.sampleRate <= 0) {
    return segments;
  }
  return segments
      .map(
        (SignalSegmentData segment) => _baselineCorrectEventSegment(
          timeSeries: timeSeries,
          segment: segment,
          baselineStartMs: baselineStartMs,
          baselineStopMs: baselineStopMs,
        ),
      )
      .toList(growable: false);
}

SignalSegmentData _baselineCorrectEventSegment({
  required TimeSeriesData timeSeries,
  required SignalSegmentData segment,
  required double baselineStartMs,
  required double baselineStopMs,
}) {
  final int? start = segment.sourceStartSample;
  final int? stop = segment.sourceStopSampleExclusive;
  if (start == null || stop == null || stop <= start) {
    return segment;
  }
  final double anchorSeconds =
      segment.anchorTimeSeconds ?? segment.startSeconds;
  final int requestedBaselineStart =
      ((anchorSeconds + baselineStartMs / 1000.0) * timeSeries.sampleRate)
          .round();
  final int requestedBaselineStop =
      ((anchorSeconds + baselineStopMs / 1000.0) * timeSeries.sampleRate)
          .round();
  final int baselineStart = requestedBaselineStart.clamp(start, stop);
  final int baselineStop = requestedBaselineStop.clamp(start, stop);
  final int anchorIndex = (anchorSeconds * timeSeries.sampleRate).round().clamp(
    start,
    stop - 1,
  );
  final bool useBaselineWindow = baselineStop > baselineStart;
  final List<List<double>> correctedChannels = timeSeries.channels
      .map((List<double> channel) {
        final List<double> values = channel.sublist(start, stop);
        double baselineValue;
        if (useBaselineWindow) {
          final int localBaselineStart = baselineStart - start;
          final int localBaselineStop = baselineStop - start;
          double sum = 0.0;
          for (
            int index = localBaselineStart;
            index < localBaselineStop;
            index++
          ) {
            sum += values[index];
          }
          baselineValue = sum / (localBaselineStop - localBaselineStart);
        } else {
          baselineValue = channel[anchorIndex];
        }
        return List<double>.generate(
          values.length,
          (int index) => values[index] - baselineValue,
          growable: false,
        );
      })
      .toList(growable: false);
  return segment.copyWith(
    channelSamples: correctedChannels,
    clearSourceWindow: true,
  );
}

List<SignalSegmentData> _buildBlockSegments({
  required TimeSeriesData timeSeries,
  required Map<String, dynamic> includedMarkers,
  required bool concatenate,
  required bool invert,
}) {
  final int sampleCount = timeSeries.sampleCount;
  if (sampleCount <= 0) {
    return const <SignalSegmentData>[];
  }

  final List<TimeMarker> selectedMarkers =
      timeSeries.markers
          .where(
            (TimeMarker marker) => _markerIncluded(marker, includedMarkers),
          )
          .toList(growable: false)
        ..sort(
          (TimeMarker a, TimeMarker b) =>
              a.timeSeconds.compareTo(b.timeSeconds),
        );

  final List<_SampleInterval> blockIntervals = <_SampleInterval>[];
  final List<TimeMarker> pointBoundaries = <TimeMarker>[];
  for (final TimeMarker marker in selectedMarkers) {
    if (marker.durationMicros <= 0) {
      pointBoundaries.add(marker);
      continue;
    }
    final int startIndex = (marker.timeSeconds * timeSeries.sampleRate).round();
    final int stopIndex =
        (((marker.onsetMicros + marker.durationMicros) / 1000000.0) *
                timeSeries.sampleRate)
            .round();
    final _SampleInterval? interval = _boundedInterval(
      startIndex: startIndex,
      stopIndex: stopIndex,
      sampleCount: sampleCount,
      label: marker.label,
    );
    if (interval != null) {
      blockIntervals.add(interval);
    }
  }
  for (int index = 0; index + 1 < pointBoundaries.length; index += 2) {
    final TimeMarker startMarker = pointBoundaries[index];
    final TimeMarker stopMarker = pointBoundaries[index + 1];
    final int startIndex = (startMarker.timeSeconds * timeSeries.sampleRate)
        .round();
    final int stopIndex = (stopMarker.timeSeconds * timeSeries.sampleRate)
        .round();
    final _SampleInterval? interval = _boundedInterval(
      startIndex: startIndex,
      stopIndex: stopIndex,
      sampleCount: sampleCount,
      label: startMarker.label == stopMarker.label
          ? startMarker.label
          : '${startMarker.label} - ${stopMarker.label}',
    );
    if (interval != null) {
      blockIntervals.add(interval);
    }
  }
  blockIntervals.sort(
    (_SampleInterval a, _SampleInterval b) =>
        a.startIndex.compareTo(b.startIndex),
  );

  final List<_SampleInterval> intervals = invert
      ? _invertIntervals(blockIntervals, sampleCount)
      : blockIntervals;
  if (intervals.isEmpty) {
    return const <SignalSegmentData>[];
  }

  if (concatenate) {
    final Map<String, List<_SampleInterval>> intervalsByCondition =
        <String, List<_SampleInterval>>{};
    for (final _SampleInterval interval in intervals) {
      final String condition = interval.label?.trim().isNotEmpty == true
          ? interval.label!.trim()
          : 'Unlabeled';
      intervalsByCondition
          .putIfAbsent(condition, () => <_SampleInterval>[])
          .add(interval);
    }
    return intervalsByCondition.entries
        .map(
          (MapEntry<String, List<_SampleInterval>> entry) =>
              _concatenateIntervals(
                timeSeries: timeSeries,
                intervals: entry.value,
                label: entry.key == 'Unlabeled'
                    ? 'Concatenated Blocks'
                    : entry.key,
              ),
        )
        .toList(growable: false);
  }

  final List<SignalSegmentData> segments = <SignalSegmentData>[];
  for (int index = 0; index < intervals.length; index++) {
    final _SampleInterval interval = intervals[index];
    final String? sourceLabel = interval.label?.trim();
    final SignalSegmentData? segment = _extractSegment(
      timeSeries: timeSeries,
      startIndex: interval.startIndex,
      stopIndex: interval.stopIndex,
      label: invert
          ? 'Inverted Block ${index + 1}'
          : sourceLabel == null || sourceLabel.isEmpty
          ? 'Block ${index + 1}'
          : sourceLabel,
      kind: invert ? 'inverted_block' : 'block',
    );
    if (segment != null) {
      segments.add(segment);
    }
  }
  return segments;
}

SignalSegmentData _concatenateIntervals({
  required TimeSeriesData timeSeries,
  required List<_SampleInterval> intervals,
  required String label,
}) {
  final List<List<double>> channelSamples = List<List<double>>.generate(
    timeSeries.channelCount,
    (_) => <double>[],
  );

  for (final _SampleInterval interval in intervals) {
    for (
      int channelIndex = 0;
      channelIndex < timeSeries.channelCount;
      channelIndex++
    ) {
      channelSamples[channelIndex].addAll(
        timeSeries.channels[channelIndex].sublist(
          interval.startIndex,
          interval.stopIndex,
        ),
      );
    }
  }

  return SignalSegmentData(
    channelSamples: channelSamples,
    sourceSampleSpans: intervals
        .map(
          (_SampleInterval interval) => <int>[
            interval.startIndex,
            interval.stopIndex,
          ],
        )
        .toList(growable: false),
    startSeconds: intervals.first.startIndex / timeSeries.sampleRate,
    stopSeconds: intervals.last.stopIndex / timeSeries.sampleRate,
    label: label,
    kind: 'block',
  );
}

bool _markerIncluded(TimeMarker marker, Map<String, dynamic> includedMarkers) {
  return (includedMarkers[markerKeyForMarker(marker)] as bool?) ?? false;
}

SignalSegmentData? _extractSegment({
  required TimeSeriesData timeSeries,
  required int startIndex,
  required int stopIndex,
  required String label,
  required String kind,
  double? anchorTimeSeconds,
}) {
  final _SampleInterval? interval = _boundedInterval(
    startIndex: startIndex,
    stopIndex: stopIndex,
    sampleCount: timeSeries.sampleCount,
  );
  if (interval == null) {
    return null;
  }

  return SignalSegmentData(
    startSeconds: interval.startIndex / timeSeries.sampleRate,
    stopSeconds: interval.stopIndex / timeSeries.sampleRate,
    label: label,
    kind: kind,
    anchorTimeSeconds: anchorTimeSeconds,
    sourceStartSample: interval.startIndex,
    sourceStopSampleExclusive: interval.stopIndex,
  );
}

_SampleInterval? _boundedInterval({
  required int startIndex,
  required int stopIndex,
  required int sampleCount,
  String? label,
}) {
  final int boundedStart = startIndex.clamp(0, sampleCount);
  final int boundedStop = stopIndex.clamp(0, sampleCount);
  if (boundedStop <= boundedStart) {
    return null;
  }
  return _SampleInterval(
    startIndex: boundedStart,
    stopIndex: boundedStop,
    label: label,
  );
}

List<_SampleInterval> _invertIntervals(
  List<_SampleInterval> intervals,
  int sampleCount,
) {
  if (intervals.isEmpty) {
    return <_SampleInterval>[
      _SampleInterval(startIndex: 0, stopIndex: sampleCount),
    ];
  }

  final List<_SampleInterval> ordered = List<_SampleInterval>.from(intervals)
    ..sort(
      (_SampleInterval a, _SampleInterval b) =>
          a.startIndex.compareTo(b.startIndex),
    );
  final List<_SampleInterval> inverted = <_SampleInterval>[];
  int cursor = 0;
  for (final _SampleInterval interval in ordered) {
    if (interval.startIndex > cursor) {
      inverted.add(
        _SampleInterval(startIndex: cursor, stopIndex: interval.startIndex),
      );
    }
    cursor = math.max(cursor, interval.stopIndex);
  }
  if (cursor < sampleCount) {
    inverted.add(_SampleInterval(startIndex: cursor, stopIndex: sampleCount));
  }
  return inverted;
}

class _SampleInterval {
  const _SampleInterval({
    required this.startIndex,
    required this.stopIndex,
    this.label,
  });

  final int startIndex;
  final int stopIndex;
  final String? label;
}

class _SegmentationModeSection extends StatelessWidget {
  const _SegmentationModeSection({
    required this.value,
    required this.title,
    required this.description,
    required this.options,
  });

  final String value;
  final String title;
  final String description;
  final List<Widget> options;

  @override
  Widget build(BuildContext context) {
    final RadioGroupRegistry<String>? radioGroup = RadioGroup.maybeOf<String>(
      context,
    );
    final String? groupValue = radioGroup?.groupValue;
    final bool active = value == groupValue;
    final Color textColor = active ? Colors.black : Colors.black45;
    return InkWell(
      onTap: () => radioGroup?.onChanged(value),
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 120),
        opacity: active ? 1.0 : 0.55,
        child: AbsorbPointer(
          absorbing: !active,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Radio<String>(value: value),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        title,
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 16,
                          color: textColor,
                        ),
                      ),
                    ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.only(left: 44),
                  child: DefaultTextStyle(
                    style: TextStyle(color: textColor, fontSize: 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(description, style: TextStyle(color: textColor)),
                        const SizedBox(height: 10),
                        ...options,
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

List<Widget> _eventOptions({
  required Map<String, dynamic> params,
  required void Function(void Function()) setState,
}) {
  return <Widget>[
    Row(
      children: <Widget>[
        Expanded(
          child: _NumericOptionField(
            label: 'Window start (ms)',
            value: (params['eventWindowStartMs'] as num?)?.toDouble() ?? -200.0,
            onChanged: (double value) => setState(() {
              params['eventWindowStartMs'] = value;
            }),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _NumericOptionField(
            label: 'Window stop (ms)',
            value: (params['eventWindowStopMs'] as num?)?.toDouble() ?? 800.0,
            onChanged: (double value) => setState(() {
              params['eventWindowStopMs'] = value;
            }),
          ),
        ),
      ],
    ),
    const SizedBox(height: 10),
    CheckboxListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      controlAffinity: ListTileControlAffinity.leading,
      value: params['eventApplyBaseline'] as bool? ?? true,
      title: const Text('Baseline-correct segment artifact'),
      subtitle: const Text(
        'If off, segments preserve source signal values. Visualization still baseline-corrects for display.',
      ),
      onChanged: (bool? value) => setState(() {
        params['eventApplyBaseline'] = value ?? false;
      }),
    ),
    const SizedBox(height: 6),
    Row(
      children: <Widget>[
        Expanded(
          child: _NumericOptionField(
            label: 'Baseline start (ms)',
            value:
                (params['eventBaselineStartMs'] as num?)?.toDouble() ?? -200.0,
            onChanged: (double value) => setState(() {
              params['eventBaselineConfigured'] = true;
              params['eventBaselineStartMs'] = value;
            }),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _NumericOptionField(
            label: 'Baseline stop (ms)',
            value: (params['eventBaselineStopMs'] as num?)?.toDouble() ?? 0.0,
            onChanged: (double value) => setState(() {
              params['eventBaselineConfigured'] = true;
              params['eventBaselineStopMs'] = value;
            }),
          ),
        ),
      ],
    ),
  ];
}

List<Widget> _blockOptions({
  required Map<String, dynamic> params,
  required void Function(void Function()) setState,
}) {
  final bool concatenate = params['blockConcatenate'] as bool? ?? false;
  final bool invert = params['blockInvert'] as bool? ?? false;
  return <Widget>[
    CheckboxListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      value: concatenate,
      title: const Text('Concatenate'),
      subtitle: const Text(
        'Recombine selected blocks into one continuous output per condition.',
      ),
      onChanged: (bool? value) => setState(() {
        params['blockConcatenate'] = value ?? false;
      }),
    ),
    const SizedBox(height: 6),
    CheckboxListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      value: invert,
      title: const Text('Invert'),
      subtitle: const Text(
        'Use only timepoints outside the selected marker spans, for example to exclude artifacts.',
      ),
      onChanged: (bool? value) => setState(() {
        params['blockInvert'] = value ?? false;
      }),
    ),
  ];
}

List<Widget> _equalWindowOptions({
  required Map<String, dynamic> params,
  required void Function(void Function()) setState,
}) {
  return <Widget>[
    NodeParamTextField(
      params: params,
      paramKey: 'windowMarkerName',
      labelText: 'Window marker name',
      helperText: 'Auto-created marker label for these windows.',
      parser: (String text, dynamic previous) =>
          text.trim().isEmpty ? previous : text,
    ),
    const SizedBox(height: 10),
    _NumericOptionField(
      label: 'Width (ms)',
      value: (params['equalWindowWidthMs'] as num?)?.toDouble() ?? 1000.0,
      onChanged: (double value) => setState(() {
        params['equalWindowWidthMs'] = value;
      }),
    ),
    const SizedBox(height: 10),
    _NumericOptionField(
      label: 'Overlap (%)',
      value: (params['equalWindowOverlapPercent'] as num?)?.toDouble() ?? 0.0,
      onChanged: (double value) => setState(() {
        params['equalWindowOverlapPercent'] = value.clamp(0.0, 100.0);
      }),
    ),
  ];
}

class _NumericOptionField extends StatefulWidget {
  const _NumericOptionField({
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final double value;
  final ValueChanged<double> onChanged;

  @override
  State<_NumericOptionField> createState() => _NumericOptionFieldState();
}

class _NumericOptionFieldState extends State<_NumericOptionField> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: _format(widget.value));
  }

  @override
  void didUpdateWidget(covariant _NumericOptionField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value) {
      final String nextText = _format(widget.value);
      if (_controller.text != nextText) {
        _controller.value = TextEditingValue(
          text: nextText,
          selection: TextSelection.collapsed(offset: nextText.length),
        );
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: _controller,
      keyboardType: const TextInputType.numberWithOptions(
        decimal: true,
        signed: true,
      ),
      decoration: InputDecoration(
        labelText: widget.label,
        isDense: true,
        border: const OutlineInputBorder(),
      ),
      onChanged: (String value) {
        final double? parsed = double.tryParse(value);
        if (parsed != null) {
          widget.onChanged(parsed);
        }
      },
    );
  }

  String _format(double value) {
    return value.truncateToDouble() == value
        ? value.toStringAsFixed(0)
        : value.toStringAsFixed(2);
  }
}

class _RightPanelSection extends StatelessWidget {
  const _RightPanelSection({
    required this.title,
    required this.child,
    this.height = 220,
  });

  final String title;
  final Widget child;
  final double height;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      width: double.infinity,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          Divider(height: 1, color: Colors.grey.shade400),
          const SizedBox(height: 8),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: child,
            ),
          ),
        ],
      ),
    );
  }
}

class _MarkerOverview extends StatelessWidget {
  const _MarkerOverview({required this.dataset, required this.markers});

  final Dataset? dataset;
  final List<TimeMarker> markers;

  @override
  Widget build(BuildContext context) {
    if (dataset == null) {
      return const Center(child: Text('No dataset available.'));
    }

    final TimeSeriesData? timeSeries = dataset!.timeSeries;
    if (timeSeries == null) {
      return const Center(
        child: Text('Run upstream first to populate markers.'),
      );
    }

    final double durationSeconds = timeSeries.sampleCount > 0
        ? timeSeries.sampleCount / timeSeries.sampleRate
        : markers.isEmpty
        ? 1.0
        : markers
                  .map((TimeMarker marker) => marker.timeSeconds)
                  .reduce(math.max) +
              1.0;

    return CustomPaint(
      painter: _MarkerOverviewPainter(
        markers: markers,
        durationSeconds: durationSeconds,
      ),
      child: Container(),
    );
  }
}

class _MarkerOverviewPainter extends CustomPainter {
  const _MarkerOverviewPainter({
    required this.markers,
    required this.durationSeconds,
  });

  final List<TimeMarker> markers;
  final double durationSeconds;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint baselinePaint = Paint()
      ..color = Colors.grey.shade500
      ..strokeWidth = 2;
    final double centerY = size.height / 2;
    canvas.drawLine(
      Offset(0, centerY),
      Offset(size.width, centerY),
      baselinePaint,
    );

    for (int i = 0; i < markers.length; i++) {
      final TimeMarker marker = markers[i];
      final double x =
          (marker.timeSeconds / math.max(durationSeconds, 0.001)).clamp(
            0.0,
            1.0,
          ) *
          size.width;
      final Paint markerPaint = Paint()
        ..color = _markerColor(i, marker)
        ..strokeWidth = 3;
      canvas.drawLine(
        Offset(x, centerY - 40),
        Offset(x, centerY + 40),
        markerPaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _MarkerOverviewPainter oldDelegate) {
    return oldDelegate.markers != markers ||
        oldDelegate.durationSeconds != durationSeconds;
  }
}

class _MarkerSelectionPanel extends StatelessWidget {
  const _MarkerSelectionPanel({
    required this.dataset,
    required this.markers,
    required this.includedMarkers,
    required this.considerBadMarkers,
    required this.onIncludedChanged,
    required this.onBadChanged,
  });

  final Dataset? dataset;
  final List<TimeMarker> markers;
  final Map<String, dynamic> includedMarkers;
  final Map<String, dynamic> considerBadMarkers;
  final ValueChanged<Map<String, dynamic>> onIncludedChanged;
  final ValueChanged<Map<String, dynamic>> onBadChanged;

  @override
  Widget build(BuildContext context) {
    if (dataset == null) {
      return const Center(child: Text('No dataset available.'));
    }
    if (markers.isEmpty) {
      return const Center(
        child: Text('No markers available in the first selected dataset.'),
      );
    }

    final List<_MarkerLabelSummary> groups = _summarizeMarkersByLabel(markers);
    final int selectedCount = groups
        .where(
          (_MarkerLabelSummary group) =>
              (includedMarkers[group.key] as bool?) ?? false,
        )
        .length;
    final int badCount = groups
        .where(
          (_MarkerLabelSummary group) =>
              (considerBadMarkers[group.key] as bool?) ?? false,
        )
        .length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            Text(
              '$selectedCount / ${groups.length} selected',
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            ),
            const SizedBox(width: 12),
            Text(
              '$badCount bad',
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            ),
            const Spacer(),
            TextButton(
              onPressed: () {
                onIncludedChanged(<String, dynamic>{
                  for (final _MarkerLabelSummary group in groups)
                    group.key: true,
                });
              },
              child: const Text('Select all'),
            ),
            const SizedBox(width: 4),
            TextButton(
              onPressed: () => onIncludedChanged(<String, dynamic>{}),
              child: const Text('Unselect all'),
            ),
          ],
        ),
        const SizedBox(height: 6),
        const Padding(
          padding: EdgeInsets.only(right: 8),
          child: Row(
            children: <Widget>[
              SizedBox(width: 52, child: Text('Use')),
              SizedBox(width: 48, child: Text('Bad')),
              SizedBox(width: 18),
              Expanded(child: Text('Marker')),
            ],
          ),
        ),
        const SizedBox(height: 2),
        Expanded(
          child: ListView.builder(
            itemCount: groups.length,
            itemBuilder: (BuildContext context, int index) {
              final _MarkerLabelSummary group = groups[index];
              final String key = group.key;
              final bool included = (includedMarkers[key] as bool?) ?? false;
              final bool bad = (considerBadMarkers[key] as bool?) ?? false;
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: <Widget>[
                    SizedBox(
                      width: 52,
                      child: Checkbox(
                        value: included,
                        onChanged: (bool? value) {
                          final Map<String, dynamic> nextMap =
                              Map<String, dynamic>.from(includedMarkers);
                          if (value == true) {
                            nextMap[key] = true;
                          } else {
                            nextMap.remove(key);
                          }
                          onIncludedChanged(nextMap);
                        },
                      ),
                    ),
                    SizedBox(
                      width: 48,
                      child: Checkbox(
                        value: bad,
                        onChanged: (bool? value) {
                          final Map<String, dynamic> nextMap =
                              Map<String, dynamic>.from(considerBadMarkers);
                          if (value == true) {
                            nextMap[key] = true;
                          } else {
                            nextMap.remove(key);
                          }
                          onBadChanged(nextMap);
                        },
                      ),
                    ),
                    Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        color: _markerColor(index, group.sampleMarker),
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            group.label,
                            style: const TextStyle(fontSize: 13),
                          ),
                          Text(
                            "${group.kind} - ${group.count} marker${group.count == 1 ? '' : 's'}",
                            style: TextStyle(
                              color: Colors.black.withValues(alpha: 0.62),
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _MarkerLabelSummary {
  const _MarkerLabelSummary({
    required this.key,
    required this.label,
    required this.kind,
    required this.count,
    required this.sampleMarker,
  });

  final String key;
  final String label;
  final String kind;
  final int count;
  final TimeMarker sampleMarker;
}

List<_MarkerLabelSummary> _summarizeMarkersByLabel(List<TimeMarker> markers) {
  final Map<String, _MarkerLabelSummary> grouped =
      <String, _MarkerLabelSummary>{};
  for (final TimeMarker marker in markers) {
    final String key = markerKeyForMarker(marker);
    final _MarkerLabelSummary? existing = grouped[key];
    if (existing == null) {
      grouped[key] = _MarkerLabelSummary(
        key: key,
        label: marker.label,
        kind: marker.kind,
        count: 1,
        sampleMarker: marker,
      );
    } else {
      grouped[key] = _MarkerLabelSummary(
        key: key,
        label: existing.label,
        kind: existing.kind,
        count: existing.count + 1,
        sampleMarker: existing.sampleMarker,
      );
    }
  }
  final List<_MarkerLabelSummary> summaries = grouped.values.toList(
    growable: false,
  );
  summaries.sort((_MarkerLabelSummary a, _MarkerLabelSummary b) {
    final int kindCompare = a.kind.compareTo(b.kind);
    if (kindCompare != 0) {
      return kindCompare;
    }
    return a.label.compareTo(b.label);
  });
  return summaries;
}

Color _markerColor(int index, TimeMarker marker) {
  if (marker.kind == 'artifact') {
    return Colors.redAccent;
  }
  const List<Color> palette = <Color>[
    Colors.teal,
    Colors.deepPurple,
    Colors.orange,
    Colors.blue,
    Colors.pink,
    Colors.green,
  ];
  return palette[index % palette.length];
}
