import 'dart:math' as math;
import 'packed_integer_channel.dart';

class MarkerType {
  static const String event = 'event';
  static const String window = 'window';
  static const String artifact = 'artifact';
  static const String segment = 'segment';
}

enum BrainStoryArtifactKind {
  timeSeries,
  segmentedTimeSeries,
  spectrum,
  fooofResult,
  featureTable,
  gaussianMixture,
  bridgeDetection,
  timeFrequency,
  matrixTransformation,
  markers,
  channelCoordinates,
  markerChange,
  unknown,
}

BrainStoryArtifactKind artifactKindFromWireValue(String? wireValue) {
  return BrainStoryArtifactKind.values.firstWhere(
    (BrainStoryArtifactKind kind) => kind.name == wireValue,
    orElse: () => BrainStoryArtifactKind.unknown,
  );
}

enum ArtifactChangeType {
  signalSamples,
  markers,
  datasetMetadata,
  channelLabels,
  channelTopology,
  channelCoordinates,
  segmentWindows,
  params,
  storage,
  unknown,
}

ArtifactChangeType artifactChangeTypeFromWireValue(String? wireValue) {
  return ArtifactChangeType.values.firstWhere(
    (ArtifactChangeType type) => type.name == wireValue,
    orElse: () => ArtifactChangeType.unknown,
  );
}

class ArtifactIdentity {
  const ArtifactIdentity({
    required this.artifactId,
    required this.datasetId,
    required this.kind,
    required this.createdAtUtcMicros,
    this.producerNodeId,
    this.sourceArtifactIds = const <String>[],
    this.revision = 0,
  });

  final String artifactId;
  final String datasetId;
  final BrainStoryArtifactKind kind;
  final int createdAtUtcMicros;
  final String? producerNodeId;
  final List<String> sourceArtifactIds;
  final int revision;

  ArtifactIdentity copyWith({
    String? artifactId,
    String? datasetId,
    BrainStoryArtifactKind? kind,
    int? createdAtUtcMicros,
    String? producerNodeId,
    bool clearProducerNodeId = false,
    List<String>? sourceArtifactIds,
    int? revision,
  }) {
    return ArtifactIdentity(
      artifactId: artifactId ?? this.artifactId,
      datasetId: datasetId ?? this.datasetId,
      kind: kind ?? this.kind,
      createdAtUtcMicros: createdAtUtcMicros ?? this.createdAtUtcMicros,
      producerNodeId: clearProducerNodeId
          ? null
          : (producerNodeId ?? this.producerNodeId),
      sourceArtifactIds: sourceArtifactIds ?? this.sourceArtifactIds,
      revision: revision ?? this.revision,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'artifactId': artifactId,
      'datasetId': datasetId,
      'kind': kind.name,
      'createdAtUtcMicros': createdAtUtcMicros,
      'producerNodeId': producerNodeId,
      'sourceArtifactIds': sourceArtifactIds,
      'revision': revision,
    };
  }

  static ArtifactIdentity fromJson(Map<String, dynamic> json) {
    return ArtifactIdentity(
      artifactId: json['artifactId']?.toString() ?? '',
      datasetId: json['datasetId']?.toString() ?? '',
      kind: artifactKindFromWireValue(json['kind']?.toString()),
      // Legacy projects did not timestamp identities. The migration time is
      // the earliest truthful timestamp BrainStory can assign to those rows.
      createdAtUtcMicros:
          (json['createdAtUtcMicros'] as num?)?.toInt() ??
          DateTime.now().toUtc().microsecondsSinceEpoch,
      producerNodeId: json['producerNodeId']?.toString(),
      sourceArtifactIds:
          (json['sourceArtifactIds'] as List<dynamic>? ?? const <dynamic>[])
              .map((dynamic value) => value.toString())
              .toList(growable: false),
      revision: (json['revision'] as num?)?.toInt() ?? 0,
    );
  }
}

class ArtifactChangeSet {
  const ArtifactChangeSet({
    required this.datasetId,
    required this.changeTypes,
    this.sourceNodeId,
    this.artifactIds = const <String>[],
    this.affectedChannelLabels = const <String>[],
    this.affectedChannelIndices = const <int>[],
    this.startMicros,
    this.stopMicros,
    this.paramKeys = const <String>[],
    this.description = '',
  });

  final String datasetId;
  final String? sourceNodeId;
  final Set<ArtifactChangeType> changeTypes;
  final List<String> artifactIds;
  final List<String> affectedChannelLabels;
  final List<int> affectedChannelIndices;
  final int? startMicros;
  final int? stopMicros;
  final List<String> paramKeys;
  final String description;

  bool get touchesSamples =>
      changeTypes.contains(ArtifactChangeType.signalSamples);
  bool get touchesMarkers => changeTypes.contains(ArtifactChangeType.markers);
  bool get touchesDatasetMetadata =>
      changeTypes.contains(ArtifactChangeType.datasetMetadata);
  bool get touchesChannelTopology =>
      changeTypes.contains(ArtifactChangeType.channelTopology);
  bool get touchesChannelLabels =>
      changeTypes.contains(ArtifactChangeType.channelLabels);
  bool get touchesChannelCoordinates =>
      changeTypes.contains(ArtifactChangeType.channelCoordinates);
  bool get touchesSegmentWindows =>
      changeTypes.contains(ArtifactChangeType.segmentWindows);
  bool get touchesParams => changeTypes.contains(ArtifactChangeType.params);
  bool get isChannelScoped =>
      affectedChannelLabels.isNotEmpty || affectedChannelIndices.isNotEmpty;
  bool get isTimeScoped => startMicros != null || stopMicros != null;

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'datasetId': datasetId,
      'sourceNodeId': sourceNodeId,
      'changeTypes': changeTypes
          .map((ArtifactChangeType type) => type.name)
          .toList(growable: false),
      'artifactIds': artifactIds,
      'affectedChannelLabels': affectedChannelLabels,
      'affectedChannelIndices': affectedChannelIndices,
      'startMicros': startMicros,
      'stopMicros': stopMicros,
      'paramKeys': paramKeys,
      'description': description,
    };
  }

  static ArtifactChangeSet fromJson(Map<String, dynamic> json) {
    return ArtifactChangeSet(
      datasetId: json['datasetId']?.toString() ?? '',
      sourceNodeId: json['sourceNodeId']?.toString(),
      changeTypes: (json['changeTypes'] as List<dynamic>? ?? const <dynamic>[])
          .map(
            (dynamic value) =>
                artifactChangeTypeFromWireValue(value.toString()),
          )
          .toSet(),
      artifactIds: (json['artifactIds'] as List<dynamic>? ?? const <dynamic>[])
          .map((dynamic value) => value.toString())
          .toList(growable: false),
      affectedChannelLabels:
          (json['affectedChannelLabels'] as List<dynamic>? ?? const <dynamic>[])
              .map((dynamic value) => value.toString())
              .toList(growable: false),
      affectedChannelIndices:
          (json['affectedChannelIndices'] as List<dynamic>? ??
                  const <dynamic>[])
              .map((dynamic value) => (value as num).toInt())
              .toList(growable: false),
      startMicros: (json['startMicros'] as num?)?.round(),
      stopMicros: (json['stopMicros'] as num?)?.round(),
      paramKeys: (json['paramKeys'] as List<dynamic>? ?? const <dynamic>[])
          .map((dynamic value) => value.toString())
          .toList(growable: false),
      description: json['description']?.toString() ?? '',
    );
  }
}

enum MarkerChangeType { add, remove, change }

class MarkerChangeEntry {
  const MarkerChangeEntry({
    required this.dataset,
    required this.changeType,
    this.oldLabel,
    this.oldOnsetMicros,
    this.oldDurationMicros,
    this.newLabel,
    this.newOnsetMicros,
    this.newDurationMicros,
  });

  final String dataset;
  final MarkerChangeType changeType;
  final String? oldLabel;
  final int? oldOnsetMicros;
  final int? oldDurationMicros;
  final String? newLabel;
  final int? newOnsetMicros;
  final int? newDurationMicros;

  MarkerChangeEntry copyWith({
    String? dataset,
    MarkerChangeType? changeType,
    String? oldLabel,
    int? oldOnsetMicros,
    int? oldDurationMicros,
    String? newLabel,
    int? newOnsetMicros,
    int? newDurationMicros,
  }) {
    return MarkerChangeEntry(
      dataset: dataset ?? this.dataset,
      changeType: changeType ?? this.changeType,
      oldLabel: oldLabel ?? this.oldLabel,
      oldOnsetMicros: oldOnsetMicros ?? this.oldOnsetMicros,
      oldDurationMicros: oldDurationMicros ?? this.oldDurationMicros,
      newLabel: newLabel ?? this.newLabel,
      newOnsetMicros: newOnsetMicros ?? this.newOnsetMicros,
      newDurationMicros: newDurationMicros ?? this.newDurationMicros,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'dataset': dataset,
      'changeType': changeType.name,
      'oldLabel': oldLabel,
      'oldOnsetMicros': oldOnsetMicros,
      'oldDurationMicros': oldDurationMicros,
      'newLabel': newLabel,
      'newOnsetMicros': newOnsetMicros,
      'newDurationMicros': newDurationMicros,
    };
  }

