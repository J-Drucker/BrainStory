import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../model/data_artifacts.dart';
import '../model/dataset.dart';
import '../model/packed_integer_channel.dart';
import '../platform/ant_cnt_import.dart';
import '../platform/file_readers.dart';
import 'node_type.dart';
import 'channel_coordinates_node.dart';

class ParsedSignalData {
  const ParsedSignalData({
    required this.channelSamples,
    required this.sampleRate,
    required this.channelLabels,
    required this.sourceDescription,
    this.markers = const <TimeMarker>[],
    this.impedanceData,
    this.channelCoordinates = const <String, ChannelCoordinate>{},
  });

  final List<List<double>> channelSamples;
  final double sampleRate;
  final List<String> channelLabels;
  final String sourceDescription;
  final List<TimeMarker> markers;
  final ImpedanceData? impedanceData;
  final Map<String, ChannelCoordinate> channelCoordinates;

  List<double> get samples =>
      channelSamples.isEmpty ? const <double>[] : channelSamples.first;
}

class ImportNodeType extends NodeType {
  @override
  String get title => 'Import';

  @override
  String get helpText =>
      'Choose which datasets this import node should expose. CSV, TSV, '
      'whitespace-delimited text, EDF, ANT Neuro .cnt, BrainVision '
      '(.vhdr/.eeg/.vmrk), and EEGLAB .set/.fdt pairs are supported. ANT CNT '
      'imports use BrainStory\'s bundled native LIBEEP reader and preserve '
      'markers and impedance measurements. For BrainVision imports, select '
      'the .vhdr file and BrainStory will use the sibling .eeg and .vmrk '
      'automatically. In the web app, choose the folder containing one or '
      'more .vhdr datasets. For EEGLAB imports, select either file from the pair; '
      'BrainStory will normalize to the .set metadata file and use the sibling '
      '.fdt automatically. BrainStory infers timing when possible and falls '
      'back to its internal default when necessary. Multi-channel text tables '
      'and EDF channel sets are preserved. Match file retains the stored '
      'integer width for EDF and integer BrainVision. Auto (lossless) packs '
      'each of those channels using its observed code range. Other sources '
      'retain their decoded precision in either mode.';

  @override
  NodeCategory get category => NodeCategory.import;

  @override
  NodeStoragePolicy get defaultStoragePolicy => NodeStoragePolicy.preferDisk;

  @override
  String get subcategory => 'Subcategory 1';

  @override
  Map<String, dynamic> get defaultParams => {
    'selectedDatasetIds': <String>[],
    'sampleRateHz': 256.0,
    'datasetAliases': <String, dynamic>{},
    'bitDepth': 'match',
  };

  @override
  List<PortSpec> get inputs => const [];

  @override
  List<PortSpec> get outputs => const [
    PortSpec(name: 'signal', type: PortType.signal),
  ];

  @override
  NodeParameterChangeImpact parameterChangeImpact(
    Map<String, dynamic> previousParams,
    Map<String, dynamic> nextParams,
    Dataset dataset,
  ) {
    final Map<String, dynamic> previousComputationParams =
        Map<String, dynamic>.from(previousParams)..remove('datasetAliases');
    final Map<String, dynamic> nextComputationParams =
        Map<String, dynamic>.from(nextParams)..remove('datasetAliases');
    if (super.parameterChangeImpact(
          previousComputationParams,
          nextComputationParams,
          dataset,
        ) ==
        NodeParameterChangeImpact.computation) {
      return NodeParameterChangeImpact.computation;
    }
    return resolvedDatasetLabel(previousParams, dataset) ==
            resolvedDatasetLabel(nextParams, dataset)
        ? NodeParameterChangeImpact.none
        : NodeParameterChangeImpact.metadataOnly;
  }

  @override
  void applyMetadataOnlyParams(
    Map<String, dynamic> previousParams,
    Map<String, dynamic> nextParams,
    Dataset dataset,
  ) {
    dataset.label = resolvedDatasetLabel(nextParams, dataset);
  }

