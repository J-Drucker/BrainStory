import 'dart:math' as math;

import 'package:brainstory_gui/model/data_artifacts.dart';
import 'package:brainstory_gui/model/dataset.dart';
import 'package:brainstory_gui/model/dataset_state.dart';
import 'package:brainstory_gui/model/node.dart';
import 'package:brainstory_gui/nodes/ica_component_rejection_node.dart';
import 'package:brainstory_gui/nodes/import_node.dart';
import 'package:brainstory_gui/nodes/matrix_transform_nodes.dart';
import 'package:brainstory_gui/nodes/visualization_node.dart';
import 'package:brainstory_gui/ui/canvas_logic.dart';
import 'package:brainstory_gui/ui/ica_viewer.dart';
import 'package:brainstory_gui/ui/topomap_view.dart';
import 'package:brainstory_gui/ui/viewer_chrome.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('sensor preview can be cancelled without changing views', (
    tester,
  ) async {
    await _pumpViewer(tester, dataset: _icaDataset(), onApply: (_) async {});
    await tester.tap(find.byKey(const ValueKey<String>('ica-preview')));
    await tester.pump();
    expect(find.text('Preparing sensor preview'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Preparing sensor preview'), findsNothing);
    expect(
      find.byKey(const ValueKey<String>('ica-component-traces')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('ica-preview-traces')),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });
  testWidgets('GED viewer defaults to components and offers topographies', (
    WidgetTester tester,
  ) async {
    final Dataset dataset = _gedDataset();
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: Scaffold(
          body: IcaViewer(
            dataset: dataset,
            mode: ComponentSpaceViewerMode.ged,
            segmentedView: const SizedBox(
              key: ValueKey<String>('ged-segment-view'),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(
      find.byKey(const ValueKey<String>('ica-component-traces')),
      findsOneWidget,
    );
    expect(find.text('Create Apply ICA node'), findsNothing);
    expect(find.text('3 components  •  128.0 Hz'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('ged-segments')));
    await tester.pump();
    expect(
      find.byKey(const ValueKey<String>('ged-segment-view')),
      findsOneWidget,
    );

    await tester.tap(
      find.byKey(const ValueKey<String>('ged-component-traces')),
    );
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey<String>('ged-topographies')));
    await tester.pump();

    expect(find.byType(InterpolatedTopomap), findsNWidgets(3));
    expect(find.textContaining('λ '), findsNWidgets(3));
    expect(find.byType(Checkbox), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('GED topography bounds use robust symmetric percentiles', () {
    final List<TopomapPointValue> points = <TopomapPointValue>[
      for (int index = 0; index < 20; index++)
        TopomapPointValue(
          label: 'C$index',
          coordinate: ChannelCoordinate(
            label: 'C$index',
            x: index.toDouble(),
            y: 0,
            z: 0,
          ),
          value: index == 0
              ? -100
              : index == 19
              ? 100
              : index - 10.0,
        ),
    ];

    final TopomapValueBounds bounds = gedTopographyBounds(points);

    expect(bounds.min, closeTo(-8.1, 1e-9));
    expect(bounds.max, closeTo(8.1, 1e-9));
  });

  testWidgets('ICA selection supports preview, reset, and node creation', (
    WidgetTester tester,
  ) async {
    final Dataset dataset = _icaDataset();
    Set<int>? applied;
    await _pumpViewer(
      tester,
      dataset: dataset,
      onApply: (Set<int> excluded) async {
        applied = excluded;
      },
    );

    await tester.tap(
      find.byKey(const ValueKey<String>('ica-component-label-0')),
    );
    await tester.pump();
    expect(find.text('1 excluded'), findsOneWidget);
    expect(
      tester
          .widget<Checkbox>(
            find.byKey(const ValueKey<String>('ica-component-checkbox-0')),
          )
          .value,
      isTrue,
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('ica-component-topo-0')),
    );
    await tester.pump();
    expect(find.text('0 excluded'), findsOneWidget);
    await tester.tap(
      find.byKey(const ValueKey<String>('ica-component-topo-0')),
    );
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey<String>('ica-preview')));
    await tester.pump();
    expect(find.text('Preparing sensor preview'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.text('sensor preview'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('ica-preview-traces')),
      findsOneWidget,
    );

    expect(find.text('Create Apply ICA node'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('ica-create-node')));
    await tester.pumpAndSettle();
    expect(applied, <int>{0});

    await tester.tap(find.byKey(const ValueKey<String>('ica-reset')));
    await tester.pump();
    expect(find.text('0 excluded'), findsOneWidget);
    expect(find.text('components'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('ICA viewer remains usable without channel coordinates', (
    WidgetTester tester,
  ) async {
    final Dataset dataset = _icaDataset(includeCoordinates: false);
    await _pumpViewer(tester, dataset: dataset, onApply: (_) async {});

    expect(
      find.byKey(const ValueKey<String>('ica-missing-coordinates')),
      findsWidgets,
    );
    expect(
      find.byKey(const ValueKey<String>('ica-component-traces')),
      findsOneWidget,
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('ica-component-topo-0')),
    );
    await tester.pump();
    expect(find.text('1 excluded'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('ICA traces keep labels fixed and expose timeline controls', (
    WidgetTester tester,
  ) async {
    await _pumpViewer(tester, dataset: _icaDataset(), onApply: (_) async {});

    expect(
      find.byKey(const ValueKey<String>('ica-frozen-labels')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey<String>('ica-time-axis')), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('ica-timeline-slider')),
      findsOneWidget,
    );
    expect(find.text('IC 1'), findsWidgets);
    expect(find.byType(ViewerTraceSurface), findsOneWidget);
    expect(find.byType(ViewerScaleCluster), findsOneWidget);
    expect(find.byType(ViewerTimeAxisBar), findsOneWidget);
    expect(find.byType(ViewerTimelineBar), findsOneWidget);
  });

  test('ICA component traces stay warm and sensor previews stay cool', () {
    final HSLColor component = HSLColor.fromColor(icaComponentTraceColor(0));
    final HSLColor sensor = HSLColor.fromColor(icaSensorTraceColor(0));

    expect(component.hue, inInclusiveRange(0, 60));
    expect(sensor.hue, inInclusiveRange(170, 240));
  });

  testWidgets('ICA topomaps use the lighter review palette', (
    WidgetTester tester,
  ) async {
    await _pumpViewer(tester, dataset: _icaDataset(), onApply: (_) async {});

    final InterpolatedTopomap topomap = tester.widget<InterpolatedTopomap>(
      find.byType(InterpolatedTopomap).first,
    );
    expect(topomap.scale.palette, const <Color>[
      Color(0xFF26B9F0),
      Color(0xFF929499),
      Color(0xFFF45B48),
    ]);
    expect(
      tester
          .widget<Checkbox>(
            find.byKey(const ValueKey<String>('ica-separate-topo-scales')),
          )
          .value,
      isTrue,
    );
  });

  test('ICA topomap display values are mean-centered log magnitudes', () {
    final List<double> values = meanCenteredIcaTopographyLogValues(
      const <double>[101, 102, 110],
    );
    final List<double> shifted = meanCenteredIcaTopographyLogValues(
      const <double>[1101, 1102, 1110],
    );

    expect(values[0], isNegative);
    expect(values[1], isNegative);
    expect(values[2], 1.0);
    expect(
      values.map((double value) => value.abs()).reduce(math.max),
      closeTo(1.0, 1.0e-12),
    );
    for (int index = 0; index < values.length; index++) {
      expect(shifted[index], closeTo(values[index], 1.0e-12));
    }
    expect(
      meanCenteredIcaTopographyLogValues(const <double>[5, 5, 5]),
      const <double>[0, 0, 0],
    );
  });

  testWidgets('ICA Control-scroll zooms component traces vertically', (
    WidgetTester tester,
  ) async {
    await _pumpViewer(tester, dataset: _icaDataset(), onApply: (_) async {});
    final Finder traces = find.byKey(
      const ValueKey<String>('ica-component-traces'),
    );
    final CustomPainter before = tester.widget<CustomPaint>(traces).painter!;

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendEventToBinding(
      PointerScrollEvent(
        position: tester.getCenter(
          find.byKey(const ValueKey<String>('ica-trace-viewport')),
        ),
        scrollDelta: Offset(0, -20),
      ),
    );
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();

    final CustomPainter after = tester.widget<CustomPaint>(traces).painter!;
    expect(identical(after, before), isFalse);
  });

  testWidgets('non-converged ICA is warned and cannot create a node', (
    WidgetTester tester,
  ) async {
    final Dataset dataset = _icaDataset(converged: false);
    await _pumpViewer(tester, dataset: dataset, onApply: (_) async {});

    expect(
      find.byKey(const ValueKey<String>('ica-nonconvergence-warning')),
      findsOneWidget,
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('ica-component-label-0')),
    );
    await tester.pump();
    final FilledButton apply = tester.widget<FilledButton>(
      find.byKey(const ValueKey<String>('ica-create-node')),
    );
    expect(apply.onPressed, isNull);
  });

  test(
    'ICA rejection reconstructs sensors and preserves signal metadata',
    () async {
      final Dataset dataset = _icaDataset();
      final TimeSeriesData activations = dataset.timeSeries!;
      await IcaComponentRejectionNodeType().run(dataset, <String, dynamic>{
        'excludedComponents': <int>[1],
      });

      final TimeSeriesData clean = dataset.timeSeries!;
      expect(clean.channelLabels, <String>['Fz', 'Cz', 'Pz']);
      expect(clean.sampleRate, activations.sampleRate);
      expect(clean.channelCoordinates, contains('Fz'));
      expect(clean.markers, activations.markers);
      expect(clean.factors, activations.factors);
      expect(clean.impedanceData?.channelCount, 3);
      expect(clean.channels[0], <double>[11, 12, 13, 14]);
      expect(clean.channels[1], <double>[20, 20, 20, 20]);
      expect(clean.channels[2], <double>[35, 36, 37, 38]);
      expect(clean.source, contains('IC 2'));
    },
  );

  test(
    'ICA rejection applies its transform to compatible sensor data',
    () async {
      final Dataset dataset = _icaDataset();
      dataset.timeSeries = TimeSeriesData(
        channelSamples: const <List<double>>[
          <double>[11, 12, 13, 14],
          <double>[23, 24, 25, 26],
          <double>[35, 36, 37, 38],
        ],
        sampleRate: 128,
        channelLabels: const <String>['Fz', 'Cz', 'Pz'],
        markers: const <TimeMarker>[
          TimeMarker(onsetMicros: 1000, label: 'target event'),
        ],
        source: 'compatible branch',
      );

      await IcaComponentRejectionNodeType().run(dataset, <String, dynamic>{
        'excludedComponents': <int>[1],
      });

      final TimeSeriesData clean = dataset.timeSeries!;
      expect(clean.channels[0], <double>[11, 12, 13, 14]);
      expect(clean.channels[1], <double>[20, 20, 20, 20]);
      expect(clean.channels[2], <double>[35, 36, 37, 38]);
      expect(clean.markers.single.label, 'target event');
      expect(clean.source, contains('compatible branch'));
    },
  );

  test('ICA rejection leaves channels outside the fit unchanged', () async {
    final Dataset dataset = Dataset('subset-apply');
    dataset.timeSeries = TimeSeriesData(
      channelSamples: const <List<double>>[
        <double>[11, 12, 13],
        <double>[101, 102, 103],
        <double>[31, 32, 33],
      ],
      sampleRate: 128,
      channelLabels: const <String>['Fz', 'Cz', 'Pz'],
    );
    dataset.matrixTransformation = const MatrixTransformationData(
      matrix: <List<double>>[
        <double>[1, 0],
        <double>[0, 1],
      ],
      unmixingMatrix: <List<double>>[
        <double>[1, 0],
        <double>[0, 1],
      ],
      mixingMatrix: <List<double>>[
        <double>[1, 0],
        <double>[0, 1],
      ],
      channelMeans: <double>[10, 30],
      originalChannelLabels: <String>['Fz', 'Pz'],
      sourceChannelLabels: <String>['Fz', 'Cz', 'Pz'],
      selectedChannelIndices: <int>[0, 2],
      originalSampleRate: 128,
      componentLabels: <String>['IC 1', 'IC 2'],
    );

    await IcaComponentRejectionNodeType().run(dataset, <String, dynamic>{
      'excludedComponents': <int>[0],
    });

    expect(dataset.timeSeries!.channels[0], <double>[10, 10, 10]);
    expect(dataset.timeSeries!.channels[1], <double>[101, 102, 103]);
    expect(dataset.timeSeries!.channels[2], <double>[31, 32, 33]);
  });

  test(
    'ICA rejection applies independent exclusions to each dataset',
    () async {
      final Dataset first = _icaDataset(id: 'ica-first');
      final Dataset second = _icaDataset(id: 'ica-second');
      final Map<String, dynamic> params = <String, dynamic>{
        'excludedComponents': <int>[],
        'excludedComponentsByDataset': <String, List<int>>{
          first.id: <int>[0],
          second.id: <int>[2],
        },
      };

      await IcaComponentRejectionNodeType().run(first, params);
      await IcaComponentRejectionNodeType().run(second, params);

      expect(first.timeSeries!.channels[0], <double>[10, 10, 10, 10]);
      expect(first.timeSeries!.channels[2], <double>[35, 36, 37, 38]);
      expect(second.timeSeries!.channels[0], <double>[11, 12, 13, 14]);
      expect(second.timeSeries!.channels[2], <double>[30, 30, 30, 30]);
    },
  );

  test('ICA rejection refuses incompatible sensor metadata', () async {
    final Dataset dataset = _icaDataset();
    dataset.timeSeries = TimeSeriesData(
      channelSamples: const <List<double>>[
        <double>[1, 2],
        <double>[3, 4],
        <double>[5, 6],
      ],
      sampleRate: 256,
      channelLabels: const <String>['Fz', 'Pz', 'Cz'],
    );

    await expectLater(
      IcaComponentRejectionNodeType().run(dataset, <String, dynamic>{
        'excludedComponents': <int>[],
      }),
      throwsArgumentError,
    );

    dataset.timeSeries = TimeSeriesData(
      channelSamples: const <List<double>>[
        <double>[1, 2],
        <double>[3, 4],
        <double>[5, 6],
      ],
      sampleRate: 256,
      channelLabels: const <String>['Fz', 'Cz', 'Pz'],
    );
    await expectLater(
      IcaComponentRejectionNodeType().run(dataset, <String, dynamic>{
        'excludedComponents': <int>[],
      }),
      throwsArgumentError,
    );
  });

  test(
    'applying exclusions creates then updates one downstream graph node',
    () async {
      final CanvasLogic logic = CanvasLogic();
      final Dataset dataset = _icaDataset();
      final Dataset pendingDataset = _icaDataset(id: 'pending-ica')
        ..label = 'Pending ICA';
      logic.datasets[pendingDataset.id] = pendingDataset;
      logic.datasets[dataset.id] = dataset;
      logic.addNode(ImportNodeType());
      logic.addNode(ICANodeType());
      final NodeModel input = logic.nodes[0];
      final NodeModel source = logic.nodes[1];
      input.datasetStates[dataset.id] = DatasetState.done;
      source.datasetStates[dataset.id] = DatasetState.done;
      input.datasetStates[pendingDataset.id] = DatasetState.done;
      source.datasetStates[pendingDataset.id] = DatasetState.done;
      logic.connections.add(<String, dynamic>{
        'fromNode': input.id,
        'fromPort': 0,
        'toNode': source.id,
        'toPort': 0,
      });

      final String created = await logic.persistIcaComponentExclusions(
        viewerNodeId: source.id,
        dataset: dataset,
        excludedComponents: <int>{0},
      );
      final NodeModel rejection = logic.nodes.firstWhere(
        (NodeModel node) => node.type is IcaComponentRejectionNodeType,
      );
      expect(created, 'Created Apply ICA.');
      expect(rejection.datasetStates[dataset.id], DatasetState.notReady);
      expect(rejection.params['excludedComponents'], <int>[0]);
      expect(
        rejection.params['selectedDatasetIds'],
        unorderedEquals(<String>[dataset.id, pendingDataset.id]),
      );
      expect(rejection.params['excludedComponentsByDataset'], <String, dynamic>{
        dataset.id: <int>[0],
      });
      expect(
        logic.connections,
        isNot(
          contains(
            predicate<Map<String, dynamic>>(
              (Map<String, dynamic> connection) =>
                  connection['fromNode'] == input.id &&
                  connection['toNode'] == rejection.id,
            ),
          ),
        ),
      );
      expect(
        logic.connections,
        contains(
          predicate<Map<String, dynamic>>(
            (Map<String, dynamic> connection) =>
                connection['fromNode'] == source.id &&
                connection['fromPort'] == 1 &&
                connection['toNode'] == rejection.id &&
                connection['toPort'] == 1,
          ),
        ),
      );
      await expectLater(
        logic.runThisStep(rejection.id, datasetIds: <String>{dataset.id}),
        throwsA(
          isA<StateError>().having(
            (StateError error) => error.message.toString(),
            'message',
            contains('two explicit direct parents'),
          ),
        ),
      );

      final String updated = await logic.persistIcaComponentExclusions(
        viewerNodeId: source.id,
        dataset: dataset,
        excludedComponents: <int>{1, 2},
      );
      expect(updated, 'Updated Apply ICA.');
      expect(
        logic.nodes.where(
          (NodeModel node) => node.type is IcaComponentRejectionNodeType,
        ),
        hasLength(1),
      );
      expect(rejection.params['excludedComponents'], <int>[1, 2]);
      expect(rejection.params['excludedComponentsByDataset'], <String, dynamic>{
        dataset.id: <int>[1, 2],
      });

      final String secondUpdated = await logic.persistIcaComponentExclusions(
        viewerNodeId: source.id,
        dataset: pendingDataset,
        excludedComponents: <int>{2},
      );
      expect(secondUpdated, 'Updated Apply ICA.');
      expect(
        logic.nodes.where(
          (NodeModel node) => node.type is IcaComponentRejectionNodeType,
        ),
        hasLength(1),
      );
      expect(rejection.params['excludedComponentsByDataset'], <String, dynamic>{
        dataset.id: <int>[1, 2],
        pendingDataset.id: <int>[2],
      });
      expect(
        IcaComponentRejectionNodeType.excludedComponents(
          rejection.params,
          datasetId: dataset.id,
        ),
        <int>{1, 2},
      );
      expect(
        IcaComponentRejectionNodeType.excludedComponents(
          rejection.params,
          datasetId: pendingDataset.id,
        ),
        <int>{2},
      );
    },
  );

  test('visualization routing recognizes ICA artifacts', () {
    final CanvasLogic logic = CanvasLogic();
    logic.addNode(ICANodeType());
    expect(
      logic.visualizationViewForNodeAndDatasets(logic.nodes.single, <Dataset>[
        _icaDataset(),
      ]),
      'ica',
    );
  });

  test('visualization routing recognizes GED component artifacts', () {
    final CanvasLogic logic = CanvasLogic();
    logic.addNode(EigenvalueDecompositionNodeType());
    expect(
      logic.visualizationViewForNodeAndDatasets(logic.nodes.single, <Dataset>[
        _gedDataset(),
      ]),
      'ged',
    );
  });

  test('ICA viewer only offers datasets with completed ICA output', () {
    final CanvasLogic logic = CanvasLogic();
    final Dataset complete = _icaDataset(id: 'complete');
    final Dataset pending = _icaDataset(id: 'pending');
    logic.datasets[complete.id] = complete;
    logic.datasets[pending.id] = pending;
    logic.addNode(ImportNodeType());
    logic.addNode(ICANodeType());
    logic.addNode(VisualizationNodeType());
    final NodeModel input = logic.nodes[0];
    final NodeModel ica = logic.nodes[1];
    final NodeModel viewer = logic.nodes[2];
    input.datasetStates[complete.id] = DatasetState.done;
    input.datasetStates[pending.id] = DatasetState.done;
    ica.datasetStates[complete.id] = DatasetState.done;
    ica.datasetStates[pending.id] = DatasetState.ready;
    logic.connections.add(<String, dynamic>{
      'fromNode': input.id,
      'fromPort': 0,
      'toNode': ica.id,
      'toPort': 0,
    });
    logic.connections.add(<String, dynamic>{
      'fromNode': ica.id,
      'fromPort': 0,
      'toNode': viewer.id,
      'toPort': 0,
    });

    final List<VisualizationSourceRef> refs = logic
        .visualizationSourceRefsForNode(viewer.id);
    expect(refs.map((VisualizationSourceRef ref) => ref.datasetId), <String>[
      complete.id,
    ]);
  });
}

Future<void> _pumpViewer(
  WidgetTester tester, {
  required Dataset dataset,
  required Future<void> Function(Set<int>) onApply,
}) async {
  tester.view.physicalSize = const Size(1280, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData.dark(),
      home: Scaffold(
        body: Padding(
          padding: const EdgeInsets.all(16),
          child: IcaViewer(dataset: dataset, onCreateNode: onApply),
        ),
      ),
    ),
  );
  await tester.pump();
}

Dataset _icaDataset({
  String id = 'ica-dataset',
  bool includeCoordinates = true,
  bool converged = true,
}) {
  final Dataset dataset = Dataset(id, label: 'ICA example');
  const List<String> sensorLabels = <String>['Fz', 'Cz', 'Pz'];
  const List<String> componentLabels = <String>['IC 1', 'IC 2', 'IC 3'];
  const Map<String, ChannelCoordinate> coordinates =
      <String, ChannelCoordinate>{
        'Fz': ChannelCoordinate(label: 'Fz', x: 0, y: 0.7, z: 0.7),
        'Cz': ChannelCoordinate(label: 'Cz', x: 0, y: 0, z: 1),
        'Pz': ChannelCoordinate(label: 'Pz', x: 0, y: -0.7, z: 0.7),
      };
  dataset.timeSeries = TimeSeriesData(
    channelSamples: const <List<double>>[
      <double>[1, 2, 3, 4],
      <double>[3, 4, 5, 6],
      <double>[5, 6, 7, 8],
    ],
    sampleRate: 128,
    channelLabels: componentLabels,
    markers: const <TimeMarker>[TimeMarker(onsetMicros: 1000, label: 'event')],
    factors: const <Factor>[Factor(name: 'condition')],
    source: 'synthetic -> ICA',
  );
  dataset.matrixTransformation = MatrixTransformationData(
    matrix: const <List<double>>[
      <double>[1, 0, 0],
      <double>[0, 1, 0],
      <double>[0, 0, 1],
    ],
    unmixingMatrix: const <List<double>>[
      <double>[1, 0, 0],
      <double>[0, 1, 0],
      <double>[0, 0, 1],
    ],
    mixingMatrix: const <List<double>>[
      <double>[1, 0, 0],
      <double>[0, 1, 0],
      <double>[0, 0, 1],
    ],
    channelMeans: const <double>[10, 20, 30],
    originalChannelLabels: sensorLabels,
    originalSampleRate: 128,
    originalChannelCoordinates: includeCoordinates
        ? coordinates
        : const <String, ChannelCoordinate>{},
    originalImpedanceData: ImpedanceData(
      channelLabels: sensorLabels,
      measurementTimesMicros: const <int>[0],
      ohmsByChannel: const <List<double?>>[
        <double?>[5000],
        <double?>[6000],
        <double?>[7000],
      ],
    ),
    componentLabels: componentLabels,
    componentEnergies: const <double>[0.5, 0.3, 0.2],
    algorithm: 'FastICA',
    converged: converged,
    iterationCount: converged ? 12 : 200,
    tolerance: 0.0001,
    maxIterations: 200,
    seed: 42,
  );
  return dataset;
}

Dataset _gedDataset() {
  final Dataset dataset = Dataset('ged-dataset', label: 'GED example');
  const List<String> sensorLabels = <String>['Fz', 'Cz', 'Pz'];
  const List<String> componentLabels = <String>['GED 1', 'GED 2', 'GED 3'];
  dataset.timeSeries = TimeSeriesData(
    channelSamples: const <List<double>>[
      <double>[1, 2, 1, 0],
      <double>[0, 1, 0, -1],
      <double>[2, 0, -2, 0],
    ],
    sampleRate: 128,
    channelLabels: componentLabels,
    source: 'synthetic -> GED',
  );
  dataset.matrixTransformation = const MatrixTransformationData(
    matrix: <List<double>>[
      <double>[1, 0, 0],
      <double>[0, 1, 0],
      <double>[0, 0, 1],
    ],
    unmixingMatrix: <List<double>>[
      <double>[1, 0, 0],
      <double>[0, 1, 0],
      <double>[0, 0, 1],
    ],
    originalChannelLabels: sensorLabels,
    originalSampleRate: 128,
    originalChannelCoordinates: <String, ChannelCoordinate>{
      'Fz': ChannelCoordinate(label: 'Fz', x: 0, y: 0.7, z: 0.7),
      'Cz': ChannelCoordinate(label: 'Cz', x: 0, y: 0, z: 1),
      'Pz': ChannelCoordinate(label: 'Pz', x: 0, y: -0.7, z: 0.7),
    },
    componentLabels: componentLabels,
    componentEnergies: <double>[4.2, 1.1, 0.4],
    generalizedEigenvalues: <double>[4.2, 1.1, 0.4],
    componentMaps: <List<double>>[
      <double>[1, 0, -1],
      <double>[-0.5, 1, -0.5],
      <double>[0.2, -0.4, 0.2],
    ],
    algorithm: 'GED time-domain covariance contrast',
    numericalRank: 3,
    fitSampleCount: 512,
  );
  return dataset;
}