  static MarkerChangeEntry fromJson(Map<String, dynamic> json) {
    final String wireValue =
        json['changeType']?.toString() ?? MarkerChangeType.change.name;
    final MarkerChangeType changeType = MarkerChangeType.values.firstWhere(
      (MarkerChangeType candidate) => candidate.name == wireValue,
      orElse: () => MarkerChangeType.change,
    );
    return MarkerChangeEntry(
      dataset: json['dataset']?.toString() ?? '',
      changeType: changeType,
      oldLabel: json['oldLabel']?.toString(),
      oldOnsetMicros: (json['oldOnsetMicros'] as num?)?.round(),
      oldDurationMicros: (json['oldDurationMicros'] as num?)?.round(),
      newLabel: json['newLabel']?.toString(),
      newOnsetMicros: (json['newOnsetMicros'] as num?)?.round(),
      newDurationMicros: (json['newDurationMicros'] as num?)?.round(),
    );
  }
}

class MarkerChange {
  const MarkerChange({this.rows = const <MarkerChangeEntry>[]});

  final List<MarkerChangeEntry> rows;

  bool get isEmpty => rows.isEmpty;

  MarkerChange copyWith({List<MarkerChangeEntry>? rows}) {
    return MarkerChange(rows: rows ?? this.rows);
  }

  MarkerChange append(MarkerChangeEntry row) {
    return MarkerChange(rows: <MarkerChangeEntry>[...rows, row]);
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'rows': rows
          .map((MarkerChangeEntry row) => row.toJson())
          .toList(growable: false),
    };
  }

  static MarkerChange fromJson(Map<String, dynamic> json) {
    return MarkerChange(
      rows: (json['rows'] as List<dynamic>? ?? const <dynamic>[])
          .whereType<Map<String, dynamic>>()
          .map(MarkerChangeEntry.fromJson)
          .toList(growable: false),
    );
  }
}

class TimeMarker {
  const TimeMarker({
    required this.onsetMicros,
    required this.label,
    this.durationMicros = 0,
    this.markerType = MarkerType.event,
    this.channelMask = const <int>[],
    this.attributes = const <String, dynamic>{},
  });

  final int onsetMicros;
  final int durationMicros;
  final String label;
  final String markerType;
  final List<int> channelMask;
  final Map<String, dynamic> attributes;

  double get timeSeconds => onsetMicros / 1000000.0;
  String get kind => markerType;

  int onsetSamples(double sampleRate) =>
      ((onsetMicros / 1000000.0) * sampleRate).round();

  int durationSamples(double sampleRate) =>
      ((durationMicros / 1000000.0) * sampleRate).round();

  List<int> applicableChannels(int channelCount) {
    if (channelMask.isEmpty) {
      return List<int>.filled(channelCount, 1, growable: false);
    }
    if (channelMask.length == channelCount) {
      return List<int>.from(channelMask, growable: false);
    }
    final List<int> normalized = List<int>.filled(
      channelCount,
      1,
      growable: false,
    );
    for (
      int index = 0;
      index < channelCount && index < channelMask.length;
      index++
    ) {
      normalized[index] = channelMask[index];
    }
    return normalized;
  }

  TimeMarker copyWith({
    int? onsetMicros,
    int? durationMicros,
    String? label,
    String? markerType,
    List<int>? channelMask,
    Map<String, dynamic>? attributes,
  }) {
    return TimeMarker(
      onsetMicros: onsetMicros ?? this.onsetMicros,
      durationMicros: durationMicros ?? this.durationMicros,
      label: label ?? this.label,
      markerType: markerType ?? this.markerType,
      channelMask: channelMask ?? this.channelMask,
      attributes: attributes ?? this.attributes,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'onsetMicros': onsetMicros,
      'durationMicros': durationMicros,
      'label': label,
      'markerType': markerType,
      'channelMask': channelMask,
      'attributes': attributes,
      // Legacy compatibility for older project files and node params.
      'timeSeconds': timeSeconds,
      'kind': markerType,
    };
  }

  static TimeMarker fromJson(Map<String, dynamic> json) {
    final String markerType =
        json['markerType']?.toString() ??
        json['kind']?.toString() ??
        MarkerType.event;
    final int onsetMicros =
        (json['onsetMicros'] as num?)?.round() ??
        (((json['timeSeconds'] as num?)?.toDouble() ?? 0.0) * 1000000.0)
            .round();
    final int durationMicros =
        (json['durationMicros'] as num?)?.round() ??
        (markerType == MarkerType.event ? 0 : 0);
    return TimeMarker(
      onsetMicros: onsetMicros,
      durationMicros: durationMicros,
      label: json['label']?.toString() ?? '',
      markerType: markerType,
      channelMask: (json['channelMask'] as List<dynamic>? ?? const <dynamic>[])
          .map((dynamic value) => (value as num).toInt())
          .toList(growable: false),
      attributes: Map<String, dynamic>.from(
        json['attributes'] as Map? ?? const <String, dynamic>{},
      ),
    );
  }
}

/// Impedance readings arranged as channels (rows) by measurement times
/// (columns). A null cell represents a missing reading.
class ImpedanceData {
  ImpedanceData({
    required this.channelLabels,
    required this.measurementTimesMicros,
    required this.ohmsByChannel,
  }) : assert(ohmsByChannel.length == channelLabels.length),
       assert(
         ohmsByChannel.every(
           (List<double?> row) => row.length == measurementTimesMicros.length,
         ),
       );

  final List<String> channelLabels;
  final List<int> measurementTimesMicros;
  final List<List<double?>> ohmsByChannel;

  int get channelCount => channelLabels.length;
  int get measurementCount => measurementTimesMicros.length;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'channelLabels': channelLabels,
    'measurementTimesMicros': measurementTimesMicros,
    'ohmsByChannel': ohmsByChannel,
  };

  static ImpedanceData? fromJsonOrNull(Object? value) {
    if (value is! Map) {
      return null;
    }
    final List<String> channelLabels =
        (value['channelLabels'] as List<dynamic>? ?? const <dynamic>[])
            .map((dynamic label) => label.toString())
            .toList(growable: false);
    final List<int> measurementTimesMicros =
        (value['measurementTimesMicros'] as List<dynamic>? ?? const <dynamic>[])
            .whereType<num>()
            .map((num time) => time.toInt())
            .toList(growable: false);
    final List<List<double?>> ohmsByChannel =
        (value['ohmsByChannel'] as List<dynamic>? ?? const <dynamic>[])
            .map(
              (dynamic row) => (row as List<dynamic>)
                  .map(
                    (dynamic reading) =>
                        reading is num ? reading.toDouble() : null,
                  )
                  .toList(growable: false),
            )
            .toList(growable: false);
    if (channelLabels.length != ohmsByChannel.length ||
        ohmsByChannel.any(
          (List<double?> row) => row.length != measurementTimesMicros.length,
        )) {
      throw const FormatException(
        'Impedance data has an invalid matrix shape.',
      );
    }
    return ImpedanceData(
      channelLabels: channelLabels,
      measurementTimesMicros: measurementTimesMicros,
      ohmsByChannel: ohmsByChannel,
    );
  }
}

class MarkerLabelTrack {
  const MarkerLabelTrack({
    required this.label,
    required this.markerType,
    this.defaultDurationMicros,
    this.onsetMicros = const <int>[],
    this.durationMicros = const <int>[],
    this.channelMasks = const <List<int>>[],
  });

  final String label;
  final String markerType;
  final int? defaultDurationMicros;
  final List<int> onsetMicros;
  final List<int> durationMicros;
  final List<List<int>> channelMasks;

  List<TimeMarker> materialize() {
    return List<TimeMarker>.generate(onsetMicros.length, (int index) {
      final int duration = durationMicros.length > index
          ? durationMicros[index]
          : (defaultDurationMicros ?? 0);
      return TimeMarker(
        onsetMicros: onsetMicros[index],
        durationMicros: duration,
        label: label,
        markerType: markerType,
        channelMask: channelMasks.length > index
            ? channelMasks[index]
            : const <int>[],
      );
    }, growable: false);
  }
}

class ChannelCoordinate {
  const ChannelCoordinate({
    required this.label,
    required this.x,
    required this.y,
    required this.z,
    this.coordinateSystem = 'standard',
    this.units = 'normalized',
  });

  final String label;
  final double x;
  final double y;
  final double z;
  final String coordinateSystem;
  final String units;

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'label': label,
      'x': x,
      'y': y,
      'z': z,
      'coordinateSystem': coordinateSystem,
      'units': units,
    };
  }

  static ChannelCoordinate fromJson(Map<String, dynamic> json) {
    return ChannelCoordinate(
      label: json['label']?.toString() ?? '',
      x: (json['x'] as num?)?.toDouble() ?? 0.0,
      y: (json['y'] as num?)?.toDouble() ?? 0.0,
      z: (json['z'] as num?)?.toDouble() ?? 0.0,
      coordinateSystem: json['coordinateSystem']?.toString() ?? 'standard',
      units: json['units']?.toString() ?? 'normalized',
    );
  }
}

