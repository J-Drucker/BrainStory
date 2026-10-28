import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../model/dataset.dart';
import '../platform/file_save_resolve.dart';
import 'node_type.dart';

class ExportNodeType extends NodeType {
  @override
  String get title => 'Export';

  @override
  NodeCategory get category => NodeCategory.endpoints;

  @override
  String get subcategory => 'Export';

  @override
  Map<String, dynamic> get defaultParams => {
    'selectedDatasetIds': <String>[],
    'selectedArtifacts': <String>['metadata'],
    'formats': <String>['csv'],
    'separateDatasets': true,
    'separateArtifacts': true,
    'shape': 'long',
  };

  @override
  List<PortSpec> get inputs => const [
    PortSpec(name: 'signal', type: PortType.signal),
    PortSpec(name: 'markers', type: PortType.markers),
    PortSpec(name: 'matrix', type: PortType.matrixTransformation),
    PortSpec(name: 'table', type: PortType.metadata),
  ];

  @override
  List<PortSpec> get outputs => const [];

  @override
  Widget buildBody(
    Map<String, dynamic> params, {
    required Map<String, Dataset> datasets,
    required void Function(void Function()) setState,
  }) {
    params.putIfAbsent('selectedArtifacts', () => <String>['metadata']);
    params.putIfAbsent('formats', () => <String>['csv']);
    params.putIfAbsent('separateDatasets', () => true);
    params.putIfAbsent('separateArtifacts', () => true);
    params.putIfAbsent('shape', () => 'long');
    final Set<String> selectedArtifacts = selectedExportArtifacts(
      params,
    ).map((NodePersistenceArtifact artifact) => artifact.name).toSet();
    final Set<String> formats =
        (params['formats'] as List<dynamic>? ?? <dynamic>[])
            .map((dynamic value) => value.toString())
            .toSet();
    final List<String> locations =
        (params['exportedLocations'] as List<dynamic>? ?? const <dynamic>[])
            .map((dynamic value) => value.toString())
            .toList(growable: false);

    void toggleArtifact(String name, bool selected) {
      setState(() {
        selected ? selectedArtifacts.add(name) : selectedArtifacts.remove(name);
        params['selectedArtifacts'] = selectedArtifacts.toList()..sort();
      });
    }

    void toggleFormat(String name, bool selected) {
      setState(() {
        selected ? formats.add(name) : formats.remove(name);
        params['formats'] = formats.toList()..sort();
      });
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        const Text('Artifacts', style: TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: NodePersistenceArtifact.values
              .map(
                (NodePersistenceArtifact artifact) => FilterChip(
                  label: Text(exportArtifactLabel(artifact)),
                  selected: selectedArtifacts.contains(artifact.name),
                  onSelected: (bool selected) =>
                      toggleArtifact(artifact.name, selected),
                ),
              )
              .toList(growable: false),
        ),
        const Divider(height: 24),
        const Text('Formats', style: TextStyle(fontWeight: FontWeight.w700)),
        Wrap(
          spacing: 18,
          children: <Widget>[
            FilterChip(
              label: const Text('CSV'),
              selected: formats.contains('csv'),
              onSelected: (bool selected) => toggleFormat('csv', selected),
            ),
            FilterChip(
              label: const Text('JSON'),
              selected: formats.contains('json'),
              onSelected: (bool selected) => toggleFormat('json', selected),
            ),
          ],
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Separate file for every dataset'),
          value: params['separateDatasets'] != false,
          onChanged: (bool value) =>
              setState(() => params['separateDatasets'] = value),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Separate file for every artifact'),
          value: params['separateArtifacts'] != false,
          onChanged: (bool value) =>
              setState(() => params['separateArtifacts'] = value),
        ),
        const Text('Layout', style: TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        SegmentedButton<String>(
          segments: const <ButtonSegment<String>>[
            ButtonSegment<String>(value: 'long', label: Text('Long')),
            ButtonSegment<String>(value: 'wide', label: Text('Wide')),
          ],
          selected: <String>{params['shape']?.toString() ?? 'long'},
          onSelectionChanged: (Set<String> value) =>
              setState(() => params['shape'] = value.single),
        ),
        if (locations.isNotEmpty) ...<Widget>[
          const Divider(height: 24),
          const Text(
            'Last export',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
          for (final String location in locations)
            SelectableText(location, style: const TextStyle(fontSize: 12)),
        ],
      ],
    );
  }

  @override
  Future<void> run(Dataset dataset, Map<String, dynamic> params) async {}
}

Set<NodePersistenceArtifact> selectedExportArtifacts(
  Map<String, dynamic> params,
) {
  final Set<String> names =
      (params['selectedArtifacts'] as List<dynamic>? ?? const <dynamic>[])
          .map((dynamic value) => value.toString())
          .toSet();
  return NodePersistenceArtifact.values
      .where(
        (NodePersistenceArtifact artifact) => names.contains(artifact.name),
      )
      .toSet();
}

NodeArtifactExportOptions exportOptionsFromParams(Map<String, dynamic> params) {
  final Set<String> formatNames =
      (params['formats'] as List<dynamic>? ?? const <dynamic>['csv'])
          .map((dynamic value) => value.toString())
          .toSet();
  final Set<NodeArtifactExportFormat> formats = NodeArtifactExportFormat.values
      .where(
        (NodeArtifactExportFormat format) => formatNames.contains(format.name),
      )
      .toSet();
  return NodeArtifactExportOptions(
    formats: formats,
    separateDatasets: params['separateDatasets'] != false,
    separateArtifacts: params['separateArtifacts'] != false,
    shape: params['shape'] == 'wide'
        ? NodeArtifactExportShape.wide
        : NodeArtifactExportShape.long,
  );
}

String exportArtifactLabel(NodePersistenceArtifact artifact) =>
    switch (artifact) {
      NodePersistenceArtifact.timeSeries => 'Time series',
      NodePersistenceArtifact.channelNames => 'Channel names',
      NodePersistenceArtifact.channelCoordinates => 'Channel coordinates',
      NodePersistenceArtifact.impedance => 'Impedance',
      NodePersistenceArtifact.markers => 'Markers',
      NodePersistenceArtifact.segmentedTimeSeries => 'Segments',
      NodePersistenceArtifact.spectrum => 'Spectrum',
      NodePersistenceArtifact.fooofResult => 'FOOOF result',
      NodePersistenceArtifact.featureTable => 'Feature table',
      NodePersistenceArtifact.gaussianMixture => 'Gaussian mixture',
      NodePersistenceArtifact.bridgeDetection => 'Bridge detection',
      NodePersistenceArtifact.timeFrequency => 'Time-frequency',
      NodePersistenceArtifact.matrixTransformation => 'Transformation matrix',
      NodePersistenceArtifact.metadata => 'Dataset metadata',
    };

String resolveEdfExportFile({
  required Dataset dataset,
  required String outputDirectory,
  required String filenameSuffix,
}) {
  return resolveEdfExportFilePath(
    datasetPath: dataset.path,
    outputDirectory: outputDirectory,
    filenameSuffix: filenameSuffix,
    suggestedBaseName: dataset.label.isEmpty
        ? 'brainstory_signal'
        : dataset.label,
  );
}

String resolveTextExportFile({
  required Dataset dataset,
  required String outputDirectory,
  required String filenameSuffix,
  required String fileExtension,
}) {
  return resolveGenericExportFilePath(
    datasetPath: dataset.path,
    outputDirectory: outputDirectory,
    filenameSuffix: filenameSuffix,
    suggestedBaseName: dataset.label.isEmpty
        ? 'brainstory_export'
        : dataset.label,
    fileExtension: fileExtension,
  );
}

List<int> buildSingleChannelEdfBytes({
  required List<double> samples,
  required double sampleRate,
  required String label,
}) {
  return buildEdfBytes(
    channelSamples: <List<double>>[samples],
    sampleRate: sampleRate,
    labels: <String>[label],
  );
}

List<int> buildEdfBytes({
  required List<List<double>> channelSamples,
  required double sampleRate,
  required List<String> labels,
}) {
  if (channelSamples.isEmpty) {
    throw ArgumentError('Cannot export an empty signal.');
  }
  if (channelSamples.any((List<double> samples) => samples.isEmpty)) {
    throw ArgumentError('Cannot export an empty signal.');
  }

  final int samplesPerRecord = sampleRate.round().clamp(1, 4096);
  final double recordDuration = samplesPerRecord / sampleRate;
  final int maxChannelLength = channelSamples
      .map((List<double> channel) => channel.length)
      .reduce((int left, int right) => left > right ? left : right);
  final int numDataRecords = (maxChannelLength / samplesPerRecord).ceil();
  final int channelCount = channelSamples.length;
  final List<List<double>> paddedChannels = channelSamples
      .map((List<double> samples) {
        final List<double> padded = List<double>.filled(
          numDataRecords * samplesPerRecord,
          0.0,
        );
        for (int i = 0; i < samples.length; i++) {
          padded[i] = samples[i];
        }
        return padded;
      })
      .toList(growable: false);

  final List<double> physicalMins = paddedChannels
      .map(
        (List<double> samples) =>
            samples.reduce((double a, double b) => a < b ? a : b),
      )
      .toList(growable: false);
  final List<double> physicalMaxs = paddedChannels
      .map(
        (List<double> samples) =>
            samples.reduce((double a, double b) => a > b ? a : b),
      )
      .toList(growable: false);

  const int digitalMin = -32768;
  const int digitalMax = 32767;

  String field(String value, int length) {
    final String trimmed = value.length > length
        ? value.substring(0, length)
        : value;
    return trimmed.padRight(length);
  }

  final StringBuffer header = StringBuffer()
    ..write(field('0', 8))
    ..write(field('BrainStory', 80))
    ..write(field('Exported from BrainStory', 80))
    ..write(field(_formatEdfDate(DateTime.now()), 8))
    ..write(field(_formatEdfTime(DateTime.now()), 8))
    ..write(field((256 + (channelCount * 256)).toString(), 8))
    ..write(field('EDF+C', 44))
    ..write(field(numDataRecords.toString(), 8))
    ..write(field(recordDuration.toStringAsFixed(6), 8))
    ..write(field(channelCount.toString(), 4));

  for (int index = 0; index < channelCount; index++) {
    final String label = index < labels.length
        ? labels[index]
        : 'Ch ${index + 1}';
    header.write(field(label, 16));
  }
  for (int index = 0; index < channelCount; index++) {
    header.write(field('', 80));
  }
  for (int index = 0; index < channelCount; index++) {
    header.write(field('uV', 8));
  }
  for (int index = 0; index < channelCount; index++) {
    final double physicalMin = physicalMins[index] == physicalMaxs[index]
        ? physicalMins[index] - 1.0
        : physicalMins[index];
    header.write(field(physicalMin.toStringAsFixed(6), 8));
    physicalMins[index] = physicalMin;
  }
  for (int index = 0; index < channelCount; index++) {
    final double physicalMax = physicalMins[index] == physicalMaxs[index]
        ? physicalMaxs[index] + 1.0
        : physicalMaxs[index];
    header.write(field(physicalMax.toStringAsFixed(6), 8));
    physicalMaxs[index] = physicalMax;
  }
  for (int index = 0; index < channelCount; index++) {
    header.write(field(digitalMin.toString(), 8));
  }
  for (int index = 0; index < channelCount; index++) {
    header.write(field(digitalMax.toString(), 8));
  }
  for (int index = 0; index < channelCount; index++) {
    header.write(field('', 80));
  }
  for (int index = 0; index < channelCount; index++) {
    header.write(field(samplesPerRecord.toString(), 8));
  }
  for (int index = 0; index < channelCount; index++) {
    header.write(field('', 32));
  }

  final BytesBuilder builder = BytesBuilder();
  builder.add(header.toString().codeUnits);

  final List<double> scales = List<double>.generate(channelCount, (int index) {
    return (digitalMax - digitalMin) /
        (physicalMaxs[index] - physicalMins[index]);
  }, growable: false);

  for (int record = 0; record < numDataRecords; record++) {
    for (int channelIndex = 0; channelIndex < channelCount; channelIndex++) {
      final List<double> channel = paddedChannels[channelIndex];
      for (int sampleIndex = 0; sampleIndex < samplesPerRecord; sampleIndex++) {
        final int absoluteIndex = (record * samplesPerRecord) + sampleIndex;
        final double clamped = channel[absoluteIndex].clamp(
          physicalMins[channelIndex],
          physicalMaxs[channelIndex],
        );
        final int digital =
            (digitalMin +
                    ((clamped - physicalMins[channelIndex]) *
                        scales[channelIndex]))
                .round()
                .clamp(digitalMin, digitalMax);
        final int unsigned = digital & 0xFFFF;
        builder.add(<int>[unsigned & 0xFF, (unsigned >> 8) & 0xFF]);
      }
    }
  }

  return builder.takeBytes();
}

String _formatEdfDate(DateTime dateTime) {
  final String day = dateTime.day.toString().padLeft(2, '0');
  final String month = dateTime.month.toString().padLeft(2, '0');
  final String year = (dateTime.year % 100).toString().padLeft(2, '0');
  return '$day.$month.$year';
}

String _formatEdfTime(DateTime dateTime) {
  final String hour = dateTime.hour.toString().padLeft(2, '0');
  final String minute = dateTime.minute.toString().padLeft(2, '0');
  final String second = dateTime.second.toString().padLeft(2, '0');
  return '$hour.$minute.$second';
}