  @override
  Widget buildBody(
    Map<String, dynamic> params, {
    required Map<String, Dataset> datasets,
    required void Function(void Function()) setState,
  }) {
    final List<MapEntry<String, Dataset>> entries = datasets.entries.toList()
      ..sort((a, b) => a.value.label.compareTo(b.value.label));
    params.putIfAbsent('datasetAliases', () => <String, dynamic>{});
    params.putIfAbsent('bitDepth', () => 'match');
    final Map<String, dynamic> aliases = Map<String, dynamic>.from(
      params['datasetAliases'] as Map? ?? <String, dynamic>{},
    );

    return SizedBox(
      height: 210,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          NodeParamDropdownField<String>(
            params: params,
            paramKey: 'bitDepth',
            labelText: 'Bit depth',
            options: const [
              NodeDropdownOption(value: 'match', label: 'Match file'),
              NodeDropdownOption(value: 'auto', label: 'Auto (lossless)'),
            ],
          ),
          Expanded(
            child: entries.isEmpty
                ? const Center(child: Text('No datasets opened yet.'))
                : Column(
                    children: <Widget>[
                      const _DatasetAliasHeader(),
                      const Divider(height: 12),
                      Expanded(
                        child: ListView.separated(
                          itemCount: entries.length,
                          separatorBuilder: (_, __) =>
                              const Divider(height: 12),
                          itemBuilder: (BuildContext context, int index) {
                            final Dataset dataset = entries[index].value;
                            return _DatasetAliasField(
                              key: ValueKey<String>(dataset.id),
                              sourceName: datasetSourceName(dataset),
                              currentValue:
                                  aliases[dataset.id]?.toString() ??
                                  dataset.label,
                              rename: aliases.containsKey(dataset.id),
                              onChanged: (String value) {
                                final Map<String, dynamic> nextAliases =
                                    Map<String, dynamic>.from(
                                      params['datasetAliases'] as Map? ??
                                          <String, dynamic>{},
                                    );
                                nextAliases[dataset.id] = value;
                                params['datasetAliases'] = nextAliases;
                              },
                              onRenameChanged: (bool rename, String value) {
                                final Map<String, dynamic> nextAliases =
                                    Map<String, dynamic>.from(
                                      params['datasetAliases'] as Map? ??
                                          <String, dynamic>{},
                                    );
                                if (rename) {
                                  nextAliases[dataset.id] = value;
                                } else {
                                  nextAliases.remove(dataset.id);
                                }
                                params['datasetAliases'] = nextAliases;
                                setState(() {});
                              },
                            );
                          },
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
    final double fallbackSampleRate =
        (params['sampleRateHz'] as num?)?.toDouble() ?? 256.0;

    final ParsedSignalData parsed = await loadDatasetSignal(
      dataset.path,
      fallbackSampleRate: fallbackSampleRate,
      autoPackIntegerChannels: params['bitDepth'] == 'auto',
      fileBytes: dataset.sourceBytes,
      sourceDescription: dataset.path.isNotEmpty ? dataset.path : dataset.label,
    );

    dataset.loaded = true;
    dataset.timeSeries =
        await ChannelCoordinatesNodeType.attachMissingStandardCoordinates(
          TimeSeriesData(
            channelSamples: parsed.channelSamples,
            sampleRate: parsed.sampleRate,
            channelLabels: parsed.channelLabels,
            channelCoordinates: parsed.channelCoordinates,
            impedanceData: parsed.impedanceData,
            markers: parsed.markers,
            source: parsed.sourceDescription,
          ),
        );
  }

  static void applyDatasetAliases(
    Map<String, dynamic> params,
    Iterable<Dataset> datasets,
  ) {
    for (final Dataset dataset in datasets) {
      dataset.label = resolvedDatasetLabel(params, dataset);
    }
  }

  static String resolvedDatasetLabel(
    Map<String, dynamic> params,
    Dataset dataset,
  ) {
    final Map<String, dynamic> aliases = Map<String, dynamic>.from(
      params['datasetAliases'] as Map? ?? const <String, dynamic>{},
    );
    final String alias = aliases[dataset.id]?.toString().trim() ?? '';
    return alias.isEmpty ? datasetSourceName(dataset) : alias;
  }
}

String datasetSourceName(Dataset dataset) {
  final String stored = dataset.ram['source.filename']?.toString().trim() ?? '';
  if (stored.isNotEmpty) {
    return stored;
  }

  final String path = dataset.path.trim();
  if (path.isNotEmpty) {
    final String normalized = path.replaceAll('\\', '/');
    final int slashIndex = normalized.lastIndexOf('/');
    return slashIndex >= 0 ? normalized.substring(slashIndex + 1) : normalized;
  }

  return dataset.label.trim().isEmpty ? 'Dataset' : dataset.label.trim();
}

String eeglabMetadataPathForSelection(String path) {
  final String trimmed = path.trim();
  if (trimmed.isEmpty) {
    return trimmed;
  }
  final String normalized = _normalizePathLike(trimmed);
  final String lower = normalized.toLowerCase();
  if (!lower.endsWith('.fdt')) {
    return normalized;
  }
  return '${normalized.substring(0, normalized.length - 4)}.set';
}

String brainVisionHeaderPathForSelection(String path) {
  final String trimmed = path.trim();
  if (trimmed.isEmpty) {
    return trimmed;
  }
  final String normalized = _normalizePathLike(trimmed);
  final String lower = normalized.toLowerCase();
  if (lower.endsWith('.eeg') || lower.endsWith('.vmrk')) {
    return '${normalized.substring(0, normalized.length - 4)}.vhdr';
  }
  return normalized;
}

Future<ParsedSignalData> loadDatasetSignal(
  String path, {
  required double fallbackSampleRate,
  Uint8List? fileBytes,
  String? sourceDescription,
  bool? autoPackIntegerChannels,
}) async {
  final String normalizedPath = brainVisionHeaderPathForSelection(
    eeglabMetadataPathForSelection(path),
  );
  final String resolvedSourceDescription =
      sourceDescription ??
      (normalizedPath.isEmpty ? 'synthetic' : normalizedPath);
  final String normalizedSourceDescription = brainVisionHeaderPathForSelection(
    eeglabMetadataPathForSelection(resolvedSourceDescription),
  );

  if ((normalizedPath.isEmpty && fileBytes == null) ||
      normalizedSourceDescription == 'synthetic') {
    return _syntheticSignal(fallbackSampleRate);
  }

  final String lowerPath = normalizedSourceDescription.toLowerCase();
  if (lowerPath.endsWith('.edf')) {
    final Uint8List bytes =
        fileBytes ?? await readBytesFromPath(normalizedPath);
    return parseEdfBytes(
      bytes,
      sourceDescription: normalizedSourceDescription,
      autoPackIntegerChannels: autoPackIntegerChannels,
    );
  }
  if (lowerPath.endsWith('.cnt')) {
    if (normalizedPath.isEmpty && fileBytes == null) {
      throw const FormatException(
        'ANT CNT import requires a local path or uploaded file bytes.',
      );
    }
    final AntCntImportData imported = await readAntCnt(
      path: normalizedPath,
      bytes: fileBytes,
      filename: normalizedSourceDescription.split('/').last,
    );
    return ParsedSignalData(
      channelSamples: imported.channelSamples,
      sampleRate: imported.sampleRate,
      channelLabels: imported.channelLabels,
      sourceDescription: imported.sourceDescription,
      markers: imported.markers,
      impedanceData: imported.impedanceData,
    );
  }
  if (lowerPath.endsWith('.set')) {
    final Uint8List bytes =
        fileBytes ?? await readBytesFromPath(normalizedPath);
    final ParsedEeglabSetData parsedSet = parseEeglabSetBytes(
      bytes,
      sourceDescription: normalizedSourceDescription,
    );
    final String dataPath = _resolveSiblingPath(
      basePath: normalizedPath,
      siblingName: parsedSet.dataFileName,
    );
    if (dataPath.isEmpty) {
      throw const FormatException(
        'EEGLAB .set import requires a sibling .fdt data file.',
      );
    }
    final Uint8List dataBytes = await readBytesFromPath(dataPath);
    return parseEeglabFdtBytes(
      dataBytes,
      metadata: parsedSet,
      sourceDescription: normalizedSourceDescription,
    );
  }
  if (lowerPath.endsWith('.fdt')) {
    throw const FormatException(
      'Select the EEGLAB .set file, not the .fdt sidecar.',
    );
  }
  if (lowerPath.endsWith('.vhdr')) {
    final String headerText = fileBytes != null
        ? utf8.decode(fileBytes, allowMalformed: true)
        : await readTextFromPath(normalizedPath);
    final ParsedBrainVisionHeader header = parseBrainVisionHeaderText(
      headerText,
      sourceDescription: normalizedSourceDescription,
    );
    final String eegPath = _resolveSiblingPath(
      basePath: normalizedPath,
      siblingName: header.dataFileName,
    );
    if (eegPath.isEmpty) {
      throw const FormatException(
        'BrainVision .vhdr import requires a sibling .eeg data file.',
      );
    }
    final String vmrkPath = _resolveSiblingPath(
      basePath: normalizedPath,
      siblingName: header.markerFileName,
    );
    final Uint8List eegBytes = await readBytesFromPath(eegPath);
    final String vmrkText = vmrkPath.isEmpty
        ? ''
        : await readTextFromPath(vmrkPath);
    final List<TimeMarker> markers = vmrkText.trim().isEmpty
        ? const <TimeMarker>[]
        : parseBrainVisionMarkerText(
            vmrkText,
            sampleRate: header.sampleRate,
            channelCount: header.channelCount,
          );
    return parseBrainVisionEegBytes(
      eegBytes,
      metadata: header,
      sourceDescription: normalizedSourceDescription,
      markers: markers,
      autoPackIntegerChannels: autoPackIntegerChannels,
    );
  }

  final String contents = fileBytes != null
      ? utf8.decode(fileBytes, allowMalformed: true)
      : await readTextFromPath(normalizedPath);
  return parseSignalText(
    contents,
    fallbackSampleRate: fallbackSampleRate,
    sourceDescription: normalizedSourceDescription,
  );
}

ParsedSignalData parseSignalText(
  String contents, {
  required double fallbackSampleRate,
  required String sourceDescription,
}) {
  final List<List<double>> rows = <List<double>>[];
  List<String>? headerTokens;
  for (final String rawLine in contents.split(RegExp(r'\r?\n'))) {
    final String line = rawLine.trim();
    if (line.isEmpty || line.startsWith('#')) {
      continue;
    }

    final List<String> tokens = _splitRow(line);
    final List<double> numericValues = tokens
        .map((String token) => double.tryParse(token.trim()))
        .whereType<double>()
        .toList();
    if (numericValues.length == tokens.length && numericValues.isNotEmpty) {
      rows.add(numericValues);
    } else if (headerTokens == null && tokens.length > 1) {
      headerTokens = tokens.map((String token) => token.trim()).toList();
    }
  }

  if (rows.isEmpty) {
    throw const FormatException('No numeric rows were found in the dataset.');
  }

  final int columnCount = rows
      .map((List<double> row) => row.length)
      .reduce((int left, int right) => left < right ? left : right);

  if (_looksLikeTimeSeries(rows)) {
    final List<double> timeColumn = rows
        .map((List<double> row) => row[0])
        .toList();
    final int channelCount = math.max(1, columnCount - 1);
    final List<List<double>> channelSamples = List<List<double>>.generate(
      channelCount,
      (int channelIndex) => rows
          .map((List<double> row) => row[channelIndex + 1])
          .toList(growable: false),
    );
    return ParsedSignalData(
      channelSamples: channelSamples,
      sampleRate: _inferSampleRate(timeColumn, fallbackSampleRate),
      channelLabels: _resolveChannelLabels(
        headerTokens: headerTokens,
        count: channelCount,
        skipLeadingTimeColumn: true,
      ),
      sourceDescription: sourceDescription,
    );
  }

  final List<List<double>> channelSamples = List<List<double>>.generate(
    columnCount,
    (int channelIndex) => rows
        .map((List<double> row) => row[channelIndex])
        .toList(growable: false),
  );
  return ParsedSignalData(
    channelSamples: channelSamples,
    sampleRate: fallbackSampleRate,
    channelLabels: _resolveChannelLabels(
      headerTokens: headerTokens,
      count: columnCount,
      skipLeadingTimeColumn: false,
    ),
    sourceDescription: sourceDescription,
  );
}

class ParsedBrainVisionHeader {
  const ParsedBrainVisionHeader({
    required this.channelCount,
    required this.sampleRate,
    required this.channelLabels,
    required this.dataFileName,
    required this.markerFileName,
    required this.binaryFormat,
    required this.dataOrientation,
  });

  final int channelCount;
  final double sampleRate;
  final List<String> channelLabels;
  final String dataFileName;
  final String markerFileName;
  final String binaryFormat;
  final String dataOrientation;
}

ParsedBrainVisionHeader parseBrainVisionHeaderText(
  String text, {
  required String sourceDescription,
}) {
  final Map<String, Map<String, String>> sections = _parseIniSections(text);
  final Map<String, String> common =
      sections['Common Infos'] ?? const <String, String>{};
  final Map<String, String> binary =
      sections['Binary Infos'] ?? const <String, String>{};
  final Map<String, String> channels =
      sections['Channel Infos'] ?? const <String, String>{};

  final int channelCount = int.tryParse(common['NumberOfChannels'] ?? '') ?? 0;
  final double samplingIntervalMicros =
      double.tryParse(common['SamplingInterval'] ?? '') ?? double.nan;
  final String dataFileName = (common['DataFile'] ?? '').trim();
  final String markerFileName = (common['MarkerFile'] ?? '').trim();
  final String dataOrientation = (common['DataOrientation'] ?? 'MULTIPLEXED')
      .trim()
      .toUpperCase();
  final String binaryFormat = (binary['BinaryFormat'] ?? 'INT_16')
      .trim()
      .toUpperCase();

  if (channelCount <= 0 ||
      samplingIntervalMicros.isNaN ||
      samplingIntervalMicros <= 0 ||
      dataFileName.isEmpty) {
    throw FormatException(
      'BrainVision header in $sourceDescription is incomplete.',
    );
  }

  final double sampleRate = 1000000.0 / samplingIntervalMicros;
  final List<String> channelLabels = List<String>.generate(channelCount, (
    int index,
  ) {
    final String line = channels['Ch${index + 1}'] ?? '';
    final String label = line.split(',').first.trim();
    return label.isEmpty ? 'Ch ${index + 1}' : label;
  }, growable: false);

  return ParsedBrainVisionHeader(
    channelCount: channelCount,
    sampleRate: sampleRate,
    channelLabels: channelLabels,
    dataFileName: dataFileName,
    markerFileName: markerFileName,
    binaryFormat: binaryFormat,
    dataOrientation: dataOrientation,
  );
}

List<TimeMarker> parseBrainVisionMarkerText(
  String text, {
  required double sampleRate,
  int? channelCount,
}) {
  final Map<String, Map<String, String>> sections = _parseIniSections(text);
  final Map<String, String> markerSection =
      sections['Marker Infos'] ?? const <String, String>{};
  final List<String> keys = markerSection.keys.toList(growable: false)
    ..sort(_compareBrainVisionMarkerKeys);
  final List<({int sequence, TimeMarker marker})> parsed =
      <({int sequence, TimeMarker marker})>[];
  for (final (int sequence, String key) in keys.indexed) {
    if (!key.toLowerCase().startsWith('mk')) {
      continue;
    }
    final String raw = markerSection[key] ?? '';
    if (raw.trim().isEmpty) {
      continue;
    }
    final List<String> parts = _splitBrainVisionCsv(raw);
    if (parts.length < 3) {
      continue;
    }
    final String kind = _decodeBrainVisionText(parts[0].trim());
    final String decodedLabel = _decodeBrainVisionText(parts[1].trim());
    final String label = decodedLabel.isEmpty ? kind : decodedLabel;
    final int position = int.tryParse(parts[2].trim()) ?? 0;
    final int points = parts.length >= 4
        ? (int.tryParse(parts[3].trim()) ?? 0)
        : 0;
    if (position <= 0) {
      continue;
    }
    final String markerType = _brainVisionMarkerType(kind, label);
    final int channel = parts.length >= 5
        ? (int.tryParse(parts[4].trim()) ?? 0)
        : 0;
    final List<int> channelMask =
        channelCount != null &&
            channelCount > 0 &&
            channel > 0 &&
            channel <= channelCount
        ? List<int>.generate(
            channelCount,
            (int index) => index == channel - 1 ? 1 : 0,
            growable: false,
          )
        : const <int>[];
    parsed.add((
      sequence: sequence,
      marker: TimeMarker(
        onsetMicros: (((position - 1) / sampleRate) * 1000000.0).round(),
        durationMicros: markerType == MarkerType.event
            ? 0
            : ((math.max(0, points) / sampleRate) * 1000000.0).round(),
        label: label,
        markerType: markerType,
        channelMask: channelMask,
        attributes: <String, dynamic>{
          'brainstory.importSource': 'brainvision_vmrk',
          'brainvision.markerKey': key,
          'brainvision.markerType': kind,
          if (parts.length >= 6 && parts[5].trim().isNotEmpty)
            'brainvision.date': parts[5].trim(),
        },
      ),
    ));
  }
  parsed.sort((a, b) {
    final int onset = a.marker.onsetMicros.compareTo(b.marker.onsetMicros);
    return onset != 0 ? onset : a.sequence.compareTo(b.sequence);
  });
  return parsed
      .map((({int sequence, TimeMarker marker}) value) => value.marker)
      .toList(growable: false);
}

ParsedSignalData parseBrainVisionEegBytes(
  Uint8List bytes, {
  required ParsedBrainVisionHeader metadata,
  required String sourceDescription,
  required List<TimeMarker> markers,
  bool? autoPackIntegerChannels,
}) {
  final int bytesPerSample = switch (metadata.binaryFormat) {
    'INT_16' => 2,
    'UINT_16' => 2,
    'IEEE_FLOAT_32' => 4,
    _ => throw FormatException(
      'BrainVision binary format ${metadata.binaryFormat} is not supported yet.',
    ),
  };
  final int totalValues = bytes.lengthInBytes ~/ bytesPerSample;
  if (metadata.channelCount <= 0 ||
      totalValues < metadata.channelCount ||
      totalValues % metadata.channelCount != 0) {
    throw const FormatException(
      'BrainVision .eeg payload does not divide evenly into channels.',
    );
  }

  final int sampleCount = totalValues ~/ metadata.channelCount;
  final ByteData data = ByteData.sublistView(bytes);
  final List<List<double>> channelSamples = List<List<double>>.generate(
    metadata.channelCount,
    (_) => List<double>.filled(sampleCount, 0.0),
    growable: false,
  );

  int offset = 0;
  if (metadata.dataOrientation == 'VECTORIZED') {
    for (
      int channelIndex = 0;
      channelIndex < metadata.channelCount;
      channelIndex++
    ) {
      for (int sampleIndex = 0; sampleIndex < sampleCount; sampleIndex++) {
        channelSamples[channelIndex][sampleIndex] = _brainVisionValueAt(
          data,
          offset,
          metadata.binaryFormat,
        );
        offset += bytesPerSample;
      }
    }
  } else {
    for (int sampleIndex = 0; sampleIndex < sampleCount; sampleIndex++) {
      for (
        int channelIndex = 0;
        channelIndex < metadata.channelCount;
        channelIndex++
      ) {
        channelSamples[channelIndex][sampleIndex] = _brainVisionValueAt(
          data,
          offset,
          metadata.binaryFormat,
        );
        offset += bytesPerSample;
      }
    }
  }

  return ParsedSignalData(
    channelSamples: autoPackIntegerChannels != null && bytesPerSample == 2
        ? channelSamples
              .map(
                (row) => PackedIntegerChannel.pack(
                  row.map((value) => value.toInt()).toList(growable: false),
                  fileBits: 16,
                  fileMinimum: metadata.binaryFormat == 'UINT_16' ? 0 : -32768,
                  auto: autoPackIntegerChannels,
                ),
              )
              .toList(growable: false)
        : channelSamples,
    sampleRate: metadata.sampleRate,
    channelLabels: metadata.channelLabels,
    sourceDescription: sourceDescription,
    markers: markers,
  );
}

ParsedSignalData parseEdfBytes(
  Uint8List bytes, {
  required String sourceDescription,
  bool? autoPackIntegerChannels,
}) {
  if (bytes.length < 256) {
    throw const FormatException(
      'EDF file is too small to contain a valid header.',
    );
  }

  final ByteData data = ByteData.sublistView(bytes);
  final _EdfHeader header = _parseEdfHeader(bytes);
  final List<_EdfSignalHeader> signals = _parseEdfSignalHeaders(bytes, header);
  final Map<int, _EdfSignalHeader> annotationSignalsByIndex =
      <int, _EdfSignalHeader>{};
  for (int signalIndex = 0; signalIndex < signals.length; signalIndex++) {
    final _EdfSignalHeader signal = signals[signalIndex];
    if (signal.label.toLowerCase().contains('annotation')) {
      annotationSignalsByIndex[signalIndex] = signal;
    }
  }
  final List<_EdfSignalHeader> dataSignals = signals
      .where(
        (_EdfSignalHeader signal) =>
            !signal.label.toLowerCase().contains('annotation'),
      )
      .toList(growable: false);
  if (dataSignals.isEmpty) {
    throw const FormatException('No non-annotation EDF channels were found.');
  }

  final double targetSampleRate = dataSignals.first.sampleRate(
    header.recordDurationSeconds,
  );
  final List<_EdfSignalHeader> selectedSignals = dataSignals
      .where(
        (_EdfSignalHeader signal) =>
            (signal.sampleRate(header.recordDurationSeconds) - targetSampleRate)
                .abs() <
            0.001,
      )
      .toList(growable: false);
  final Map<int, int> selectedChannelIndexBySignalIndex = <int, int>{};
  for (int signalIndex = 0; signalIndex < signals.length; signalIndex++) {
    final _EdfSignalHeader signal = signals[signalIndex];
    for (
      int channelIndex = 0;
      channelIndex < selectedSignals.length;
      channelIndex++
    ) {
      if (identical(selectedSignals[channelIndex], signal)) {
        selectedChannelIndexBySignalIndex[signalIndex] = channelIndex;
        break;
      }
    }
  }
  final int recordByteSize = signals.fold<int>(
    0,
    (int sum, _EdfSignalHeader signal) => sum + signal.samplesPerRecord * 2,
  );
  final int totalSamples =
      header.numDataRecords * selectedSignals.first.samplesPerRecord;
  final List<List<double>> channelSamples = List<List<double>>.generate(
    selectedSignals.length,
    (_) => autoPackIntegerChannels == null
        ? List<double>.filled(totalSamples, 0.0)
        : const <double>[],
  );
  final rawChannels = autoPackIntegerChannels == null
      ? null
      : List.generate(selectedSignals.length, (_) => Int16List(totalSamples));
  final List<TimeMarker> markers = <TimeMarker>[];

  final List<int> outputIndexes = List<int>.filled(selectedSignals.length, 0);
  for (int record = 0; record < header.numDataRecords; record++) {
    int signalByteOffset = header.headerBytes + (record * recordByteSize);

    for (int signalIndex = 0; signalIndex < signals.length; signalIndex++) {
      final _EdfSignalHeader signal = signals[signalIndex];
      final int signalStart = signalByteOffset;
      final int? channelIndex = selectedChannelIndexBySignalIndex[signalIndex];

      if (channelIndex != null) {
        for (
          int sampleIndex = 0;
          sampleIndex < signal.samplesPerRecord;
          sampleIndex++
        ) {
          final int rawValue = data.getInt16(
            signalStart + (sampleIndex * 2),
            Endian.little,
          );
          final index = outputIndexes[channelIndex]++;
          if (rawChannels == null) {
            channelSamples[channelIndex][index] = signal.toPhysicalValue(
              rawValue,
            );
          } else {
            rawChannels[channelIndex][index] = rawValue;
          }
        }
      }
      final _EdfSignalHeader? annotationSignal =
          annotationSignalsByIndex[signalIndex];
      if (annotationSignal != null) {
        markers.addAll(
          _parseEdfAnnotationRecord(
            bytes.sublist(
              signalStart,
              signalStart + (annotationSignal.samplesPerRecord * 2),
            ),
          ),
        );
      }

      signalByteOffset += signal.samplesPerRecord * 2;
    }
  }

  return ParsedSignalData(
    channelSamples: rawChannels == null
        ? channelSamples
        : List.generate(selectedSignals.length, (index) {
            final signal = selectedSignals[index];
            final calibrated = signal.digitalMax != signal.digitalMin;
            return PackedIntegerChannel.pack(
              rawChannels[index],
              fileBits: 16,
              fileMinimum: -32768,
              auto: autoPackIntegerChannels!,
              origin: calibrated ? signal.digitalMin : 0,
              baseline: calibrated ? signal.physicalMin : 0,
              scale: calibrated
                  ? (signal.physicalMax - signal.physicalMin) /
                        (signal.digitalMax - signal.digitalMin)
                  : 1,
            );
          }),
    sampleRate: targetSampleRate,
    channelLabels: selectedSignals
        .map((_EdfSignalHeader signal) => signal.label)
        .toList(growable: false),
    sourceDescription: selectedSignals.length == 1
        ? '$sourceDescription [${selectedSignals.first.label}]'
        : '$sourceDescription [${selectedSignals.first.label} + ${selectedSignals.length - 1} more]',
    markers: markers,
  );
}

List<TimeMarker> _parseEdfAnnotationRecord(List<int> recordBytes) {
  final Uint8List normalized = _normalizeEdfAnnotationBytes(
    Uint8List.fromList(recordBytes),
  );
  if (normalized.isEmpty) {
    return const <TimeMarker>[];
  }
  final List<TimeMarker> markers = <TimeMarker>[];
  final List<int> current = <int>[];
  for (final int byte in normalized) {
    if (byte == 0) {
      if (current.isNotEmpty) {
        markers.addAll(_parseEdfTalEntry(current));
        current.clear();
      }
      continue;
    }
    current.add(byte);
  }
  if (current.isNotEmpty) {
    markers.addAll(_parseEdfTalEntry(current));
  }
  return markers;
}

Uint8List _normalizeEdfAnnotationBytes(Uint8List bytes) {
  int oddZeroCount = 0;
  int oddCount = 0;
  for (int index = 1; index < bytes.length; index += 2) {
    oddCount++;
    if (bytes[index] == 0) {
      oddZeroCount++;
    }
  }
  if (oddCount > 0 && oddZeroCount / oddCount > 0.9) {
    return Uint8List.fromList(<int>[
      for (int index = 0; index < bytes.length; index += 2) bytes[index],
    ]);
  }
  return bytes;
}

List<TimeMarker> _parseEdfTalEntry(List<int> entryBytes) {
  final String entry = latin1.decode(entryBytes, allowInvalid: true);
  if (entry.trim().isEmpty) {
    return const <TimeMarker>[];
  }
  final List<String> fields = entry.split(String.fromCharCode(20));
  if (fields.isEmpty) {
    return const <TimeMarker>[];
  }
  final String timingField = fields.first;
  final List<String> timingParts = timingField.split(String.fromCharCode(21));
  final double? onsetSeconds = double.tryParse(timingParts.first.trim());
  if (onsetSeconds == null) {
    return const <TimeMarker>[];
  }
  final double durationSeconds = timingParts.length > 1
      ? (double.tryParse(timingParts[1].trim()) ?? 0.0)
      : 0.0;
  final int onsetMicros = (onsetSeconds * 1000000.0).round();
  final int durationMicros = math.max(0, (durationSeconds * 1000000.0).round());

  final List<String> annotations = fields
      .skip(1)
      .map((String field) => field.trim())
      .where((String field) => field.isNotEmpty)
      .toList(growable: false);
  if (annotations.isEmpty) {
    return const <TimeMarker>[];
  }

  return annotations
      .map((String label) {
        return TimeMarker(
          onsetMicros: onsetMicros,
          durationMicros: durationMicros,
          label: label,
          markerType: _edfAnnotationMarkerType(
            label,
            durationMicros: durationMicros,
          ),
          attributes: const <String, dynamic>{
            'brainstory.importSource': 'edf_annotation',
          },
        );
      })
      .toList(growable: false);
}

String _edfAnnotationMarkerType(String label, {required int durationMicros}) {
  final String lowerLabel = label.toLowerCase();
  if (lowerLabel.contains('artifact') ||
      lowerLabel.contains('bad') ||
      lowerLabel.contains('blink') ||
      lowerLabel.contains('motion')) {
    return MarkerType.artifact;
  }
  if (durationMicros > 0) {
    return MarkerType.segment;
  }
  return MarkerType.event;
}

Map<String, Map<String, String>> _parseIniSections(String text) {
  final Map<String, Map<String, String>> sections =
      <String, Map<String, String>>{};
  String currentSection = '';
  for (final String rawLine in text.split(RegExp(r'\r?\n'))) {
    final String line = rawLine.trim();
    if (line.isEmpty || line.startsWith(';')) {
      continue;
    }
    if (line.startsWith('[') && line.endsWith(']')) {
      currentSection = line.substring(1, line.length - 1).trim();
      sections.putIfAbsent(currentSection, () => <String, String>{});
      continue;
    }
    final int equalsIndex = line.indexOf('=');
    if (equalsIndex <= 0 || currentSection.isEmpty) {
      continue;
    }
    final String key = line.substring(0, equalsIndex).trim();
    final String value = line.substring(equalsIndex + 1).trim();
    sections.putIfAbsent(currentSection, () => <String, String>{})[key] = value;
  }
  return sections;
}

List<String> _splitBrainVisionCsv(String line) {
  final List<String> parts = <String>[];
  final StringBuffer current = StringBuffer();
  bool inQuotes = false;
  for (int i = 0; i < line.length; i++) {
    final String char = line[i];
    if (char == '"') {
      inQuotes = !inQuotes;
      continue;
    }
    if (char == ',' && !inQuotes) {
      parts.add(current.toString().trim());
      current.clear();
      continue;
    }
    current.write(char);
  }
  parts.add(current.toString().trim());
  return parts;
}

int _compareBrainVisionMarkerKeys(String a, String b) {
  int? number(String value) {
    final Match? match = RegExp(
      r'^(?:mk)?(\d+)$',
      caseSensitive: false,
    ).firstMatch(value.trim());
    return match == null ? null : int.tryParse(match.group(1)!);
  }

  final int? aNumber = number(a);
  final int? bNumber = number(b);
  if (aNumber != null && bNumber != null) {
    return aNumber.compareTo(bNumber);
  }
  if (aNumber != null) return -1;
  if (bNumber != null) return 1;
  return a.compareTo(b);
}

String _decodeBrainVisionText(String value) => value.replaceAll(r'\1', ',');

String _brainVisionMarkerType(String kind, String label) {
  final String lowerKind = kind.toLowerCase();
  final String lowerLabel = label.toLowerCase();
  if (lowerKind.contains('artifact') ||
      lowerLabel.contains('artifact') ||
      lowerLabel.contains('bad')) {
    return MarkerType.artifact;
  }
  if (lowerKind.contains('segment') || lowerLabel.contains('segment')) {
    return MarkerType.segment;
  }
  if (lowerKind.contains('window') || lowerLabel.contains('window')) {
    return MarkerType.window;
  }
  return MarkerType.event;
}

double _brainVisionValueAt(ByteData data, int offset, String binaryFormat) {
  return switch (binaryFormat) {
    'INT_16' => data.getInt16(offset, Endian.little).toDouble(),
    'UINT_16' => data.getUint16(offset, Endian.little).toDouble(),
    'IEEE_FLOAT_32' => data.getFloat32(offset, Endian.little).toDouble(),
    _ => throw FormatException(
      'BrainVision binary format $binaryFormat is not supported yet.',
    ),
  };
}

List<String> _splitRow(String line) {
  final String delimiter = _preferredDelimiter(line);
  return (delimiter.isEmpty
          ? line.split(RegExp(r'\s+'))
          : line.split(delimiter))
      .map((String token) => token.trim())
      .where((String token) => token.isNotEmpty)
      .toList(growable: false);
}

String _preferredDelimiter(String line) {
  if (line.contains(',')) return ',';
  if (line.contains('\t')) return '\t';
  if (line.contains(';')) return ';';
  return '';
}

bool _looksLikeTimeSeries(List<List<double>> rows) {
  if (rows.any((List<double> row) => row.length < 2)) {
    return false;
  }

  double? previous;
  for (final List<double> row in rows) {
    final double current = row[0];
    if (previous != null && current <= previous) {
      return false;
    }
    previous = current;
  }

  return true;
}

double _inferSampleRate(List<double> timeColumn, double fallbackSampleRate) {
  if (timeColumn.length < 2) {
    return fallbackSampleRate;
  }

  double deltaSum = 0.0;
  int deltaCount = 0;
  for (int i = 1; i < timeColumn.length; i++) {
    final double delta = timeColumn[i] - timeColumn[i - 1];
    if (delta > 0) {
      deltaSum += delta;
      deltaCount++;
    }
  }

  if (deltaCount == 0) {
    return fallbackSampleRate;
  }

  final double meanDeltaMs = deltaSum / deltaCount;
  return meanDeltaMs <= 0 ? fallbackSampleRate : 1000.0 / meanDeltaMs;
}

ParsedSignalData _syntheticSignal(double sampleRate) {
  final int sampleCount = math.max(1, (sampleRate * 5).round());
  final List<double> samples = List<double>.generate(sampleCount, (int i) {
    final double t = i / sampleRate;
    return 0.8 * math.sin(2 * math.pi * 10 * t) +
        0.4 * math.sin(2 * math.pi * 20 * t);
  });

  return ParsedSignalData(
    channelSamples: <List<double>>[samples],
    sampleRate: sampleRate,
    channelLabels: const <String>['Synth 1'],
    sourceDescription: 'synthetic',
  );
}

List<String> _resolveChannelLabels({
  required List<String>? headerTokens,
  required int count,
  required bool skipLeadingTimeColumn,
}) {
  if (headerTokens != null) {
    final int startIndex = skipLeadingTimeColumn ? 1 : 0;
    if (headerTokens.length >= startIndex + count) {
      return headerTokens
          .sublist(startIndex, startIndex + count)
          .map((String token) => token.isEmpty ? 'Ch ${startIndex + 1}' : token)
          .toList(growable: false);
    }
  }

  return List<String>.generate(
    count,
    (int index) => 'Ch ${index + 1}',
    growable: false,
  );
}

class ParsedEeglabSetData {
  const ParsedEeglabSetData({
    required this.channelCount,
    required this.pointsPerTrial,
    required this.trialCount,
    required this.sampleRate,
    required this.dataFileName,
    required this.channelLabels,
    required this.markers,
  });

  final int channelCount;
  final int pointsPerTrial;
  final int trialCount;
  final double sampleRate;
  final String dataFileName;
  final List<String> channelLabels;
  final List<TimeMarker> markers;
}

ParsedEeglabSetData parseEeglabSetBytes(
  Uint8List bytes, {
  required String sourceDescription,
}) {
  final _MatFileReader reader = _MatFileReader(bytes);
  final Map<String, _MatValue> fields = reader.readTopLevelFields();

  final int channelCount = _matInt(fields['nbchan']);
  final int pointsPerTrial = _matInt(fields['pnts']);
  final int trialCount = math.max(1, _matInt(fields['trials']));
  final double sampleRate = _matDouble(fields['srate']);
  if (channelCount <= 0 || pointsPerTrial <= 0 || sampleRate <= 0) {
    throw FormatException(
      'EEGLAB metadata in $sourceDescription is incomplete.',
    );
  }

  final String dataFileName = _matString(fields['datfile']).isNotEmpty
      ? _matString(fields['datfile'])
      : _matString(fields['data']);
  if (dataFileName.isEmpty) {
    throw FormatException(
      'EEGLAB dataset $sourceDescription does not point to a .fdt file.',
    );
  }

  final List<String> channelLabels = _extractEeglabChannelLabels(
    fields['chanlocs'],
    expectedCount: channelCount,
  );
  final List<TimeMarker> markers = _extractEeglabMarkers(
    fields['event'],
    sampleRate: sampleRate,
  );

  return ParsedEeglabSetData(
    channelCount: channelCount,
    pointsPerTrial: pointsPerTrial,
    trialCount: trialCount,
    sampleRate: sampleRate,
    dataFileName: dataFileName,
    channelLabels: channelLabels,
    markers: markers,
  );
}

ParsedSignalData parseEeglabFdtBytes(
  Uint8List bytes, {
  required ParsedEeglabSetData metadata,
  required String sourceDescription,
}) {
  final int totalSamples = metadata.pointsPerTrial * metadata.trialCount;
  final int expectedValueCount = metadata.channelCount * totalSamples;
  if (bytes.lengthInBytes < expectedValueCount * 4) {
    throw const FormatException('EEGLAB .fdt file is smaller than expected.');
  }

  final ByteData data = ByteData.sublistView(bytes);
  final List<List<double>> channelSamples = List<List<double>>.generate(
    metadata.channelCount,
    (_) => List<double>.filled(totalSamples, 0.0),
    growable: false,
  );

  // EEGLAB stores .fdt payloads as float32 in column-major order with samples
  // interleaved by channel for each timepoint.
  int offset = 0;
  for (int sampleIndex = 0; sampleIndex < totalSamples; sampleIndex++) {
    for (
      int channelIndex = 0;
      channelIndex < metadata.channelCount;
      channelIndex++
    ) {
      channelSamples[channelIndex][sampleIndex] = data.getFloat32(
        offset,
        Endian.little,
      );
      offset += 4;
    }
  }

  return ParsedSignalData(
    channelSamples: channelSamples,
    sampleRate: metadata.sampleRate,
    channelLabels: metadata.channelLabels,
    sourceDescription: sourceDescription,
    markers: metadata.markers,
  );
}

String _resolveSiblingPath({
  required String basePath,
  required String siblingName,
}) {
  if (basePath.trim().isEmpty || siblingName.trim().isEmpty) {
    return '';
  }
  final String normalizedBase = _normalizePathLike(basePath);
  final String separator = _pathSeparatorFor(normalizedBase);
  final String normalizedSibling = _normalizePathLike(
    siblingName,
    preferredSeparator: separator,
  );
  if (_isAbsolutePathLike(normalizedSibling)) {
    if (normalizedBase.startsWith('/selected/')) {
      final int separatorIndex = normalizedBase.lastIndexOf(separator);
      final String baseDirectory = separatorIndex < 0
          ? ''
          : normalizedBase.substring(0, separatorIndex + 1);
      return '$baseDirectory${_lastPathSegment(normalizedSibling)}';
    }
    return normalizedSibling;
  }
  final int separatorIndex = normalizedBase.lastIndexOf(separator);
  if (separatorIndex < 0) {
    return normalizedSibling;
  }
  final String baseDirectory = normalizedBase.substring(0, separatorIndex + 1);
  final String baseFolderName = _lastPathSegment(
    baseDirectory.substring(0, math.max(0, baseDirectory.length - 1)),
  ).toLowerCase();
  final List<String> siblingParts = normalizedSibling
      .split(separator)
      .where((String part) => part.isNotEmpty)
      .toList(growable: false);
  final String relativeSibling =
      siblingParts.length > 1 &&
          siblingParts.first.toLowerCase() == baseFolderName
      ? siblingParts.skip(1).join(separator)
      : normalizedSibling;
  return _normalizePathLike(
    '$baseDirectory$relativeSibling',
    preferredSeparator: separator,
  );
}

String _normalizePathLike(String path, {String? preferredSeparator}) {
  final String trimmed = path.trim();
  if (trimmed.isEmpty) {
    return '';
  }
  final String separator = preferredSeparator ?? _pathSeparatorFor(trimmed);
  final String otherSeparator = separator == '/' ? '\\' : '/';
  final String normalized = trimmed.replaceAll(otherSeparator, separator);
  final bool hasDrive = RegExp(r'^[A-Za-z]:[\\/]').hasMatch(trimmed);
  final bool isUnc = trimmed.startsWith(r'\\') || trimmed.startsWith('//');
  final bool isPosixAbsolute =
      !hasDrive && !isUnc && normalized.startsWith('/');
  final List<String> rawParts = normalized.split(separator);
  final List<String> output = <String>[];
  int startIndex = 0;
  if (hasDrive) {
    output.add(rawParts.first);
    startIndex = 1;
  } else if (isUnc) {
    output.add('');
    output.add('');
    startIndex = 2;
  } else if (isPosixAbsolute) {
    output.add('');
    startIndex = 1;
  }
  for (int i = startIndex; i < rawParts.length; i++) {
    final String part = rawParts[i];
    if (part.isEmpty || part == '.') {
      continue;
    }
    if (part == '..') {
      if (output.isNotEmpty &&
          output.last.isNotEmpty &&
          output.last != '..' &&
          !output.last.endsWith(':')) {
        output.removeLast();
      } else {
        output.add('..');
      }
      continue;
    }
    output.add(part);
  }
  if (output.isEmpty) {
    return '';
  }
  if (isUnc) {
    return '$separator$separator${output.skip(2).join(separator)}';
  }
  if (isPosixAbsolute && output.length == 1) {
    return separator;
  }
  return output.join(separator);
}

String _pathSeparatorFor(String path) {
  if (path.contains('/') && !RegExp(r'^[A-Za-z]:\\').hasMatch(path)) {
    return '/';
  }
  if (path.contains(r'\')) {
    final bool hasDrive = RegExp(r'^[A-Za-z]:\\').hasMatch(path);
    final bool isUnc = path.startsWith(r'\\');
    return hasDrive || isUnc ? '\\' : '/';
  }
  return '/';
}

bool _isAbsolutePathLike(String path) {
  return path.startsWith('/') ||
      RegExp(r'^[A-Za-z]:[\\/]').hasMatch(path) ||
      path.startsWith(r'\\') ||
      path.startsWith('//');
}

String _lastPathSegment(String path) {
  final String normalized = _normalizePathLike(path);
  final int slashIndex = normalized.lastIndexOf('/');
  final int backslashIndex = normalized.lastIndexOf(r'\');
  final int separatorIndex = math.max(slashIndex, backslashIndex);
  return separatorIndex >= 0
      ? normalized.substring(separatorIndex + 1)
      : normalized;
}

List<String> _extractEeglabChannelLabels(
  _MatValue? value, {
  required int expectedCount,
}) {
  if (value is _MatStructArrayValue) {
    final List<String> labels = value.elements
        .map(
          (Map<String, _MatValue> element) =>
              _matString(element['labels']).trim(),
        )
        .where((String label) => label.isNotEmpty)
        .toList(growable: false);
    if (labels.length == expectedCount) {
      return labels;
    }
  }
  return List<String>.generate(
    expectedCount,
    (int index) => 'Ch ${index + 1}',
    growable: false,
  );
}

List<TimeMarker> _extractEeglabMarkers(
  _MatValue? value, {
  required double sampleRate,
}) {
  if (value is! _MatStructArrayValue) {
    return const <TimeMarker>[];
  }

  final List<TimeMarker> markers = <TimeMarker>[];
  for (final Map<String, _MatValue> element in value.elements) {
    final String label = _matString(element['type']).trim();
    final double latency = _matDouble(element['latency']);
    if (label.isEmpty || latency.isNaN) {
      continue;
    }
    final String lowerLabel = label.toLowerCase();
    final String kind = lowerLabel.contains('artifact')
        ? 'artifact'
        : lowerLabel.contains('boundary')
        ? 'boundary'
        : 'event';
    markers.add(
      TimeMarker(
        onsetMicros: (((latency - 1.0) / sampleRate) * 1000000.0).round(),
        durationMicros: kind == MarkerType.event ? 0 : 0,
        label: label,
        markerType: kind,
      ),
    );
  }
  return markers;
}

double _matDouble(_MatValue? value) {
  if (value is _MatNumericValue && value.values.isNotEmpty) {
    return value.values.first;
  }
  return double.nan;
}

int _matInt(_MatValue? value) {
  final double numeric = _matDouble(value);
  return numeric.isNaN ? 0 : numeric.round();
}

String _matString(_MatValue? value) {
  if (value is _MatCharValue) {
    return value.text;
  }
  if (value is _MatNumericValue && value.values.length == 1) {
    return value.values.first.toString();
  }
  return '';
}

abstract class _MatValue {
  const _MatValue();
}

class _MatNumericValue extends _MatValue {
  const _MatNumericValue(this.values);

  final List<double> values;
}

class _MatCharValue extends _MatValue {
  const _MatCharValue(this.text);

  final String text;
}

class _MatStructArrayValue extends _MatValue {
  const _MatStructArrayValue(this.elements);

  final List<Map<String, _MatValue>> elements;
}

class _MatFileReader {
  _MatFileReader(this.bytes) : data = ByteData.sublistView(bytes);

  final Uint8List bytes;
  final ByteData data;

  static const int _miInt8 = 1;
  static const int _miUint8 = 2;
  static const int _miInt16 = 3;
  static const int _miUint16 = 4;
  static const int _miInt32 = 5;
  static const int _miUint32 = 6;
  static const int _miSingle = 7;
  static const int _miDouble = 9;
  static const int _miMatrix = 14;
  static const int _mxCharClass = 4;
  static const int _mxStructClass = 2;

  Map<String, _MatValue> readTopLevelFields() {
    int offset = 128;
    final Map<String, _MatValue> result = <String, _MatValue>{};
    while (offset + 8 <= bytes.lengthInBytes) {
      final _MatElementHeader header = _readElementHeader(offset);
      if (header.numBytes <= 0 || header.type != _miMatrix) {
        offset = header.nextOffset;
        continue;
      }
      try {
        final _ParsedMatrix matrix = _parseMatrix(
          header.dataOffset,
          header.numBytes,
        );
        if (matrix.name.isNotEmpty) {
          result[matrix.name] = matrix.value;
        }
      } catch (_) {
        // First-pass EEGLAB support only needs scalar/string top-level fields
        // such as nbchan, pnts, srate, and datfile. If a complex nested field
        // like chanlocs or event fails to parse, skip it instead of failing the
        // whole import.
      }
      offset = header.nextOffset;
    }
    return result;
  }

  _ParsedMatrix _parseMatrix(int offset, int numBytes) {
    final _MatElementHeader flagsHeader = _readElementHeader(offset);
    final Uint8List flagsBytes = bytes.sublist(
      flagsHeader.dataOffset,
      flagsHeader.dataOffset + flagsHeader.numBytes,
    );
    final ByteData flagsData = ByteData.sublistView(flagsBytes);
    final int arrayClass = flagsData.getUint8(0);

    final _MatElementHeader dimensionsHeader = _readElementHeader(
      flagsHeader.nextOffset,
    );
    final List<int> dimensions = _readIntValues(dimensionsHeader);

    final _MatElementHeader nameHeader = _readElementHeader(
      dimensionsHeader.nextOffset,
    );
    final String name = _readCharBytes(nameHeader);

    int contentOffset = nameHeader.nextOffset;
    late final _MatValue value;
    if (arrayClass == _mxCharClass) {
      final _MatElementHeader realHeader = _readElementHeader(contentOffset);
      value = _MatCharValue(_readCharacterData(realHeader, dimensions));
    } else if (arrayClass == _mxStructClass) {
      final _MatElementHeader fieldNameLengthHeader = _readElementHeader(
        contentOffset,
      );
      final int fieldNameLength =
          _readIntValues(fieldNameLengthHeader).firstOrNull ?? 0;
      final _MatElementHeader fieldNamesHeader = _readElementHeader(
        fieldNameLengthHeader.nextOffset,
      );
      final List<String> fieldNames = _readFieldNames(
        fieldNamesHeader,
        fieldNameLength,
      );
      contentOffset = fieldNamesHeader.nextOffset;
      final int elementCount = dimensions.isEmpty
          ? 1
          : dimensions.fold<int>(1, (int left, int right) => left * right);
      final Set<String>? selectedFields = switch (name) {
        'chanlocs' => const <String>{'labels'},
        'event' => const <String>{'type', 'latency'},
        _ => null,
      };
      final List<Map<String, _MatValue>> elements = _parseStructElements(
        contentOffset: contentOffset,
        fieldNames: fieldNames,
        elementCount: elementCount,
        selectedFields: selectedFields,
      );
      value = _MatStructArrayValue(elements);
    } else {
      final _MatElementHeader realHeader = _readElementHeader(contentOffset);
      value = _MatNumericValue(_readNumericValues(realHeader));
    }

    return _ParsedMatrix(name: name, value: value);
  }

  List<Map<String, _MatValue>> _parseStructElements({
    required int contentOffset,
    required List<String> fieldNames,
    required int elementCount,
    Set<String>? selectedFields,
  }) {
    final List<Map<String, _MatValue>> elements =
        List<Map<String, _MatValue>>.generate(
          elementCount,
          (_) => <String, _MatValue>{},
          growable: false,
        );
    int offset = contentOffset;
    for (int elementIndex = 0; elementIndex < elementCount; elementIndex++) {
      for (final String fieldName in fieldNames) {
        final _MatElementHeader fieldHeader = _readElementHeader(offset);
        if (selectedFields == null || selectedFields.contains(fieldName)) {
          final _MatValue? value = _tryParsePrimitiveMatrix(
            fieldHeader.dataOffset,
            fieldHeader.numBytes,
          );
          if (value != null) {
            elements[elementIndex][fieldName] = value;
          }
        }
        offset = fieldHeader.nextOffset;
      }
    }
    return elements;
  }

  _MatValue? _tryParsePrimitiveMatrix(int offset, int numBytes) {
    final _MatElementHeader flagsHeader = _readElementHeader(offset);
    if (flagsHeader.numBytes <= 0) {
      return null;
    }
    final Uint8List flagsBytes = bytes.sublist(
      flagsHeader.dataOffset,
      flagsHeader.dataOffset + flagsHeader.numBytes,
    );
    if (flagsBytes.isEmpty) {
      return null;
    }
    final ByteData flagsData = ByteData.sublistView(flagsBytes);
    final int arrayClass = flagsData.getUint8(0);
    final _MatElementHeader dimensionsHeader = _readElementHeader(
      flagsHeader.nextOffset,
    );
    final List<int> dimensions = _readIntValues(dimensionsHeader);
    final _MatElementHeader nameHeader = _readElementHeader(
      dimensionsHeader.nextOffset,
    );
    final int contentOffset = nameHeader.nextOffset;
    if (arrayClass == _mxCharClass) {
      final _MatElementHeader realHeader = _readElementHeader(contentOffset);
      return _MatCharValue(_readCharacterData(realHeader, dimensions));
    }
    final _MatElementHeader realHeader = _readElementHeader(contentOffset);
    return _MatNumericValue(_readNumericValues(realHeader));
  }

  _MatElementHeader _readElementHeader(int offset) {
    final int packedTag = data.getUint32(offset, Endian.little);
    final int smallDataBytes = packedTag >> 16;
    if (smallDataBytes > 0) {
      final int type = packedTag & 0xFFFF;
      return _MatElementHeader(
        type: type,
        numBytes: smallDataBytes,
        dataOffset: offset + 4,
        nextOffset: offset + 8,
      );
    }

    final int type = packedTag;
    final int numBytes = data.getUint32(offset + 4, Endian.little);
    final int paddedBytes = ((numBytes + 7) ~/ 8) * 8;
    return _MatElementHeader(
      type: type,
      numBytes: numBytes,
      dataOffset: offset + 8,
      nextOffset: offset + 8 + paddedBytes,
    );
  }

  List<int> _readIntValues(_MatElementHeader header) {
    final List<double> values = _readNumericValues(header);
    return values.map((double value) => value.round()).toList(growable: false);
  }

  List<double> _readNumericValues(_MatElementHeader header) {
    final int count = switch (header.type) {
      _miDouble => header.numBytes ~/ 8,
      _miSingle => header.numBytes ~/ 4,
      _miInt32 || _miUint32 => header.numBytes ~/ 4,
      _miInt16 || _miUint16 => header.numBytes ~/ 2,
      _miInt8 || _miUint8 => header.numBytes,
      _ => 0,
    };
    final List<double> values = List<double>.filled(
      count,
      0.0,
      growable: false,
    );
    for (int i = 0; i < count; i++) {
      final int itemOffset =
          header.dataOffset +
          (switch (header.type) {
            _miDouble => i * 8,
            _miSingle || _miInt32 || _miUint32 => i * 4,
            _miInt16 || _miUint16 => i * 2,
            _ => i,
          });
      values[i] = switch (header.type) {
        _miDouble => data.getFloat64(itemOffset, Endian.little),
        _miSingle => data.getFloat32(itemOffset, Endian.little),
        _miInt32 => data.getInt32(itemOffset, Endian.little).toDouble(),
        _miUint32 => data.getUint32(itemOffset, Endian.little).toDouble(),
        _miInt16 => data.getInt16(itemOffset, Endian.little).toDouble(),
        _miUint16 => data.getUint16(itemOffset, Endian.little).toDouble(),
        _miInt8 => data.getInt8(itemOffset).toDouble(),
        _miUint8 => data.getUint8(itemOffset).toDouble(),
        _ => double.nan,
      };
    }
    return values;
  }

  String _readCharBytes(_MatElementHeader header) {
    return ascii
        .decode(
          bytes.sublist(header.dataOffset, header.dataOffset + header.numBytes),
          allowInvalid: true,
        )
        .replaceAll('\u0000', '')
        .trim();
  }

  String _readCharacterData(_MatElementHeader header, List<int> dimensions) {
    if (header.type == _miUint16) {
      final int count = header.numBytes ~/ 2;
      final List<int> codeUnits = List<int>.generate(
        count,
        (int index) =>
            data.getUint16(header.dataOffset + (index * 2), Endian.little),
        growable: false,
      );
      return String.fromCharCodes(codeUnits).replaceAll('\u0000', '').trim();
    }
    return _readCharBytes(header);
  }

  List<String> _readFieldNames(_MatElementHeader header, int fieldNameLength) {
    final Uint8List raw = bytes.sublist(
      header.dataOffset,
      header.dataOffset + header.numBytes,
    );
    final List<String> fieldNames = <String>[];
    for (
      int offset = 0;
      offset + fieldNameLength <= raw.length;
      offset += fieldNameLength
    ) {
      final String fieldName = ascii
          .decode(
            raw.sublist(offset, offset + fieldNameLength),
            allowInvalid: true,
          )
          .replaceAll('\u0000', '')
          .trim();
      if (fieldName.isNotEmpty) {
        fieldNames.add(fieldName);
      }
    }
    return fieldNames;
  }
}

class _MatElementHeader {
  const _MatElementHeader({
    required this.type,
    required this.numBytes,
    required this.dataOffset,
    required this.nextOffset,
  });

  final int type;
  final int numBytes;
  final int dataOffset;
  final int nextOffset;
}

class _ParsedMatrix {
  const _ParsedMatrix({required this.name, required this.value});

  final String name;
  final _MatValue value;
}

_EdfHeader _parseEdfHeader(Uint8List bytes) {
  String readAscii(int start, int length) {
    return ascii
        .decode(bytes.sublist(start, start + length), allowInvalid: true)
        .trim();
  }

  return _EdfHeader(
    headerBytes: int.parse(readAscii(184, 8)),
    numDataRecords: int.parse(readAscii(236, 8)),
    recordDurationSeconds: double.parse(readAscii(244, 8)),
    numSignals: int.parse(readAscii(252, 4)),
  );
}

List<_EdfSignalHeader> _parseEdfSignalHeaders(
  Uint8List bytes,
  _EdfHeader header,
) {
  String readAscii(int start, int length) {
    return ascii
        .decode(bytes.sublist(start, start + length), allowInvalid: true)
        .trim();
  }

  int offset = 256;
  final List<String> labels = List<String>.generate(
    header.numSignals,
    (int i) => readAscii(offset + (i * 16), 16),
  );
  offset += header.numSignals * 16;

  offset += header.numSignals * 80; // transducer
  offset += header.numSignals * 8; // physical dimension

  final List<double> physicalMins = List<double>.generate(
    header.numSignals,
    (int i) => double.parse(readAscii(offset + (i * 8), 8)),
  );
  offset += header.numSignals * 8;

  final List<double> physicalMaxs = List<double>.generate(
    header.numSignals,
    (int i) => double.parse(readAscii(offset + (i * 8), 8)),
  );
  offset += header.numSignals * 8;

  final List<int> digitalMins = List<int>.generate(
    header.numSignals,
    (int i) => int.parse(readAscii(offset + (i * 8), 8)),
  );
  offset += header.numSignals * 8;

  final List<int> digitalMaxs = List<int>.generate(
    header.numSignals,
    (int i) => int.parse(readAscii(offset + (i * 8), 8)),
  );
  offset += header.numSignals * 8;

  offset += header.numSignals * 80; // prefiltering

  final List<int> samplesPerRecord = List<int>.generate(
    header.numSignals,
    (int i) => int.parse(readAscii(offset + (i * 8), 8)),
  );

  return List<_EdfSignalHeader>.generate(header.numSignals, (int i) {
    return _EdfSignalHeader(
      label: labels[i],
      physicalMin: physicalMins[i],
      physicalMax: physicalMaxs[i],
      digitalMin: digitalMins[i],
      digitalMax: digitalMaxs[i],
      samplesPerRecord: samplesPerRecord[i],
    );
  });
}

class _EdfHeader {
  const _EdfHeader({
    required this.headerBytes,
    required this.numDataRecords,
    required this.recordDurationSeconds,
    required this.numSignals,
  });

  final int headerBytes;
  final int numDataRecords;
  final double recordDurationSeconds;
  final int numSignals;
}

class _EdfSignalHeader {
  const _EdfSignalHeader({
    required this.label,
    required this.physicalMin,
    required this.physicalMax,
    required this.digitalMin,
    required this.digitalMax,
    required this.samplesPerRecord,
  });

  final String label;
  final double physicalMin;
  final double physicalMax;
  final int digitalMin;
  final int digitalMax;
  final int samplesPerRecord;

  double sampleRate(double recordDurationSeconds) {
    return samplesPerRecord / recordDurationSeconds;
  }

  double toPhysicalValue(int digitalValue) {
    if (digitalMax == digitalMin) {
      return digitalValue.toDouble();
    }
    final double scale =
        (physicalMax - physicalMin) / (digitalMax - digitalMin);
    return physicalMin + ((digitalValue - digitalMin) * scale);
  }
}

class _DatasetAliasHeader extends StatelessWidget {
  const _DatasetAliasHeader();

  @override
  Widget build(BuildContext context) {
    const TextStyle style = TextStyle(fontWeight: FontWeight.w700);
    return const Row(
      children: <Widget>[
        Expanded(flex: 4, child: Text('Filename', style: style)),
        SizedBox(width: 12),
        Expanded(flex: 3, child: Text('Name', style: style)),
        SizedBox(width: 12),
        SizedBox(width: 72, child: Text('Rename', style: style)),
      ],
    );
  }
}

class _DatasetAliasField extends StatefulWidget {
  const _DatasetAliasField({
    super.key,
    required this.sourceName,
    required this.currentValue,
    required this.rename,
    required this.onChanged,
    required this.onRenameChanged,
  });

  final String sourceName;
  final String currentValue;
  final bool rename;
  final ValueChanged<String> onChanged;
  final void Function(bool rename, String value) onRenameChanged;

  @override
  State<_DatasetAliasField> createState() => _DatasetAliasFieldState();
}

class _DatasetAliasFieldState extends State<_DatasetAliasField> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.currentValue);
  }

  @override
  void didUpdateWidget(covariant _DatasetAliasField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.currentValue != widget.currentValue &&
        _controller.text != widget.currentValue) {
      _controller.value = TextEditingValue(
        text: widget.currentValue,
        selection: TextSelection.collapsed(offset: widget.currentValue.length),
      );
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Expanded(
          flex: 4,
          child: Text(widget.sourceName, overflow: TextOverflow.ellipsis),
        ),
        const SizedBox(width: 12),
        Expanded(
          flex: 3,
          child: TextField(
            controller: _controller,
            enabled: widget.rename,
            decoration: const InputDecoration(
              hintText: 'Optional name',
              isDense: true,
              border: OutlineInputBorder(),
            ),
            onChanged: widget.onChanged,
          ),
        ),
        const SizedBox(width: 12),
        SizedBox(
          width: 72,
          child: Align(
            alignment: Alignment.centerLeft,
            child: Checkbox(
              value: widget.rename,
              onChanged: (bool? value) {
                widget.onRenameChanged(value ?? false, _controller.text);
              },
            ),
          ),
        ),
      ],
    );
  }
}