String markerKeyForKindAndLabel({required String kind, required String label}) {
  return '${kind.trim()}|${label.trim()}';
}

String markerKeyForMarker(TimeMarker marker) {
  return markerKeyForKindAndLabel(kind: marker.markerType, label: marker.label);
}

class FactorLevel {
  const FactorLevel({required this.name, this.markerKeys = const <String>{}});

  final String name;
  final Set<String> markerKeys;

  FactorLevel copyWith({String? name, Set<String>? markerKeys}) {
    return FactorLevel(
      name: name ?? this.name,
      markerKeys: markerKeys ?? this.markerKeys,
    );
  }

  bool containsMarker(String markerKey) => markerKeys.contains(markerKey);

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'name': name,
      'markerKeys': markerKeys.toList(growable: false),
    };
  }

  static FactorLevel fromJson(Map<String, dynamic> json) {
    return FactorLevel(
      name: json['name']?.toString() ?? '',
      markerKeys: Set<String>.from(
        (json['markerKeys'] as List<dynamic>? ?? const <dynamic>[]).map(
          (dynamic value) => value.toString(),
        ),
      ),
    );
  }
}

class Factor {
  const Factor({required this.name, this.levels = const <FactorLevel>[]});

  final String name;
  final List<FactorLevel> levels;

  Factor copyWith({String? name, List<FactorLevel>? levels}) {
    return Factor(name: name ?? this.name, levels: levels ?? this.levels);
  }

  FactorLevel? levelForMarker(String markerKey) {
    for (final FactorLevel level in levels) {
      if (level.containsMarker(markerKey)) {
        return level;
      }
    }
    return null;
  }

  bool markerBelongsToMultipleLevels() {
    final Set<String> assignedMarkers = <String>{};
    for (final FactorLevel level in levels) {
      for (final String markerKey in level.markerKeys) {
        if (!assignedMarkers.add(markerKey)) {
          return true;
        }
      }
    }
    return false;
  }

  bool get isValid => !markerBelongsToMultipleLevels();

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'name': name,
      'levels': levels
          .map((FactorLevel level) => level.toJson())
          .toList(growable: false),
    };
  }

  static Factor fromJson(Map<String, dynamic> json) {
    return Factor(
      name: json['name']?.toString() ?? '',
      levels: (json['levels'] as List<dynamic>? ?? const <dynamic>[])
          .whereType<Map<String, dynamic>>()
          .map(FactorLevel.fromJson)
          .toList(growable: false),
    );
  }
}

class TimeSeriesData {
  const TimeSeriesData({
    this.samples = const <double>[],
    this.channelSamples = const <List<double>>[],
    required this.sampleRate,
    this.channelLabels = const <String>[],
    this.channelCoordinates = const <String, ChannelCoordinate>{},
    this.impedanceData,
    this.markers = const <TimeMarker>[],
    this.factors = const <Factor>[],
    this.source = '',
  }) : assert(
         channelSamples.length == 0 || samples.length == 0,
         'Provide either samples or channelSamples, not both.',
       );

  final List<double> samples;
  final List<List<double>> channelSamples;
  final double sampleRate;
  final List<String> channelLabels;
  final Map<String, ChannelCoordinate> channelCoordinates;
  final ImpedanceData? impedanceData;
  final List<TimeMarker> markers;
  final List<Factor> factors;
  final String source;

  List<List<double>> get channels {
    if (channelSamples.isNotEmpty) {
      return channelSamples;
    }
    if (samples.isEmpty) {
      return const <List<double>>[];
    }
    return <List<double>>[samples];
  }

  List<double> get primaryChannel {
    if (channelSamples.isNotEmpty) {
      return channelSamples.first;
    }
    return samples;
  }

  int get channelCount => channels.length;

  int get sampleCount => channels.isEmpty ? 0 : channels.first.length;

  List<MarkerLabelTrack> get markerLabelTracks {
    final Map<String, List<TimeMarker>> grouped = <String, List<TimeMarker>>{};
    for (final TimeMarker marker in markers) {
      final String key = '${marker.markerType}|${marker.label}';
      grouped.putIfAbsent(key, () => <TimeMarker>[]).add(marker);
    }
    return grouped.values
        .map((List<TimeMarker> groupedMarkers) {
          final TimeMarker first = groupedMarkers.first;
          final Set<int> durations = groupedMarkers
              .map((TimeMarker marker) => marker.durationMicros)
              .toSet();
          return MarkerLabelTrack(
            label: first.label,
            markerType: first.markerType,
            defaultDurationMicros: durations.length == 1
                ? durations.first
                : null,
            onsetMicros: groupedMarkers
                .map((TimeMarker marker) => marker.onsetMicros)
                .toList(growable: false),
            durationMicros: durations.length == 1
                ? const <int>[]
                : groupedMarkers
                      .map((TimeMarker marker) => marker.durationMicros)
                      .toList(growable: false),
            channelMasks: groupedMarkers
                .map((TimeMarker marker) => marker.channelMask)
                .toList(growable: false),
          );
        })
        .toList(growable: false);
  }

  TimeSeriesData copyWith({
    List<double>? samples,
    List<List<double>>? channelSamples,
    double? sampleRate,
    List<String>? channelLabels,
    Map<String, ChannelCoordinate>? channelCoordinates,
    ImpedanceData? impedanceData,
    List<TimeMarker>? markers,
    List<Factor>? factors,
    String? source,
  }) {
    return TimeSeriesData(
      samples:
          samples ?? (channelSamples == null ? this.samples : const <double>[]),
      channelSamples: channelSamples ?? this.channelSamples,
      sampleRate: sampleRate ?? this.sampleRate,
      channelLabels: channelLabels ?? this.channelLabels,
      channelCoordinates: channelCoordinates ?? this.channelCoordinates,
      impedanceData: impedanceData ?? this.impedanceData,
      markers: markers ?? this.markers,
      factors: factors ?? this.factors,
      source: source ?? this.source,
    );
  }

  Map<String, dynamic> toJson({bool packed = true}) {
    return <String, dynamic>{
      'samples': samples,
      'channelSamples':
          packed && channelSamples.any((row) => row is PackedIntegerChannel)
          ? channelSamples
                .map(
                  (row) =>
                      row is PackedIntegerChannel ? row.toPackedJson() : row,
                )
                .toList(growable: false)
          : channelSamples,
      'sampleRate': sampleRate,
      'channelLabels': channelLabels,
      'channelCoordinates': channelCoordinates.map(
        (String key, ChannelCoordinate value) =>
            MapEntry<String, dynamic>(key, value.toJson()),
      ),
      if (impedanceData != null) 'impedanceData': impedanceData!.toJson(),
      'markers': markers
          .map((TimeMarker marker) => marker.toJson())
          .toList(growable: false),
      'factors': factors
          .map((Factor factor) => factor.toJson())
          .toList(growable: false),
      'source': source,
    };
  }

  static TimeSeriesData fromJson(Map<String, dynamic> json) {
    return TimeSeriesData(
      samples: (json['samples'] as List<dynamic>? ?? const <dynamic>[])
          .map((dynamic value) => (value as num).toDouble())
          .toList(growable: false),
      channelSamples:
          (json['channelSamples'] as List<dynamic>? ?? const <dynamic>[])
              .map(
                (dynamic row) => row is Map
                    ? PackedIntegerChannel.fromPackedJson(row)
                    : (row as List<dynamic>)
                          .map((dynamic value) => (value as num).toDouble())
                          .toList(growable: false),
              )
              .toList(growable: false),
      sampleRate: (json['sampleRate'] as num?)?.toDouble() ?? 0.0,
      channelLabels:
          (json['channelLabels'] as List<dynamic>? ?? const <dynamic>[])
              .map((dynamic value) => value.toString())
              .toList(growable: false),
      channelCoordinates:
          (json['channelCoordinates'] as Map? ?? const <String, dynamic>{})
              .map<String, ChannelCoordinate>(
                (dynamic key, dynamic value) =>
                    MapEntry<String, ChannelCoordinate>(
                      key.toString(),
                      ChannelCoordinate.fromJson(
                        Map<String, dynamic>.from(
                          value as Map? ?? const <String, dynamic>{},
                        ),
                      ),
                    ),
              ),
      impedanceData: ImpedanceData.fromJsonOrNull(json['impedanceData']),
      markers: (json['markers'] as List<dynamic>? ?? const <dynamic>[])
          .whereType<Map<String, dynamic>>()
          .map(TimeMarker.fromJson)
          .toList(growable: false),
      factors: (json['factors'] as List<dynamic>? ?? const <dynamic>[])
          .whereType<Map<String, dynamic>>()
          .map(Factor.fromJson)
          .toList(growable: false),
      source: json['source']?.toString() ?? '',
    );
  }
}

