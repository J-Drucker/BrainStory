import 'dart:convert';

import 'package:brainstory_gui/model/data_artifacts.dart';
import 'package:brainstory_gui/model/dataset.dart';
import 'package:brainstory_gui/nodes/export_edf_node.dart';
import 'package:brainstory_gui/nodes/node_type.dart';
import 'package:brainstory_gui/platform/node_artifact_export.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Dataset dataset;

  setUp(() {
    dataset = Dataset('dataset-1', label: 'Oddball')
      ..path = '/data/oddball.cnt'
      ..loaded = true
      ..timeSeries = TimeSeriesData(
        channelSamples: const <List<double>>[
          <double>[1.0, 2.0],
          <double>[3.0, 4.0],
        ],
        sampleRate: 100.0,
        channelLabels: <String>['Fz', 'Pz'],
      );
  });

  test('long JSON flattens an artifact into path/value records', () {
    final String text = buildNodeArtifactExportText(
      datasets: <Dataset>[dataset],
      selections: const <NodeArtifactExportSelection>{
        NodeArtifactExportSelection(
          datasetId: 'dataset-1',
          artifact: NodePersistenceArtifact.channelNames,
        ),
      },
      format: NodeArtifactExportFormat.json,
      shape: NodeArtifactExportShape.long,
    );

    final List<dynamic> rows = jsonDecode(text) as List<dynamic>;
    expect(rows, hasLength(2));
    expect(rows.first['artifact'], 'channelNames');
    expect(rows.first['path'], '[0]');
    expect(rows.first['value'], 'Fz');
  });

  test('wide CSV separates combined artifacts with a blank row', () {
    final String text = buildNodeArtifactExportText(
      datasets: <Dataset>[dataset],
      selections: const <NodeArtifactExportSelection>{
        NodeArtifactExportSelection(
          datasetId: 'dataset-1',
          artifact: NodePersistenceArtifact.channelNames,
        ),
        NodeArtifactExportSelection(
          datasetId: 'dataset-1',
          artifact: NodePersistenceArtifact.metadata,
        ),
      },
      format: NodeArtifactExportFormat.csv,
      shape: NodeArtifactExportShape.wide,
    );

    expect(text, contains('\n\n'));
    expect(text, contains('"channelNames"'));
    expect(text, contains('"metadata"'));
  });

  test('wide JSON inserts an empty object between artifact blocks', () {
    final String text = buildNodeArtifactExportText(
      datasets: <Dataset>[dataset],
      selections: const <NodeArtifactExportSelection>{
        NodeArtifactExportSelection(
          datasetId: 'dataset-1',
          artifact: NodePersistenceArtifact.channelNames,
        ),
        NodeArtifactExportSelection(
          datasetId: 'dataset-1',
          artifact: NodePersistenceArtifact.metadata,
        ),
      },
      format: NodeArtifactExportFormat.json,
      shape: NodeArtifactExportShape.wide,
    );

    final List<dynamic> blocks = jsonDecode(text) as List<dynamic>;
    expect(blocks, hasLength(3));
    expect(blocks[1], isEmpty);
  });

  test('Export node defaults to metadata as long CSV', () {
    final Map<String, dynamic> params = ExportNodeType().defaultParams;

    expect(selectedExportArtifacts(params), <NodePersistenceArtifact>{
      NodePersistenceArtifact.metadata,
    });
    final NodeArtifactExportOptions options = exportOptionsFromParams(params);
    expect(options.formats, <NodeArtifactExportFormat>{
      NodeArtifactExportFormat.csv,
    });
    expect(options.separateDatasets, isTrue);
    expect(options.separateArtifacts, isTrue);
    expect(options.shape, NodeArtifactExportShape.long);
  });

  test('Export node parses multiple artifacts and JSON wide layout', () {
    final Map<String, dynamic> params = <String, dynamic>{
      'selectedArtifacts': <String>['timeSeries', 'markers', 'unknown'],
      'formats': <String>['json', 'unknown'],
      'separateDatasets': false,
      'separateArtifacts': false,
      'shape': 'wide',
    };

    expect(selectedExportArtifacts(params), <NodePersistenceArtifact>{
      NodePersistenceArtifact.timeSeries,
      NodePersistenceArtifact.markers,
    });
    final NodeArtifactExportOptions options = exportOptionsFromParams(params);
    expect(options.formats, <NodeArtifactExportFormat>{
      NodeArtifactExportFormat.json,
    });
    expect(options.separateDatasets, isFalse);
    expect(options.separateArtifacts, isFalse);
    expect(options.shape, NodeArtifactExportShape.wide);
  });
}