class SignalSegmentData {
  const SignalSegmentData({
    this.channelSamples = const <List<double>>[],
    required this.startSeconds,
    required this.stopSeconds,
    this.label = '',
    this.kind = 'segment',
    this.anchorTimeSeconds,
    this.appliedShiftMs = 0.0,
    this.sourceStartSample,
    this.sourceStopSampleExclusive,
    this.sourceSampleSpans = const <List<int>>[],
  });

  final List<List<double>> channelSamples;
  final double startSeconds;
  final double stopSeconds;
  final String label;
  final String kind;
  final double? anchorTimeSeconds;
  final double appliedShiftMs;
  final int? sourceStartSample;
  final int? sourceStopSampleExclusive;

  /// Original recording sample intervals, in materialized sample order.
  /// Retains timing through concatenated blocks and daughter segmentation.
  final List<List<int>> sourceSampleSpans;

  bool get isSourceWindow =>
      channelSamples.isEmpty &&
      sourceStartSample != null &&
      sourceStopSampleExclusive != null;

  List<double> get primaryChannel =>
      channelSamples.isEmpty ? const <double>[] : channelSamples.first;

  int get sampleCount {
    if (channelSamples.isNotEmpty) {
      return channelSamples.first.length;
    }
    if (sourceStartSample != null && sourceStopSampleExclusive != null) {
      return math.max(0, sourceStopSampleExclusive! - sourceStartSample!);
    }
    return 0;
  }

  SignalSegmentData copyWith({
    List<List<double>>? channelSamples,
    double? startSeconds,
    double? stopSeconds,
    String? label,
    String? kind,
    double? anchorTimeSeconds,
    bool clearAnchorTime = false,
    double? appliedShiftMs,
    int? sourceStartSample,
    int? sourceStopSampleExclusive,
    bool clearSourceWindow = false,
    List<List<int>>? sourceSampleSpans,
  }) {
    return SignalSegmentData(
      channelSamples: channelSamples ?? this.channelSamples,
      startSeconds: startSeconds ?? this.startSeconds,
      stopSeconds: stopSeconds ?? this.stopSeconds,
      label: label ?? this.label,
      kind: kind ?? this.kind,
      anchorTimeSeconds: clearAnchorTime
          ? null
          : (anchorTimeSeconds ?? this.anchorTimeSeconds),
      appliedShiftMs: appliedShiftMs ?? this.appliedShiftMs,
      sourceSampleSpans: sourceSampleSpans ?? this.sourceSampleSpans,
      sourceStartSample: clearSourceWindow
          ? null
          : (sourceStartSample ?? this.sourceStartSample),
      sourceStopSampleExclusive: clearSourceWindow
          ? null
          : (sourceStopSampleExclusive ?? this.sourceStopSampleExclusive),
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'channelSamples': channelSamples,
      'startSeconds': startSeconds,
      'stopSeconds': stopSeconds,
      'label': label,
      'kind': kind,
      'anchorTimeSeconds': anchorTimeSeconds,
      'appliedShiftMs': appliedShiftMs,
      'sourceSampleSpans': sourceSampleSpans,
      'sourceStartSample': sourceStartSample,
      'sourceStopSampleExclusive': sourceStopSampleExclusive,
    };
  }

  static SignalSegmentData fromJson(Map<String, dynamic> json) {
    return SignalSegmentData(
      channelSamples:
          (json['channelSamples'] as List<dynamic>? ?? const <dynamic>[])
              .map(
                (dynamic row) => (row as List<dynamic>)
                    .map((dynamic value) => (value as num).toDouble())
                    .toList(growable: false),
              )
              .toList(growable: false),
      startSeconds: (json['startSeconds'] as num?)?.toDouble() ?? 0.0,
      stopSeconds: (json['stopSeconds'] as num?)?.toDouble() ?? 0.0,
      label: json['label']?.toString() ?? '',
      kind: json['kind']?.toString() ?? 'segment',
      anchorTimeSeconds: (json['anchorTimeSeconds'] as num?)?.toDouble(),
      appliedShiftMs: (json['appliedShiftMs'] as num?)?.toDouble() ?? 0.0,
      sourceSampleSpans:
          (json['sourceSampleSpans'] as List<dynamic>? ?? const <dynamic>[])
              .map(
                (dynamic span) => (span as List<dynamic>)
                    .map((dynamic sample) => (sample as num).toInt())
                    .toList(growable: false),
              )
              .toList(growable: false),
      sourceStartSample: (json['sourceStartSample'] as num?)?.toInt(),
      sourceStopSampleExclusive: (json['sourceStopSampleExclusive'] as num?)
          ?.toInt(),
    );
  }
}

class SegmentedTimeSeriesData {
  const SegmentedTimeSeriesData({
    required this.segments,
    required this.sampleRate,
    this.channelLabels = const <String>[],
    this.source = '',
    this.sourceTimeSeries,
  });

  final List<SignalSegmentData> segments;
  final double sampleRate;
  final List<String> channelLabels;
  final String source;
  final TimeSeriesData? sourceTimeSeries;

  int get segmentCount => segments.length;

  int channelCountForSegment(SignalSegmentData segment) {
    if (segment.channelSamples.isNotEmpty) {
      return segment.channelSamples.length;
    }
    return sourceTimeSeries?.channelCount ?? channelLabels.length;
  }

  int sampleCountForSegment(SignalSegmentData segment) {
    if (segment.channelSamples.isNotEmpty) {
      return segment.sampleCount;
    }
    final int? start = segment.sourceStartSample;
    final int? stop = segment.sourceStopSampleExclusive;
    if (start == null || stop == null) {
      return 0;
    }
    return math.max(0, stop - start);
  }

  List<List<double>> channelSamplesForSegment(SignalSegmentData segment) {
    if (segment.channelSamples.isNotEmpty) {
      return segment.channelSamples;
    }
    final TimeSeriesData? sourceSeries = sourceTimeSeries;
    final int? start = segment.sourceStartSample;
    final int? stop = segment.sourceStopSampleExclusive;
    if (sourceSeries == null || start == null || stop == null) {
      return const <List<double>>[];
    }
    final int boundedStart = start.clamp(0, sourceSeries.sampleCount);
    final int boundedStop = stop.clamp(0, sourceSeries.sampleCount);
    if (boundedStop <= boundedStart) {
      return const <List<double>>[];
    }
    return sourceSeries.channels
        .map(
          (List<double> channel) => channel.sublist(boundedStart, boundedStop),
        )
        .toList(growable: false);
  }

  List<SignalSegmentData> materializedSegments() {
    return segments
        .map(
          (SignalSegmentData segment) => segment.channelSamples.isNotEmpty
              ? segment
              : segment.copyWith(
                  channelSamples: channelSamplesForSegment(segment),
                ),
        )
        .toList(growable: false);
  }

  SegmentedTimeSeriesData copyWith({
    List<SignalSegmentData>? segments,
    double? sampleRate,
    List<String>? channelLabels,
    String? source,
    TimeSeriesData? sourceTimeSeries,
    bool clearSourceTimeSeries = false,
  }) {
    return SegmentedTimeSeriesData(
      segments: segments ?? this.segments,
      sampleRate: sampleRate ?? this.sampleRate,
      channelLabels: channelLabels ?? this.channelLabels,
      source: source ?? this.source,
      sourceTimeSeries: clearSourceTimeSeries
          ? null
          : (sourceTimeSeries ?? this.sourceTimeSeries),
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'segments': segments
          .map(
            (SignalSegmentData segment) =>
                segment.channelSamples.isEmpty && sourceTimeSeries != null
                ? segment
                      .copyWith(
                        channelSamples: channelSamplesForSegment(segment),
                      )
                      .toJson()
                : segment.toJson(),
          )
          .toList(growable: false),
      'sampleRate': sampleRate,
      'channelLabels': channelLabels,
      'source': source,
    };
  }

  static SegmentedTimeSeriesData fromJson(Map<String, dynamic> json) {
    return SegmentedTimeSeriesData(
      segments: (json['segments'] as List<dynamic>? ?? const <dynamic>[])
          .whereType<Map<String, dynamic>>()
          .map(SignalSegmentData.fromJson)
          .toList(growable: false),
      sampleRate: (json['sampleRate'] as num?)?.toDouble() ?? 0.0,
      channelLabels:
          (json['channelLabels'] as List<dynamic>? ?? const <dynamic>[])
              .map((dynamic value) => value.toString())
              .toList(growable: false),
      source: json['source']?.toString() ?? '',
    );
  }
}

class FrequencySpectrumSegmentInfo {
  const FrequencySpectrumSegmentInfo({
    this.label = '',
    this.kind = '',
    this.startSeconds = 0.0,
    this.stopSeconds = 0.0,
  });

  final String label;
  final String kind;
  final double startSeconds;
  final double stopSeconds;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'label': label,
    'kind': kind,
    'startSeconds': startSeconds,
    'stopSeconds': stopSeconds,
  };

  static FrequencySpectrumSegmentInfo fromJson(Map<String, dynamic> json) {
    return FrequencySpectrumSegmentInfo(
      label: json['label']?.toString() ?? '',
      kind: json['kind']?.toString() ?? '',
      startSeconds: (json['startSeconds'] as num?)?.toDouble() ?? 0.0,
      stopSeconds: (json['stopSeconds'] as num?)?.toDouble() ?? 0.0,
    );
  }
}

class FrequencySpectrumData {
  const FrequencySpectrumData({
    required this.frequencies,
    required this.power,
    this.segmentPowers = const <List<double>>[],
    this.channelPowers = const <List<double>>[],
    this.channelSegmentPowers = const <List<List<double>>>[],
    this.channelLabels = const <String>[],
    this.segments = const <FrequencySpectrumSegmentInfo>[],
    this.segmentCount = 1,
    this.source = '',
  });

  final List<double> frequencies;
  final List<double> power;
  final List<List<double>> segmentPowers;
  final List<List<double>> channelPowers;
  final List<List<List<double>>> channelSegmentPowers;
  final List<String> channelLabels;
  final List<FrequencySpectrumSegmentInfo> segments;
  final int segmentCount;
  final String source;

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'frequencies': frequencies,
      'power': power,
      'segmentPowers': segmentPowers,
      'channelPowers': channelPowers,
      'channelSegmentPowers': channelSegmentPowers,
      'channelLabels': channelLabels,
      'segments': segments
          .map((FrequencySpectrumSegmentInfo segment) => segment.toJson())
          .toList(growable: false),
      'segmentCount': segmentCount,
      'source': source,
    };
  }

  static FrequencySpectrumData fromJson(Map<String, dynamic> json) {
    final List<List<double>> segmentPowers =
        (json['segmentPowers'] as List<dynamic>? ?? const <dynamic>[])
            .whereType<List<dynamic>>()
            .map(
              (List<dynamic> values) => values
                  .map((dynamic value) => (value as num).toDouble())
                  .toList(growable: false),
            )
            .toList(growable: false);
    return FrequencySpectrumData(
      frequencies: (json['frequencies'] as List<dynamic>? ?? const <dynamic>[])
          .map((dynamic value) => (value as num).toDouble())
          .toList(growable: false),
      power: (json['power'] as List<dynamic>? ?? const <dynamic>[])
          .map((dynamic value) => (value as num).toDouble())
          .toList(growable: false),
      segmentPowers: segmentPowers,
      channelPowers:
          (json['channelPowers'] as List<dynamic>? ?? const <dynamic>[])
              .whereType<List<dynamic>>()
              .map(
                (List<dynamic> values) => values
                    .map((dynamic value) => (value as num).toDouble())
                    .toList(growable: false),
              )
              .toList(growable: false),
      channelSegmentPowers:
          (json['channelSegmentPowers'] as List<dynamic>? ?? const <dynamic>[])
              .whereType<List<dynamic>>()
              .map(
                (List<dynamic> channel) => channel
                    .whereType<List<dynamic>>()
                    .map(
                      (List<dynamic> values) => values
                          .map((dynamic value) => (value as num).toDouble())
                          .toList(growable: false),
                    )
                    .toList(growable: false),
              )
              .toList(growable: false),
      segments: (json['segments'] as List<dynamic>? ?? const <dynamic>[])
          .whereType<Map<String, dynamic>>()
          .map(FrequencySpectrumSegmentInfo.fromJson)
          .toList(growable: false),
      channelLabels:
          (json['channelLabels'] as List<dynamic>? ?? const <dynamic>[])
              .map((dynamic value) => value.toString())
              .toList(growable: false),
      segmentCount: (json['segmentCount'] as num?)?.toInt() ?? 1,
      source: json['source']?.toString() ?? '',
    );
  }
}

class FooofPeakData {
  const FooofPeakData({
    required this.centerFrequencyHz,
    required this.amplitude,
    this.bandwidthHz = 0.0,
  });

  final double centerFrequencyHz;
  final double amplitude;
  final double bandwidthHz;

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'centerFrequencyHz': centerFrequencyHz,
      'amplitude': amplitude,
      'bandwidthHz': bandwidthHz,
    };
  }

  static FooofPeakData fromJson(Map<String, dynamic> json) {
    return FooofPeakData(
      centerFrequencyHz: (json['centerFrequencyHz'] as num?)?.toDouble() ?? 0.0,
      amplitude: (json['amplitude'] as num?)?.toDouble() ?? 0.0,
      bandwidthHz: (json['bandwidthHz'] as num?)?.toDouble() ?? 0.0,
    );
  }
}

class FooofResultData {
  const FooofResultData({
    required this.intercept,
    required this.exponent,
    required this.peaks,
    this.fitFrequencies = const <double>[],
    this.aperiodicFit = const <double>[],
    this.residual = const <double>[],
    this.source = '',
  });

  final double intercept;
  final double exponent;
  final List<FooofPeakData> peaks;
  final List<double> fitFrequencies;
  final List<double> aperiodicFit;
  final List<double> residual;
  final String source;

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'intercept': intercept,
      'exponent': exponent,
      'peaks': peaks
          .map((FooofPeakData peak) => peak.toJson())
          .toList(growable: false),
      'fitFrequencies': fitFrequencies,
      'aperiodicFit': aperiodicFit,
      'residual': residual,
      'source': source,
    };
  }

  static FooofResultData fromJson(Map<String, dynamic> json) {
    return FooofResultData(
      intercept: (json['intercept'] as num?)?.toDouble() ?? 0.0,
      exponent: (json['exponent'] as num?)?.toDouble() ?? 0.0,
      peaks: (json['peaks'] as List<dynamic>? ?? const <dynamic>[])
          .whereType<Map<String, dynamic>>()
          .map(FooofPeakData.fromJson)
          .toList(growable: false),
      fitFrequencies:
          (json['fitFrequencies'] as List<dynamic>? ?? const <dynamic>[])
              .map((dynamic value) => (value as num).toDouble())
              .toList(growable: false),
      aperiodicFit:
          (json['aperiodicFit'] as List<dynamic>? ?? const <dynamic>[])
              .map((dynamic value) => (value as num).toDouble())
              .toList(growable: false),
      residual: (json['residual'] as List<dynamic>? ?? const <dynamic>[])
          .map((dynamic value) => (value as num).toDouble())
          .toList(growable: false),
      source: json['source']?.toString() ?? '',
    );
  }
}

class FeatureTableData {
  const FeatureTableData({
    required this.columns,
    required this.rows,
    this.source = '',
  });

  final List<String> columns;
  final List<Map<String, String>> rows;
  final String source;

  String toCsv() {
    final StringBuffer buffer = StringBuffer();
    buffer.writeln(columns.map(_csvEscape).join(','));
    for (final Map<String, String> row in rows) {
      buffer.writeln(
        columns.map((String column) => _csvEscape(row[column] ?? '')).join(','),
      );
    }
    return buffer.toString();
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'columns': columns,
      'rows': rows,
      'source': source,
    };
  }

  static FeatureTableData fromJson(Map<String, dynamic> json) {
    return FeatureTableData(
      columns: (json['columns'] as List<dynamic>? ?? const <dynamic>[])
          .map((dynamic value) => value.toString())
          .toList(growable: false),
      rows: (json['rows'] as List<dynamic>? ?? const <dynamic>[])
          .map(
            (dynamic row) => Map<String, String>.from(
              (row as Map).map(
                (dynamic key, dynamic value) =>
                    MapEntry<String, String>(key.toString(), value.toString()),
              ),
            ),
          )
          .toList(growable: false),
      source: json['source']?.toString() ?? '',
    );
  }
}

class GaussianMixtureData {
  const GaussianMixtureData({
    required this.featureColumns,
    required this.assignments,
    required this.probabilities,
    required this.weights,
    required this.means,
    required this.variances,
    required this.converged,
    required this.iterationCount,
    required this.logLikelihood,
    required this.aic,
    required this.bic,
    required this.standardized,
    required this.normalizationMean,
    required this.normalizationScale,
    this.assessmentVariables = const <String>[],
    this.assessmentValues = const <String, List<String>>{},
    this.candidateModels = const <GaussianMixtureData>[],
    this.projection,
    this.source = '',
  });

  final List<String> featureColumns;
  final List<int> assignments;
  final List<List<double>> probabilities;
  final List<double> weights;
  final List<List<double>> means;
  final List<List<double>> variances;
  final bool converged;
  final int iterationCount;
  final double logLikelihood;
  final double aic;
  final double bic;
  final bool standardized;
  final List<double> normalizationMean;
  final List<double> normalizationScale;
  final List<String> assessmentVariables;
  final Map<String, List<String>> assessmentValues;
  final List<GaussianMixtureData> candidateModels;
  final GaussianMixtureProjectionData? projection;
  final String source;

  int get componentCount => weights.length;
  int get rowCount => assignments.length;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'featureColumns': featureColumns,
    'assignments': assignments,
    'probabilities': probabilities,
    'weights': weights,
    'means': means,
    'variances': variances,
    'converged': converged,
    'iterationCount': iterationCount,
    'logLikelihood': logLikelihood,
    'aic': aic,
    'bic': bic,
    'standardized': standardized,
    'normalizationMean': normalizationMean,
    'normalizationScale': normalizationScale,
    'assessmentVariables': assessmentVariables,
    'assessmentValues': assessmentValues,
    if (candidateModels.isNotEmpty)
      'candidateModels': candidateModels
          .map((GaussianMixtureData model) => model.toJson())
          .toList(growable: false),
    if (projection != null) 'projection': projection!.toJson(),
    'source': source,
  };

  static GaussianMixtureData fromJson(Map<String, dynamic> json) {
    List<double> vector(dynamic value) =>
        (value as List<dynamic>? ?? const <dynamic>[])
            .map((dynamic item) => (item as num).toDouble())
            .toList(growable: false);
    List<List<double>> matrix(dynamic value) =>
        (value as List<dynamic>? ?? const <dynamic>[])
            .map(vector)
            .toList(growable: false);

    return GaussianMixtureData(
      featureColumns:
          (json['featureColumns'] as List<dynamic>? ?? const <dynamic>[])
              .map((dynamic value) => value.toString())
              .toList(growable: false),
      assignments: (json['assignments'] as List<dynamic>? ?? const <dynamic>[])
          .map((dynamic value) => (value as num).toInt())
          .toList(growable: false),
      probabilities: matrix(json['probabilities']),
      weights: vector(json['weights']),
      means: matrix(json['means']),
      variances: matrix(json['variances']),
      converged: json['converged'] == true,
      iterationCount: (json['iterationCount'] as num?)?.toInt() ?? 0,
      logLikelihood: (json['logLikelihood'] as num?)?.toDouble() ?? 0.0,
      aic: (json['aic'] as num?)?.toDouble() ?? 0.0,
      bic: (json['bic'] as num?)?.toDouble() ?? 0.0,
      standardized: json['standardized'] == true,
      normalizationMean: vector(json['normalizationMean']),
      normalizationScale: vector(json['normalizationScale']),
      assessmentVariables:
          (json['assessmentVariables'] as List<dynamic>? ?? const <dynamic>[])
              .map((dynamic value) => value.toString())
              .toList(growable: false),
      assessmentValues:
          (json['assessmentValues'] as Map? ?? const <dynamic, dynamic>{}).map(
            (dynamic key, dynamic value) => MapEntry<String, List<String>>(
              key.toString(),
              (value as List<dynamic>? ?? const <dynamic>[])
                  .map((dynamic item) => item.toString())
                  .toList(growable: false),
            ),
          ),
      candidateModels:
          (json['candidateModels'] as List<dynamic>? ?? const <dynamic>[])
              .whereType<Map>()
              .map(
                (Map value) => GaussianMixtureData.fromJson(
                  Map<String, dynamic>.from(value),
                ),
              )
              .toList(growable: false),
      projection: json['projection'] is Map
          ? GaussianMixtureProjectionData.fromJson(
              Map<String, dynamic>.from(json['projection'] as Map),
            )
          : null,
      source: json['source']?.toString() ?? '',
    );
  }
}

class GaussianMixtureProjectionData {
  const GaussianMixtureProjectionData({
    required this.observations,
    required this.componentMeans,
    required this.componentCovariances,
    required this.explainedVarianceRatios,
  });

  final List<List<double>> observations;
  final List<List<double>> componentMeans;
  final List<List<List<double>>> componentCovariances;
  final List<double> explainedVarianceRatios;

  int get dimensionCount => explainedVarianceRatios.length;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'observations': observations,
    'componentMeans': componentMeans,
    'componentCovariances': componentCovariances,
    'explainedVarianceRatios': explainedVarianceRatios,
  };

  static GaussianMixtureProjectionData fromJson(Map<String, dynamic> json) {
    List<double> vector(dynamic value) =>
        (value as List<dynamic>? ?? const <dynamic>[])
            .map((dynamic item) => (item as num).toDouble())
            .toList(growable: false);
    List<List<double>> matrix(dynamic value) =>
        (value as List<dynamic>? ?? const <dynamic>[])
            .map(vector)
            .toList(growable: false);

    return GaussianMixtureProjectionData(
      observations: matrix(json['observations']),
      componentMeans: matrix(json['componentMeans']),
      componentCovariances:
          (json['componentCovariances'] as List<dynamic>? ?? const <dynamic>[])
              .map(matrix)
              .toList(growable: false),
      explainedVarianceRatios: vector(json['explainedVarianceRatios']),
    );
  }
}

class BridgeEpochFrameData {
  const BridgeEpochFrameData({
    required this.epochIndex,
    required this.startSample,
    required this.endSampleExclusive,
    required this.pairValues,
    this.pairElectricalDistances = const <double>[],
  });

  final int epochIndex;
  final int startSample;
  final int endSampleExclusive;
  final List<double> pairValues;
  final List<double> pairElectricalDistances;

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'epochIndex': epochIndex,
      'startSample': startSample,
      'endSampleExclusive': endSampleExclusive,
      'pairValues': pairValues,
      'pairElectricalDistances': pairElectricalDistances,
    };
  }

  static BridgeEpochFrameData fromJson(Map<String, dynamic> json) {
    return BridgeEpochFrameData(
      epochIndex: (json['epochIndex'] as num?)?.toInt() ?? 0,
      startSample: (json['startSample'] as num?)?.toInt() ?? 0,
      endSampleExclusive: (json['endSampleExclusive'] as num?)?.toInt() ?? 0,
      pairValues: (json['pairValues'] as List<dynamic>? ?? const <dynamic>[])
          .map((dynamic value) => (value as num).toDouble())
          .toList(growable: false),
      pairElectricalDistances:
          (json['pairElectricalDistances'] as List<dynamic>? ??
                  const <dynamic>[])
              .map((dynamic value) => (value as num).toDouble())
              .toList(growable: false),
    );
  }
}

class BridgeDetectionData {
  const BridgeDetectionData({
    required this.channelLabels,
    required this.epochSampleCount,
    required this.intervalSampleCount,
    required this.sampleRate,
    required this.frames,
    required this.distanceNormalizedPairs,
    this.electricalDistanceScale = 0,
    this.distributionElectricalDistances = const <double>[],
    this.distributionCounts = const <double>[],
    this.distributionPeak,
    this.electricalDistanceCutoff,
    this.pairBelowCutoffFractions = const <double>[],
    this.bridgedPairs = const <bool>[],
    this.channelCoordinates = const <String, ChannelCoordinate>{},
    this.source = '',
  });

  final List<String> channelLabels;
  final int epochSampleCount;
  final int intervalSampleCount;
  final double sampleRate;
  final List<BridgeEpochFrameData> frames;
  final List<bool> distanceNormalizedPairs;
  final double electricalDistanceScale;
  final List<double> distributionElectricalDistances;
  final List<double> distributionCounts;
  final double? distributionPeak;
  final double? electricalDistanceCutoff;
  final List<double> pairBelowCutoffFractions;
  final List<bool> bridgedPairs;
  final Map<String, ChannelCoordinate> channelCoordinates;
  final String source;

  int get frameCount => frames.length;
  int get channelCount => channelLabels.length;
  int get pairCount =>
      channelCount < 2 ? 0 : (channelCount * (channelCount - 1)) ~/ 2;
  int get valueCount => frames.fold<int>(
    0,
    (int total, BridgeEpochFrameData frame) => total + frame.pairValues.length,
  );

  double get epochSeconds =>
      sampleRate <= 0 ? 0 : epochSampleCount / sampleRate;
  double get intervalSeconds =>
      sampleRate <= 0 ? 0 : intervalSampleCount / sampleRate;

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'channelLabels': channelLabels,
      'epochSampleCount': epochSampleCount,
      'intervalSampleCount': intervalSampleCount,
      'sampleRate': sampleRate,
      'frames': frames
          .map((BridgeEpochFrameData frame) => frame.toJson())
          .toList(growable: false),
      'distanceNormalizedPairs': distanceNormalizedPairs,
      'electricalDistanceScale': electricalDistanceScale,
      'distributionElectricalDistances': distributionElectricalDistances,
      'distributionCounts': distributionCounts,
      'distributionPeak': distributionPeak,
      'electricalDistanceCutoff': electricalDistanceCutoff,
      'pairBelowCutoffFractions': pairBelowCutoffFractions,
      'bridgedPairs': bridgedPairs,
      'channelCoordinates': channelCoordinates.map(
        (String label, ChannelCoordinate coordinate) =>
            MapEntry<String, dynamic>(label, coordinate.toJson()),
      ),
      'source': source,
    };
  }

  static BridgeDetectionData fromJson(Map<String, dynamic> json) {
    return BridgeDetectionData(
      channelLabels:
          (json['channelLabels'] as List<dynamic>? ?? const <dynamic>[])
              .map((dynamic value) => value.toString())
              .toList(growable: false),
      epochSampleCount: (json['epochSampleCount'] as num?)?.toInt() ?? 0,
      intervalSampleCount: (json['intervalSampleCount'] as num?)?.toInt() ?? 0,
      sampleRate: (json['sampleRate'] as num?)?.toDouble() ?? 0.0,
      frames: (json['frames'] as List<dynamic>? ?? const <dynamic>[])
          .whereType<Map<String, dynamic>>()
          .map(BridgeEpochFrameData.fromJson)
          .toList(growable: false),
      distanceNormalizedPairs:
          (json['distanceNormalizedPairs'] as List<dynamic>? ??
                  const <dynamic>[])
              .map((dynamic value) => value == true)
              .toList(growable: false),
      electricalDistanceScale:
          (json['electricalDistanceScale'] as num?)?.toDouble() ?? 0.0,
      distributionElectricalDistances:
          (json['distributionElectricalDistances'] as List<dynamic>? ??
                  const <dynamic>[])
              .map((dynamic value) => (value as num).toDouble())
              .toList(growable: false),
      distributionCounts:
          (json['distributionCounts'] as List<dynamic>? ?? const <dynamic>[])
              .map((dynamic value) => (value as num).toDouble())
              .toList(growable: false),
      distributionPeak: (json['distributionPeak'] as num?)?.toDouble(),
      electricalDistanceCutoff: (json['electricalDistanceCutoff'] as num?)
          ?.toDouble(),
      pairBelowCutoffFractions:
          (json['pairBelowCutoffFractions'] as List<dynamic>? ??
                  const <dynamic>[])
              .map((dynamic value) => (value as num).toDouble())
              .toList(growable: false),
      bridgedPairs:
          (json['bridgedPairs'] as List<dynamic>? ?? const <dynamic>[])
              .map((dynamic value) => value == true)
              .toList(growable: false),
      channelCoordinates:
          (json['channelCoordinates'] as Map? ?? const <String, dynamic>{})
              .map<String, ChannelCoordinate>((dynamic key, dynamic value) {
                return MapEntry<String, ChannelCoordinate>(
                  key.toString(),
                  ChannelCoordinate.fromJson(
                    Map<String, dynamic>.from(
                      value as Map? ?? const <String, dynamic>{},
                    ),
                  ),
                );
              }),
      source: json['source']?.toString() ?? '',
    );
  }
}

String _csvEscape(String value) {
  if (!value.contains(',') && !value.contains('"') && !value.contains('\n')) {
    return value;
  }
  return '"${value.replaceAll('"', '""')}"';
}

class TimeFrequencyData {
  const TimeFrequencyData({
    required this.times,
    required this.frequencies,
    required this.powerMatrix,
    this.channelPowerMatrices = const <List<List<double>>>[],
    this.channelLabels = const <String>[],
    this.source = '',
  });

  final List<double> times;
  final List<double> frequencies;
  final List<List<double>> powerMatrix;
  final List<List<List<double>>> channelPowerMatrices;
  final List<String> channelLabels;
  final String source;

  int get channelCount => channelPowerMatrices.isEmpty
      ? (powerMatrix.isEmpty ? 0 : 1)
      : channelPowerMatrices.length;

  List<List<double>> powerForChannel(int index) {
    if (channelPowerMatrices.isEmpty) return powerMatrix;
    return channelPowerMatrices[index.clamp(
      0,
      channelPowerMatrices.length - 1,
    )];
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'times': times,
      'frequencies': frequencies,
      'powerMatrix': powerMatrix,
      'channelPowerMatrices': channelPowerMatrices,
      'channelLabels': channelLabels,
      'source': source,
    };
  }

  static TimeFrequencyData fromJson(Map<String, dynamic> json) {
    return TimeFrequencyData(
      times: (json['times'] as List<dynamic>? ?? const <dynamic>[])
          .map((dynamic value) => (value as num).toDouble())
          .toList(growable: false),
      frequencies: (json['frequencies'] as List<dynamic>? ?? const <dynamic>[])
          .map((dynamic value) => (value as num).toDouble())
          .toList(growable: false),
      powerMatrix: (json['powerMatrix'] as List<dynamic>? ?? const <dynamic>[])
          .map(
            (dynamic row) => (row as List<dynamic>)
                .map((dynamic value) => (value as num).toDouble())
                .toList(growable: false),
          )
          .toList(growable: false),
      channelPowerMatrices:
          (json['channelPowerMatrices'] as List<dynamic>? ?? const <dynamic>[])
              .map(
                (dynamic matrix) => (matrix as List<dynamic>)
                    .map(
                      (dynamic row) => (row as List<dynamic>)
                          .map((dynamic value) => (value as num).toDouble())
                          .toList(growable: false),
                    )
                    .toList(growable: false),
              )
              .toList(growable: false),
      channelLabels:
          (json['channelLabels'] as List<dynamic>? ?? const <dynamic>[])
              .map((dynamic value) => value.toString())
              .toList(growable: false),
      source: json['source']?.toString() ?? '',
    );
  }
}

class MatrixTransformationData {
  const MatrixTransformationData({
    required this.matrix,
    this.unmixingMatrix = const <List<double>>[],
    this.mixingMatrix = const <List<double>>[],
    this.whiteningMatrix = const <List<double>>[],
    this.dewhiteningMatrix = const <List<double>>[],
    this.channelMeans = const <double>[],
    this.originalChannelLabels = const <String>[],
    this.sourceChannelLabels = const <String>[],
    this.selectedChannelIndices = const <int>[],
    this.originalSampleRate = 0.0,
    this.originalChannelCoordinates = const <String, ChannelCoordinate>{},
    this.originalImpedanceData,
    this.componentLabels = const <String>[],
    this.componentEnergies = const <double>[],
    this.generalizedEigenvalues = const <double>[],
    this.componentMaps = const <List<double>>[],
    this.algorithm = '',
    this.converged,
    this.iterationCount = 0,
    this.numericalRank = 0,
    this.tolerance = 0.0,
    this.maxIterations = 0,
    this.seed = 0,
    this.fitScope = 'whole',
    this.fitSampleCount = 0,
    this.fitMarkerLabels = const <String>[],
    this.source = '',
  });

  /// Legacy transform matrix. For ICA this is the unmixing matrix.
  final List<List<double>> matrix;
  final List<List<double>> unmixingMatrix;
  final List<List<double>> mixingMatrix;
  final List<List<double>> whiteningMatrix;
  final List<List<double>> dewhiteningMatrix;
  final List<double> channelMeans;

  /// Channels included in the learned transform, in matrix column order.
  final List<String> originalChannelLabels;

  /// Full channel schema of the recording used to fit the transform.
  final List<String> sourceChannelLabels;
  final List<int> selectedChannelIndices;
  final double originalSampleRate;
  final Map<String, ChannelCoordinate> originalChannelCoordinates;
  final ImpedanceData? originalImpedanceData;
  final List<String> componentLabels;
  final List<double> componentEnergies;
  final List<double> generalizedEigenvalues;
  final List<List<double>> componentMaps;
  final String algorithm;
  final bool? converged;
  final int iterationCount;
  final int numericalRank;
  final double tolerance;
  final int maxIterations;
  final int seed;
  final String fitScope;
  final int fitSampleCount;
  final List<String> fitMarkerLabels;
  final String source;

  int get componentCount => componentLabels.isNotEmpty
      ? componentLabels.length
      : (unmixingMatrix.isNotEmpty ? unmixingMatrix.length : matrix.length);

  bool matchesComponentActivations(TimeSeriesData timeSeries) {
    if (timeSeries.channelCount != componentCount) {
      return false;
    }
    return componentLabels.isEmpty ||
        _labelsMatchExactly(timeSeries.channelLabels, componentLabels);
  }

  String? sensorCompatibilityError(TimeSeriesData timeSeries) {
    final List<String> expectedSourceLabels = sourceChannelLabels.isNotEmpty
        ? sourceChannelLabels
        : originalChannelLabels;
    final int fittedChannelCount = originalChannelLabels.length;
    if (fittedChannelCount == 0 || unmixingMatrix.isEmpty) {
      return 'The ICA transform does not identify its original sensor channels.';
    }
    if (timeSeries.channelCount != expectedSourceLabels.length) {
      return 'ICA expects ${expectedSourceLabels.length} sensor channels, but the selected data has ${timeSeries.channelCount}.';
    }
    if (!_labelsMatchExactly(timeSeries.channelLabels, expectedSourceLabels)) {
      return 'ICA sensor labels and order must exactly match ${expectedSourceLabels.join(', ')}.';
    }
    if (originalSampleRate > 0 &&
        (timeSeries.sampleRate - originalSampleRate).abs() > 1.0e-9) {
      return 'ICA expects ${originalSampleRate.toStringAsFixed(3)} Hz data, but the selected data is ${timeSeries.sampleRate.toStringAsFixed(3)} Hz.';
    }
    final List<int> channelIndices = resolvedSelectedChannelIndices;
    if (channelIndices.length != fittedChannelCount ||
        channelIndices.any(
          (int index) => index < 0 || index >= expectedSourceLabels.length,
        ) ||
        channelMeans.length != fittedChannelCount ||
        unmixingMatrix.any(
          (List<double> row) => row.length != fittedChannelCount,
        )) {
      return 'The ICA transform dimensions do not match its sensor metadata.';
    }
    return null;
  }

  List<List<double>> transformSensorChannels(TimeSeriesData timeSeries) {
    final String? compatibilityError = sensorCompatibilityError(timeSeries);
    if (compatibilityError != null) {
      throw ArgumentError(compatibilityError);
    }
    final List<int> channelIndices = resolvedSelectedChannelIndices;
    final List<List<double>> channels = channelIndices
        .map((int index) => timeSeries.channels[index])
        .toList(growable: false);
    final int sampleCount = channels.first.length;
    if (channels.any((List<double> channel) => channel.length != sampleCount)) {
      throw ArgumentError('All ICA input channels must have equal lengths.');
    }
    return List<List<double>>.generate(unmixingMatrix.length, (int component) {
      return List<double>.generate(sampleCount, (int sample) {
        double activation = 0.0;
        for (int channel = 0; channel < channels.length; channel++) {
          activation +=
              unmixingMatrix[component][channel] *
              (channels[channel][sample] - channelMeans[channel]);
        }
        return activation;
      }, growable: false);
    }, growable: false);
  }

  List<int> get resolvedSelectedChannelIndices {
    if (selectedChannelIndices.length == originalChannelLabels.length &&
        selectedChannelIndices.every((int index) => index >= 0)) {
      return selectedChannelIndices;
    }
    final List<String> sourceLabels = sourceChannelLabels.isNotEmpty
        ? sourceChannelLabels
        : originalChannelLabels;
    return originalChannelLabels
        .map(sourceLabels.indexOf)
        .toList(growable: false);
  }

  List<List<double>> reconstructSensorChannels(
    List<List<double>> componentActivations, {
    Set<int> excludedComponents = const <int>{},
  }) {
    if (mixingMatrix.isEmpty || channelMeans.length != mixingMatrix.length) {
      throw StateError(
        'The transformation does not contain ICA reconstruction data.',
      );
    }
    final int components = mixingMatrix.first.length;
    if (componentActivations.length != components ||
        componentActivations.isEmpty) {
      throw ArgumentError(
        'Component activations do not match the ICA mixing matrix.',
      );
    }
    final int sampleCount = componentActivations.first.length;
    if (componentActivations.any(
      (List<double> values) => values.length != sampleCount,
    )) {
      throw ArgumentError(
        'All component activation channels must have equal lengths.',
      );
    }
    return List<List<double>>.generate(mixingMatrix.length, (int channel) {
      return List<double>.generate(sampleCount, (int sample) {
        double value = channelMeans[channel];
        for (int component = 0; component < components; component++) {
          if (!excludedComponents.contains(component)) {
            value +=
                mixingMatrix[channel][component] *
                componentActivations[component][sample];
          }
        }
        return value;
      }, growable: false);
    }, growable: false);
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'matrix': matrix,
      'unmixingMatrix': unmixingMatrix,
      'mixingMatrix': mixingMatrix,
      'whiteningMatrix': whiteningMatrix,
      'dewhiteningMatrix': dewhiteningMatrix,
      'channelMeans': channelMeans,
      'originalChannelLabels': originalChannelLabels,
      'sourceChannelLabels': sourceChannelLabels,
      'selectedChannelIndices': selectedChannelIndices,
      'originalSampleRate': originalSampleRate,
      'originalChannelCoordinates': originalChannelCoordinates.map(
        (String key, ChannelCoordinate value) =>
            MapEntry<String, dynamic>(key, value.toJson()),
      ),
      if (originalImpedanceData != null)
        'originalImpedanceData': originalImpedanceData!.toJson(),
      'componentLabels': componentLabels,
      'componentEnergies': componentEnergies,
      'generalizedEigenvalues': generalizedEigenvalues,
      'componentMaps': componentMaps,
      'algorithm': algorithm,
      if (converged != null) 'converged': converged,
      'iterationCount': iterationCount,
      'numericalRank': numericalRank,
      'tolerance': tolerance,
      'maxIterations': maxIterations,
      'seed': seed,
      'fitScope': fitScope,
      'fitSampleCount': fitSampleCount,
      'fitMarkerLabels': fitMarkerLabels,
      'source': source,
    };
  }

  static MatrixTransformationData fromJson(Map<String, dynamic> json) {
    List<List<double>> matrixFrom(String key) {
      return (json[key] as List<dynamic>? ?? const <dynamic>[])
          .map(
            (dynamic row) => (row as List<dynamic>)
                .map((dynamic value) => (value as num).toDouble())
                .toList(growable: false),
          )
          .toList(growable: false);
    }

    final List<List<double>> legacyMatrix = matrixFrom('matrix');
    final List<List<double>> unmixing = matrixFrom('unmixingMatrix');
    return MatrixTransformationData(
      matrix: legacyMatrix.isNotEmpty ? legacyMatrix : unmixing,
      unmixingMatrix: unmixing.isNotEmpty ? unmixing : legacyMatrix,
      mixingMatrix: matrixFrom('mixingMatrix'),
      whiteningMatrix: matrixFrom('whiteningMatrix'),
      dewhiteningMatrix: matrixFrom('dewhiteningMatrix'),
      channelMeans:
          (json['channelMeans'] as List<dynamic>? ?? const <dynamic>[])
              .map((dynamic value) => (value as num).toDouble())
              .toList(growable: false),
      originalChannelLabels:
          (json['originalChannelLabels'] as List<dynamic>? ?? const <dynamic>[])
              .map((dynamic value) => value.toString())
              .toList(growable: false),
      sourceChannelLabels:
          (json['sourceChannelLabels'] as List<dynamic>? ?? const <dynamic>[])
              .map((dynamic value) => value.toString())
              .toList(growable: false),
      selectedChannelIndices:
          (json['selectedChannelIndices'] as List<dynamic>? ??
                  const <dynamic>[])
              .whereType<num>()
              .map((num value) => value.toInt())
              .toList(growable: false),
      originalSampleRate:
          (json['originalSampleRate'] as num?)?.toDouble() ?? 0.0,
      originalChannelCoordinates:
          (json['originalChannelCoordinates'] as Map? ??
                  const <String, dynamic>{})
              .map<String, ChannelCoordinate>((dynamic key, dynamic value) {
                return MapEntry<String, ChannelCoordinate>(
                  key.toString(),
                  ChannelCoordinate.fromJson(
                    Map<String, dynamic>.from(value as Map),
                  ),
                );
              }),
      originalImpedanceData: ImpedanceData.fromJsonOrNull(
        json['originalImpedanceData'],
      ),
      componentLabels:
          (json['componentLabels'] as List<dynamic>? ?? const <dynamic>[])
              .map((dynamic value) => value.toString())
              .toList(growable: false),
      componentEnergies:
          (json['componentEnergies'] as List<dynamic>? ?? const <dynamic>[])
              .map((dynamic value) => (value as num).toDouble())
              .toList(growable: false),
      generalizedEigenvalues:
          (json['generalizedEigenvalues'] as List<dynamic>? ??
                  const <dynamic>[])
              .map((dynamic value) => (value as num).toDouble())
              .toList(growable: false),
      componentMaps: matrixFrom('componentMaps'),
      algorithm: json['algorithm']?.toString() ?? '',
      converged: json.containsKey('converged')
          ? json['converged'] == true
          : null,
      iterationCount: (json['iterationCount'] as num?)?.toInt() ?? 0,
      numericalRank: (json['numericalRank'] as num?)?.toInt() ?? 0,
      tolerance: (json['tolerance'] as num?)?.toDouble() ?? 0.0,
      maxIterations: (json['maxIterations'] as num?)?.toInt() ?? 0,
      seed: (json['seed'] as num?)?.toInt() ?? 0,
      fitScope: json['fitScope']?.toString() ?? 'whole',
      fitSampleCount: (json['fitSampleCount'] as num?)?.toInt() ?? 0,
      fitMarkerLabels:
          (json['fitMarkerLabels'] as List<dynamic>? ?? const <dynamic>[])
              .map((dynamic value) => value.toString())
              .toList(growable: false),
      source: json['source']?.toString() ?? '',
    );
  }
}

bool _labelsMatchExactly(List<String> left, List<String> right) {
  if (left.length != right.length) {
    return false;
  }
  for (int index = 0; index < left.length; index++) {
    if (left[index] != right[index]) {
      return false;
    }
  }
  return true;
}
