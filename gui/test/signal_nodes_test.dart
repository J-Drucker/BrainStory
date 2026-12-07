import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show PathMetric;

import 'package:brainstory_gui/model/data_artifacts.dart';
import 'package:brainstory_gui/model/dataset.dart';
import 'package:brainstory_gui/model/dataset_artifact_snapshot.dart';
import 'package:brainstory_gui/model/dataset_state.dart';
import 'package:brainstory_gui/model/node.dart';
import 'package:brainstory_gui/nodes/add_remove_markers_node.dart';
import 'package:brainstory_gui/nodes/bandpass_node.dart';
import 'package:brainstory_gui/nodes/bridge_detector_node.dart';
import 'package:brainstory_gui/nodes/channel_coordinates_node.dart';
import 'package:brainstory_gui/nodes/channel_marker_edit_config_editor.dart';
import 'package:brainstory_gui/nodes/amplitude_features_node.dart';
import 'package:brainstory_gui/nodes/edit_channels_node.dart';
import 'package:brainstory_gui/nodes/edit_channels_and_markers_node.dart';
import 'package:brainstory_gui/nodes/export_edf_node.dart';
import 'package:brainstory_gui/nodes/eye_blinks_node.dart';
import 'package:brainstory_gui/nodes/fooof_node.dart';
import 'package:brainstory_gui/nodes/gaussian_mixture_node.dart';
import 'package:brainstory_gui/nodes/import_node.dart';
import 'package:brainstory_gui/nodes/impedances_node.dart';
import 'package:brainstory_gui/nodes/interactive_artifact_detection_node.dart';
import 'package:brainstory_gui/nodes/machine_learning_nodes.dart';
import 'package:brainstory_gui/nodes/matrix_transform_nodes.dart';
import 'package:brainstory_gui/nodes/node_type.dart';
import 'package:brainstory_gui/nodes/node_registry.dart';
import 'package:brainstory_gui/nodes/psd_average_node.dart';
import 'package:brainstory_gui/nodes/segment_average_node.dart';
import 'package:brainstory_gui/nodes/psd_node.dart';
import 'package:brainstory_gui/nodes/recode_markers_node.dart';
import 'package:brainstory_gui/nodes/realign_node.dart';
import 'package:brainstory_gui/nodes/resample_node.dart';
import 'package:brainstory_gui/nodes/segmentation_node.dart';
import 'package:brainstory_gui/platform/brainstory_engine_model.dart';
import 'package:brainstory_gui/nodes/sleep_staging_node.dart';
import 'package:brainstory_gui/nodes/spectral_features_node.dart';
import 'package:brainstory_gui/nodes/visualization_node.dart';
import 'package:brainstory_gui/platform/ant_cnt_import.dart';
import 'package:brainstory_gui/ui/artifact_template_preview.dart';
import 'package:brainstory_gui/ui/canvas_logic.dart';
import 'package:brainstory_gui/ui/canvas_view.dart';
import 'package:brainstory_gui/ui/connection_painter.dart';
import 'package:brainstory_gui/ui/impedance_layout.dart';
import 'package:brainstory_gui/ui/node_card.dart';
import 'package:brainstory_gui/ui/raw_signal_browser.dart';
import 'package:brainstory_gui/ui/topomap_view.dart';
import 'package:brainstory_gui/ui/visualization_panel.dart';
import 'package:brainstory_gui/ui/viewer_chrome.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

bool _orthogonalRouteIntersectsRect(List<Offset> route, Rect rect) {
  for (int index = 1; index < route.length; index++) {
    final Offset a = route[index - 1];
    final Offset b = route[index];
    if ((a.dx - b.dx).abs() < 0.001) {
      if (a.dx > rect.left &&
          a.dx < rect.right &&
          math.max(a.dy, b.dy) > rect.top &&
          math.min(a.dy, b.dy) < rect.bottom) {
        return true;
      }
    } else if ((a.dy - b.dy).abs() < 0.001 &&
        a.dy > rect.top &&
        a.dy < rect.bottom &&
        math.max(a.dx, b.dx) > rect.left &&
        math.min(a.dx, b.dx) < rect.right) {
      return true;
    }
  }
  return false;
}

bool _orthogonalRoutesConflict(List<Offset> first, List<Offset> second) {
  const double epsilon = 0.001;
  for (int firstIndex = 1; firstIndex < first.length; firstIndex++) {
    final Offset a = first[firstIndex - 1];
    final Offset b = first[firstIndex];
    final bool abVertical = (a.dx - b.dx).abs() < epsilon;
    for (int secondIndex = 1; secondIndex < second.length; secondIndex++) {
      final Offset c = second[secondIndex - 1];
      final Offset d = second[secondIndex];
      final bool cdVertical = (c.dx - d.dx).abs() < epsilon;
      if (abVertical == cdVertical) {
        if (abVertical && (a.dx - c.dx).abs() >= epsilon) continue;
        if (!abVertical && (a.dy - c.dy).abs() >= epsilon) continue;
        final double overlap = abVertical
            ? math.min(math.max(a.dy, b.dy), math.max(c.dy, d.dy)) -
                  math.max(math.min(a.dy, b.dy), math.min(c.dy, d.dy))
            : math.min(math.max(a.dx, b.dx), math.max(c.dx, d.dx)) -
                  math.max(math.min(a.dx, b.dx), math.min(c.dx, d.dx));
        if (overlap > epsilon) return true;
        continue;
      }
      final Offset verticalStart = abVertical ? a : c;
      final Offset verticalEnd = abVertical ? b : d;
      final Offset horizontalStart = abVertical ? c : a;
      final Offset horizontalEnd = abVertical ? d : b;
      if (verticalStart.dx >=
              math.min(horizontalStart.dx, horizontalEnd.dx) - epsilon &&
          verticalStart.dx <=
              math.max(horizontalStart.dx, horizontalEnd.dx) + epsilon &&
          horizontalStart.dy >=
              math.min(verticalStart.dy, verticalEnd.dy) - epsilon &&
          horizontalStart.dy <=
              math.max(verticalStart.dy, verticalEnd.dy) + epsilon) {
        return true;
      }
    }
  }
  return false;
}

void main() {
  test('canvas uses an inset grid with doubled snap spacing', () {
    final logic = CanvasLogic();
    expect(logic.snapToGrid(Offset.zero), const Offset(16, 24));
    expect(logic.snapToGrid(const Offset(410, 210)), const Offset(416, 204));
    logic.addNode(ImportNodeType());
    logic.addNode(ImportNodeType());
    expect(logic.nodes.first.position, const Offset(16, 24));
    expect(logic.nodes.last.position, const Offset(16, 204));
  });

  test('node palette hides unfinished implementations', () {
    final Set<String> visibleTitles = NodeRegistry.entries
        .where((NodeRegistryEntry entry) => entry.visible)
        .map((NodeRegistryEntry entry) => entry.create().title)
        .toSet();

    for (final String title in <String>{
      'FOOOF',
      'Interbeat-interval (IBI)',
      'Heart rate variability (HRV)',
      'Eye Blinks',
      'Sleep Staging',
    }) {
      expect(visibleTitles, isNot(contains(title)));
    }
    expect(visibleTitles, contains('Time-Frequency (Wavelet)'));
    expect(visibleTitles, contains('Gaussian Mixture'));
    expect(visibleTitles, contains('Generalized Eigendecomposition'));
  });

  TestWidgetsFlutterBinding.ensureInitialized();

  test('canvas undo reverses node creation', () {
    final CanvasLogic logic = CanvasLogic();

    logic.addNode(ImportNodeType());

    expect(logic.nodes, hasLength(1));
    expect(logic.canUndo, isTrue);
    expect(logic.undoLast(), 'add Import');
    expect(logic.nodes, isEmpty);
  });

  test('processing responsiveness exposes a true no-yield mode', () {
    expect(ProcessingResponsiveness.off.label, 'Fast');
    expect(ProcessingResponsiveness.off.workBudget, Duration.zero);
    expect(ProcessingResponsiveness.off.yieldBudget, Duration.zero);
    expect(ProcessingResponsiveness.off.intentionalPauseEnabled, isFalse);
    expect(
      ProcessingResponsiveness.balanced.description,
      contains('roughly 2x'),
    );
    expect(
      ProcessingResponsiveness.responsive.description,
      contains('roughly 4x'),
    );
  });

  test('connection anchors use vertical flow by default', () {
    final CanvasLogic logic = CanvasLogic();
    logic.addNode(ImportNodeType());
    logic.addNode(ResampleNodeType());
    final NodeModel upstream = logic.nodes[0]
      ..position = const Offset(100, 100);
    final NodeModel downstream = logic.nodes[1]
      ..position = const Offset(200, 200);
    logic.connections.add(<String, dynamic>{
      'fromNode': upstream.id,
      'fromPort': 0,
      'toNode': downstream.id,
      'toPort': 0,
    });

    ConnectionPainter painter =
        (logic.connectionWidgets().single as CustomPaint).painter!
            as ConnectionPainter;
    expect(painter.preferVertical, isTrue);
    expect(painter.start, const Offset(180, 172));
    expect(painter.end, const Offset(280, 200));

    downstream.position = const Offset(-100, 100);
    painter =
        (logic.connectionWidgets().single as CustomPaint).painter!
            as ConnectionPainter;
    expect(painter.preferVertical, isFalse);
    expect(painter.start, const Offset(100, 136));
    expect(painter.end, const Offset(60, 136));

    logic.connections.clear();
    logic.startConnectionDraft(upstream, NodeConnectionEdge.bottom);
    expect(logic.hasConnectionDraft, isTrue);
    expect(logic.completeConnectionDraftAtNode(downstream), isTrue);
    expect(logic.hasConnectionDraft, isFalse);
    expect(logic.connections.single['fromEdge'], 'left');
    expect(logic.connections.single['toEdge'], 'right');

    logic.selectNodeAsConnectionParent(upstream);
    expect(logic.hasConnectionDraft, isTrue);
    expect(logic.selectedNodeId, upstream.id);
    logic.clearConnectionDraft();
    expect(logic.hasConnectionDraft, isFalse);
    expect(logic.selectedNodeId, isNull);
  });

  test('moved diagonal connection uses current sides and avoids nodes', () {
    final CanvasLogic logic = CanvasLogic();
    logic.addNode(ImportNodeType());
    logic.addNode(EditChannelsNodeType());
    logic.addNode(SegmentationNodeType());
    final NodeModel source = logic.nodes[0]..position = const Offset(90, 198);
    final NodeModel obstacle = logic.nodes[1]..position = const Offset(90, 63);
    final NodeModel target = logic.nodes[2]..position = const Offset(390, 63);
    logic.connections.add(<String, dynamic>{
      'fromNode': source.id,
      'fromPort': 0,
      'fromEdge': NodeConnectionEdge.bottom.name,
      'toNode': target.id,
      'toPort': 0,
      'toEdge': NodeConnectionEdge.top.name,
    });

    final ConnectionPainter painter =
        (logic.connectionWidgets().single as CustomPaint).painter!
            as ConnectionPainter;
    expect(painter.preferVertical, isFalse);
    expect(painter.endVertical, isFalse);
    expect(painter.start, const Offset(250, 234));
    expect(painter.end, const Offset(390, 99));

    final List<Offset> route = buildConnectionPolyline(
      start: painter.start,
      end: painter.end,
      preferVertical: painter.preferVertical,
      endVertical: painter.endVertical,
      startDirection: painter.startDirection,
      endDirection: painter.endDirection,
      gridWidth: painter.gridWidth,
      gridHeight: painter.gridHeight,
      obstacles: painter.obstacles,
    );
    final Rect obstacleRect = Rect.fromLTWH(
      obstacle.position.dx,
      obstacle.position.dy,
      160,
      72,
    );
    expect(_orthogonalRouteIntersectsRect(route, obstacleRect), isFalse);
  });

  test(
    'connection to a child above its parent exits right and enters left',
    () {
      final CanvasLogic logic = CanvasLogic();
      logic.addNode(ImportNodeType());
      logic.addNode(ResampleNodeType());
      final NodeModel parent = logic.nodes[0]
        ..position = const Offset(100, 300);
      final NodeModel child = logic.nodes[1]..position = const Offset(100, 80);
      logic.connections.add(<String, dynamic>{
        'fromNode': parent.id,
        'fromPort': 0,
        'toNode': child.id,
        'toPort': 0,
      });

      final ConnectionPainter painter =
          (logic.connectionWidgets().single as CustomPaint).painter!
              as ConnectionPainter;

      expect(painter.startDirection, const Offset(1, 0));
      expect(painter.endDirection, const Offset(-1, 0));
      expect(painter.preferVertical, isFalse);
      expect(painter.endVertical, isFalse);
    },
  );

  test('connection endpoints follow a node during an active drag', () {
    final CanvasLogic logic = CanvasLogic();
    logic.addNode(ImportNodeType());
    logic.addNode(ResampleNodeType());
    final NodeModel parent = logic.nodes[0]..position = const Offset(100, 100);
    final NodeModel child = logic.nodes[1]..position = const Offset(100, 300);
    logic.connections.add(<String, dynamic>{
      'fromNode': parent.id,
      'fromPort': 0,
      'toNode': child.id,
      'toPort': 0,
    });
    final ConnectionPainter before =
        (logic.connectionWidgets().single as CustomPaint).painter!
            as ConnectionPainter;

    logic.beginNodeDrag(parent);
    logic.updateNodeDrag(parent, const Offset(75, 20));
    final ConnectionPainter during =
        (logic.connectionWidgets().single as CustomPaint).painter!
            as ConnectionPainter;

    expect(parent.position, const Offset(175, 120));
    expect(during.start, isNot(before.start));
    logic.cancelNodeDrag();
    expect(parent.position, const Offset(100, 100));
  });

  test('clicking a node selects it as the connection parent', () {
    final CanvasLogic logic = CanvasLogic();
    logic.addNode(ImportNodeType());
    logic.addNode(ResampleNodeType());
    final NodeModel parent = logic.nodes[0];
    final NodeModel child = logic.nodes[1];

    logic.selectNodeAsConnectionParent(parent);

    expect(logic.selectedNodeId, parent.id);
    expect(logic.hasConnectionDraft, isTrue);
    expect(logic.completeConnectionDraftAtNode(child), isTrue);
    expect(logic.connections.single['fromNode'], parent.id);
    expect(logic.connections.single['toNode'], child.id);
  });

  testWidgets('hovering anywhere on a node reveals its wire handles', (
    WidgetTester tester,
  ) async {
    late StateSetter rebuildCanvas;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (BuildContext context, StateSetter setState) {
              rebuildCanvas = setState;
              return Stack(
                children: <Widget>[
                  NodeCard(
                    width: 160,
                    height: 72,
                    title: 'Example',
                    nodeNumber: 1,
                    position: Offset.zero,
                    onDragEnd: (_) {},
                    color: Colors.blueGrey,
                    connectionDraftActive: true,
                    showConnectionInputs: true,
                    connectionInputEdge: NodeConnectionEdge.top,
                    onConnectionInputTap: (_) {},
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );

    final Finder handle = find.byKey(
      const ValueKey<String>('node-wire-handle-top'),
    );
    final Finder visual = find.descendant(
      of: handle,
      matching: find.byType(AnimatedContainer),
    );
    expect(tester.getSize(visual).width, 0);

    await tester.sendEventToBinding(
      const PointerHoverEvent(
        position: Offset(400, 400),
        kind: PointerDeviceKind.mouse,
      ),
    );
    await tester.sendEventToBinding(
      PointerHoverEvent(
        position: tester.getCenter(find.text('Example')),
        kind: PointerDeviceKind.mouse,
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.getSize(visual).width, 12);

    rebuildCanvas(() {});
    await tester.pumpAndSettle();

    expect(tester.getSize(visual).width, 12);
  });

  testWidgets('node single tap waits for the extended double-click window', (
    WidgetTester tester,
  ) async {
    int taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Stack(
          children: <Widget>[
            NodeCard(
              width: 160,
              height: 72,
              title: 'Example',
              nodeNumber: 1,
              position: Offset.zero,
              onDragEnd: (_) {},
              color: Colors.blueGrey,
              onTap: () => taps += 1,
              onDoubleTap: () {},
            ),
          ],
        ),
      ),
    );

    await tester.tap(find.text('Example'));
    await tester.pump(const Duration(milliseconds: 449));
    expect(taps, 0);
    await tester.pump(const Duration(milliseconds: 1));
    expect(taps, 1);
  });

  testWidgets('slower node double-click opens without firing single tap', (
    WidgetTester tester,
  ) async {
    int taps = 0;
    int doubleTaps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Stack(
          children: <Widget>[
            NodeCard(
              width: 160,
              height: 72,
              title: 'Example',
              nodeNumber: 1,
              position: Offset.zero,
              onDragEnd: (_) {},
              color: Colors.blueGrey,
              onTap: () => taps += 1,
              onDoubleTap: () => doubleTaps += 1,
            ),
          ],
        ),
      ),
    );

    await tester.tap(find.text('Example'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('Example'));
    await tester.pump(const Duration(milliseconds: 100));

    expect(taps, 0);
    expect(doubleTaps, 1);
  });

  test('wire routing avoids nodes and prefers not to cross existing wires', () {
    final List<Offset> aroundNode = buildConnectionPolyline(
      start: const Offset(0, 50),
      end: const Offset(200, 50),
      preferVertical: false,
      gridWidth: 160,
      gridHeight: 72,
      obstacles: const <Rect>[Rect.fromLTWH(80, 20, 40, 60)],
    );
    expect(aroundNode.length, greaterThan(2));
    expect(
      aroundNode.any((Offset point) => point.dy <= 8 || point.dy >= 92),
      isTrue,
    );

    final List<Offset> aroundWire = buildConnectionPolyline(
      start: Offset.zero,
      end: const Offset(200, 0),
      preferVertical: false,
      gridWidth: 160,
      gridHeight: 72,
      existingPolylines: const <List<Offset>>[
        <Offset>[Offset(100, -20), Offset(100, 20)],
      ],
    );
    expect(aroundWire.any((Offset point) => point.dy.abs() >= 24), isTrue);
    expect(
      _orthogonalRoutesConflict(aroundWire, const <Offset>[
        Offset(100, -20),
        Offset(100, 20),
      ]),
      isFalse,
    );

    final Rect parent = const Rect.fromLTWH(0, 0, 160, 72).inflate(12);
    final Rect child = const Rect.fromLTWH(240, 0, 160, 72).inflate(12);
    final List<Offset> clearEndpoints = buildConnectionPolyline(
      start: const Offset(160, 36),
      end: const Offset(240, 36),
      preferVertical: false,
      endVertical: false,
      startDirection: const Offset(1, 0),
      endDirection: const Offset(-1, 0),
      gridWidth: 160,
      gridHeight: 72,
      obstacles: const <Rect>[
        Rect.fromLTWH(0, 0, 160, 72),
        Rect.fromLTWH(240, 0, 160, 72),
      ],
    );
    expect(clearEndpoints[1].dx, greaterThanOrEqualTo(parent.right));
    expect(
      clearEndpoints[clearEndpoints.length - 2].dx,
      lessThanOrEqualTo(child.left),
    );
  });

  test('wire painter rounds elbows without moving endpoints', () {
    final Path path = buildRoundedConnectionPath(const <Offset>[
      Offset.zero,
      Offset(100, 0),
      Offset(100, 100),
    ]);
    final PathMetric metric = path.computeMetrics().single;
    expect(metric.getTangentForOffset(0)!.position, Offset.zero);
    expect(
      metric.getTangentForOffset(metric.length)!.position,
      const Offset(100, 100),
    );
    expect(metric.length, lessThan(200));
    expect(metric.length, greaterThan(190));
  });

  test('wires sharing a port fan out into adjacent endpoint lanes', () {
    final CanvasLogic outgoing = CanvasLogic();
    outgoing.addNode(ImportNodeType());
    outgoing.addNode(ResampleNodeType());
    outgoing.addNode(BandpassNodeType());
    final NodeModel parent = outgoing.nodes[0]..position = const Offset(100, 0);
    final NodeModel leftChild = outgoing.nodes[1]
      ..position = const Offset(20, 220);
    final NodeModel rightChild = outgoing.nodes[2]
      ..position = const Offset(180, 220);
    for (final NodeModel child in <NodeModel>[leftChild, rightChild]) {
      outgoing.connections.add(<String, dynamic>{
        'fromNode': parent.id,
        'fromPort': 0,
        'toNode': child.id,
        'toPort': 0,
      });
    }
    final List<ConnectionPainter> outgoingPainters = outgoing
        .connectionWidgets()
        .cast<CustomPaint>()
        .map((CustomPaint paint) => paint.painter! as ConnectionPainter)
        .toList(growable: false);
    expect(
      outgoingPainters[0].start.dx,
      lessThan(outgoingPainters[1].start.dx),
    );
    expect(outgoingPainters[1].start.dx - outgoingPainters[0].start.dx, 7);

    final CanvasLogic incoming = CanvasLogic();
    incoming.addNode(ImportNodeType());
    incoming.addNode(ImportNodeType());
    incoming.addNode(ResampleNodeType());
    final NodeModel leftParent = incoming.nodes[0]
      ..position = const Offset(20, 0);
    final NodeModel rightParent = incoming.nodes[1]
      ..position = const Offset(180, 0);
    final NodeModel child = incoming.nodes[2]
      ..position = const Offset(100, 220);
    for (final NodeModel source in <NodeModel>[leftParent, rightParent]) {
      incoming.connections.add(<String, dynamic>{
        'fromNode': source.id,
        'fromPort': 0,
        'toNode': child.id,
        'toPort': 0,
      });
    }
    final List<ConnectionPainter> incomingPainters = incoming
        .connectionWidgets()
        .cast<CustomPaint>()
        .map((CustomPaint paint) => paint.painter! as ConnectionPainter)
        .toList(growable: false);
    expect(incomingPainters[0].end.dx, lessThan(incomingPainters[1].end.dx));
    expect(incomingPainters[1].end.dx - incomingPainters[0].end.dx, 7);
  });

  test('consecutive channel and marker edits combine into one node', () {
    final CanvasLogic logic = CanvasLogic();
    logic.addNode(EditChannelsNodeType());
    final NodeModel channelNode = logic.nodes.last;
    channelNode.params['channelEditsByDataset'] = <String, dynamic>{
      'dataset-1': <String, dynamic>{
        'edits': <String, dynamic>{
          '0': <String, dynamic>{'rename': 'Fp1 edited'},
        },
      },
    };
    logic.addNode(AddRemoveMarkersNodeType());
    final NodeModel markerNode = logic.nodes.last;
    markerNode.params['markers'] = <Map<String, dynamic>>[
      <String, dynamic>{
        'datasetId': 'dataset-1',
        'label': 'blink',
        'onsetMicros': 1000,
        'durationMicros': 0,
        'markerType': MarkerType.event,
      },
    ];
    markerNode.params['applyEmptyMarkerSet'] = true;
    logic.connections.add(<String, dynamic>{
      'fromNode': channelNode.id,
      'fromPort': 0,
      'toNode': markerNode.id,
      'toPort': 0,
    });

    expect(
      logic.combineConsecutiveEditNodes(channelNode.id, markerNode.id),
      'Edit Channels and Markers',
    );

    expect(logic.nodes, hasLength(1));
    expect(logic.nodes.single.type, isA<EditChannelsAndMarkersNodeType>());
    expect(
      logic.nodes.single.params['channelEditsByDataset'],
      contains('dataset-1'),
    );
    expect(logic.nodes.single.params['markers'], hasLength(1));
    expect(logic.nodes.single.params['applyEmptyMarkerSet'], isTrue);
    expect(logic.connections, isEmpty);

    expect(logic.undoLast(), 'combine edit nodes');
    expect(logic.nodes, hasLength(2));
    expect(logic.connections, hasLength(1));
  });

  test('consecutive marker then channel edits combine in execution order', () {
    final CanvasLogic logic = CanvasLogic();
    logic.datasets['dataset-1'] = Dataset('dataset-1');
    logic.addNode(AddRemoveMarkersNodeType());
    final NodeModel markerNode = logic.nodes.last;
    markerNode.params['markerEditOperations'] = <String, dynamic>{
      'renames': <String, String>{'A': 'B'},
    };
    logic.addNode(EditChannelsNodeType());
    final NodeModel channelNode = logic.nodes.last;
    channelNode.params['channelEditsByDataset'] = <String, dynamic>{
      'dataset-1': <String, dynamic>{
        'edits': <String, dynamic>{
          '0': <String, dynamic>{'rename': 'Fp1 edited'},
        },
      },
    };
    logic.connections.add(<String, dynamic>{
      'fromNode': markerNode.id,
      'fromPort': 0,
      'toNode': channelNode.id,
      'toPort': 0,
    });

    expect(
      logic.combineConsecutiveEditNodes(markerNode.id, channelNode.id),
      'Edit Channels and Markers',
    );
    final NodeModel combined = logic.nodes.single;
    expect(combined.type, isA<EditChannelsAndMarkersNodeType>());
    final List<Map<String, dynamic>> stages = combinedExecutionStages(
      combined.params,
    )!;
    expect(stages, hasLength(2));
    expect(stages.first['markerEditOperations'], isNotEmpty);
    expect(stages.last['channelEditsByDataset'], contains('dataset-1'));
  });

  test('selected mixed edit chain combines while preserving every stage', () {
    final CanvasLogic logic = CanvasLogic();
    logic.datasets['dataset-1'] = Dataset('dataset-1');
    logic.addNode(AddRemoveMarkersNodeType());
    final NodeModel first = logic.nodes.last;
    first.params['markerEditOperations'] = <String, dynamic>{
      'renames': <String, String>{'A': 'B'},
    };
    logic.addNode(EditChannelsNodeType());
    final NodeModel second = logic.nodes.last;
    logic.addNode(AddRemoveMarkersNodeType());
    final NodeModel third = logic.nodes.last;
    third.params['markerEditOperations'] = <String, dynamic>{
      'deletedLabels': <String>['C'],
    };
    final List<NodeModel> chain = <NodeModel>[first, second, third];
    for (int index = 0; index < chain.length - 1; index++) {
      logic.connections.add(<String, dynamic>{
        'fromNode': chain[index].id,
        'fromPort': 0,
        'toNode': chain[index + 1].id,
        'toPort': 0,
      });
    }

    expect(
      logic.combineSelectedNodes(
        chain.map((NodeModel node) => node.id).toSet(),
      ),
      'Edit Channels and Markers',
    );
    final NodeModel combined = logic.nodes.single;
    expect(combined.type, isA<EditChannelsAndMarkersNodeType>());
    expect(combinedExecutionStages(combined.params), hasLength(3));
  });

  test('selected bandpass chain combines without losing filter stages', () {
    final CanvasLogic logic = CanvasLogic();
    logic.addNode(ImportNodeType());
    final NodeModel source = logic.nodes.last;
    final List<NodeModel> filters = <NodeModel>[];
    for (final double lowCut in <double>[1, 2, 3]) {
      logic.addNode(BandpassNodeType());
      final NodeModel filter = logic.nodes.last;
      filter.params['low'] = lowCut;
      filters.add(filter);
    }
    logic.addNode(ResampleNodeType());
    final NodeModel downstream = logic.nodes.last;
    final List<NodeModel> chain = <NodeModel>[source, ...filters, downstream];
    for (int index = 0; index < chain.length - 1; index++) {
      logic.connections.add(<String, dynamic>{
        'fromNode': chain[index].id,
        'fromPort': 0,
        'toNode': chain[index + 1].id,
        'toPort': 0,
      });
    }

    expect(
      logic.combineSelectedNodes(
        filters.map((NodeModel node) => node.id).toSet(),
      ),
      'Bandpass Filter',
    );

    final NodeModel combined = logic.nodes.firstWhere(
      (NodeModel node) => node.type is BandpassNodeType,
    );
    final List<Map<String, dynamic>> stages = combinedExecutionStages(
      combined.params,
    )!;
    expect(stages.map((Map<String, dynamic> stage) => stage['low']), <double>[
      1,
      2,
      3,
    ]);
    expect(logic.nodes, hasLength(3));
    expect(logic.connections, hasLength(2));
    expect(
      logic.connections.any(
        (Map<String, dynamic> edge) =>
            edge['fromNode'] == source.id && edge['toNode'] == combined.id,
      ),
      isTrue,
    );
    expect(
      logic.connections.any(
        (Map<String, dynamic> edge) =>
            edge['fromNode'] == combined.id && edge['toNode'] == downstream.id,
      ),
      isTrue,
    );
    expect(logic.undoLast(), 'combine selected nodes');
    expect(logic.nodes, hasLength(5));
  });

  test('selected unsupported nodes cannot combine', () {
    final CanvasLogic logic = CanvasLogic();
    logic.addNode(ResampleNodeType());
    final NodeModel first = logic.nodes.last;
    logic.addNode(ResampleNodeType());
    final NodeModel second = logic.nodes.last;
    logic.connections.add(<String, dynamic>{
      'fromNode': first.id,
      'fromPort': 0,
      'toNode': second.id,
      'toPort': 0,
    });

    expect(logic.combineSelectedNodes(<String>{first.id, second.id}), isNull);
    expect(logic.nodes, hasLength(2));
  });

  test(
    'all graph nodes can open the visualizer without an interactive node',
    () {
      final CanvasLogic logic = CanvasLogic();

      logic.addNode(ImportNodeType());

      expect(logic.canVisualizeNode(logic.nodes.single), isTrue);
      expect(logic.hasVisualizationOutput(logic.nodes.single), isFalse);
      logic.nodes.single.datasetStates['dataset-1'] = DatasetState.done;
      expect(logic.hasVisualizationOutput(logic.nodes.single), isTrue);
      expect(
        logic.availableNodes.map((NodeType type) => type.title),
        isNot(contains('Interactive Artifact Detection')),
      );
      expect(
        logic.availableNodes.map((NodeType type) => type.title),
        contains('Export'),
      );
    },
  );

  test('run UI records recent jobs when a run finishes', () {
    final CanvasLogic logic = CanvasLogic();

    logic.runActivity.value = const RunActivity(
      label: 'Running Import',
      detail: 'Preparing run state...',
    );
    logic.finishRunUi(succeeded: true, detail: 'Ran Import for 1 dataset(s).');

    expect(logic.runActivity.value, isNull);
    expect(logic.recentRunJobs.value, hasLength(1));
    expect(logic.recentRunJobs.value.first.label, 'Running Import');
    expect(
      logic.recentRunJobs.value.first.detail,
      'Ran Import for 1 dataset(s).',
    );
    expect(logic.recentRunJobs.value.first.state, RunJobState.done);
  });

  testWidgets('canvas shows preparing work without modal lock', (
    WidgetTester tester,
  ) async {
    final CanvasLogic logic = CanvasLogic();
    logic.runActivity.value = const RunActivity(
      label: 'Running PSD',
      detail: 'Preparing data flow...',
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: CanvasView(logic: logic)),
      ),
    );

    expect(find.text('Running PSD'), findsOneWidget);
    expect(find.text('Preparing'), findsOneWidget);
    expect(find.text('Initializing resources'), findsNothing);
    expect(
      find.byWidgetPredicate(
        (Widget widget) =>
            widget is ModalBarrier &&
            widget.semanticsLabel == 'BrainStory is busy',
      ),
      findsNothing,
    );
  });

  testWidgets('right rail keeps project open below the dataset panel', (
    WidgetTester tester,
  ) async {
    final CanvasLogic logic = CanvasLogic();

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: CanvasView(logic: logic)),
      ),
    );

    expect(find.text('Datasets'), findsOneWidget);
    expect(find.text('Project'), findsOneWidget);
    expect(find.text('Publish'), findsOneWidget);
    expect(find.text('Run All'), findsOneWidget);
    expect(
      tester.getCenter(find.text('Project')).dy,
      greaterThan(tester.getCenter(find.text('Datasets')).dy),
    );

    await tester.tap(find.byTooltip('Hide datasets'));
    await tester.pumpAndSettle();
    expect(find.text('Datasets'), findsNothing);
    expect(find.byTooltip('Show datasets'), findsOneWidget);

    await tester.tap(find.byTooltip('Show datasets'));
    await tester.pumpAndSettle();
    expect(find.text('Datasets'), findsOneWidget);
    expect(find.text('Project'), findsOneWidget);
  });

  testWidgets('canvas right-click does not open a run all popup', (
    WidgetTester tester,
  ) async {
    final CanvasLogic logic = CanvasLogic();

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: CanvasView(logic: logic)),
      ),
    );

    final Finder canvasGesture = find.byWidgetPredicate(
      (Widget widget) =>
          widget is GestureDetector && widget.onSecondaryTapDown != null,
    );
    expect(canvasGesture, findsOneWidget);
    final GestureDetector detector = tester.widget<GestureDetector>(
      canvasGesture,
    );
    detector.onSecondaryTapDown!(
      TapDownDetails(globalPosition: const Offset(400, 200)),
    );
    await tester.pumpAndSettle();

    expect(find.text('Run All'), findsOneWidget);
    expect(find.byType(PopupMenuItem<String>), findsNothing);
  });

  testWidgets('selected node menu omits graph-wide and export actions', (
    WidgetTester tester,
  ) async {
    final CanvasLogic logic = CanvasLogic();
    logic.addNode(ImportNodeType());
    logic.selectedNodeId = logic.nodes.single.id;
    logic.selectedNodeIds.add(logic.nodes.single.id);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: CanvasView(logic: logic)),
      ),
    );

    final Finder nodeTitle = find.descendant(
      of: find.byType(NodeCard),
      matching: find.text('Import'),
    );
    await tester.tap(nodeTitle, buttons: kSecondaryMouseButton);
    await tester.pumpAndSettle();

    expect(find.text('Run All'), findsOneWidget);
    expect(find.text('Run This Step'), findsOneWidget);
    expect(find.text('Run From Start'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(PopupMenuItem<String>),
        matching: find.text('Export'),
      ),
      findsNothing,
    );
  });

  testWidgets('recent jobs is collapsible below the project controls', (
    WidgetTester tester,
  ) async {
    final CanvasLogic logic = CanvasLogic();
    logic.recentRunJobs.value = const <RunJobEntry>[
      RunJobEntry(
        label: 'Running Import',
        detail: 'Finished.',
        state: RunJobState.done,
      ),
    ];

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: CanvasView(logic: logic)),
      ),
    );

    expect(
      tester.getCenter(find.text('Recent jobs (1)')).dy,
      greaterThan(tester.getCenter(find.text('Project')).dy),
    );

    await tester.tap(find.text('Recent jobs (1)'));
    await tester.pumpAndSettle();
    expect(
      tester.getCenter(find.text('Recent jobs')).dy,
      greaterThan(tester.getCenter(find.text('Project')).dy),
    );
    expect(find.byTooltip('Collapse'), findsOneWidget);

    await tester.tap(find.byTooltip('Collapse'));
    await tester.pumpAndSettle();
    expect(find.text('Recent jobs (1)'), findsOneWidget);
  });

  testWidgets('canvas keeps active processing visible without modal lock', (
    WidgetTester tester,
  ) async {
    final CanvasLogic logic = CanvasLogic();
    logic.runActivity.value = const RunActivity(
      label: 'Running PSD',
      detail: 'Running PSD on PVT.set...',
      phase: RunActivityPhase.running,
    );
    logic.queuedRunJobs.value = const <RunJobEntry>[
      RunJobEntry(
        label: 'Running Segmentation',
        detail: 'Waiting for the current job to finish.',
        state: RunJobState.queued,
      ),
    ];

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: CanvasView(logic: logic)),
      ),
    );

    expect(find.text('Running PSD'), findsOneWidget);
    expect(find.text('Running Segmentation'), findsOneWidget);
    expect(find.text('Queued'), findsOneWidget);
    expect(find.byTooltip('Cancel analysis'), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (Widget widget) =>
            widget is ModalBarrier &&
            widget.semanticsLabel == 'BrainStory is busy',
      ),
      findsNothing,
    );

    await tester.tap(find.byTooltip('Cancel analysis'));
    await tester.pump();
    expect(logic.runCancellationRequested, isTrue);
    expect(find.byTooltip('Cancel requested'), findsOneWidget);
  });

  test('run queue serializes jobs and publishes queued work', () async {
    final CanvasLogic logic = CanvasLogic(runUiYieldsEnabled: false);
    final Completer<void> releaseFirst = Completer<void>();
    final List<String> order = <String>[];
    Future<void> flushRunQueue() async {
      for (int flush = 0; flush < 12; flush++) {
        await Future<void>.delayed(Duration.zero);
      }
    }

    final Future<String> first = logic.runQueued(
      label: 'First job',
      action: () async {
        order.add('first-start');
        await logic.setRunDetail(
          'Running first job...',
          phase: RunActivityPhase.running,
        );
        await releaseFirst.future;
        order.add('first-end');
      },
      successDetail: () => 'First complete.',
    );

    await flushRunQueue();
    expect(order, <String>['first-start']);
    expect(logic.runActivity.value?.phase, RunActivityPhase.running);

    final Future<String> second = logic.runQueued(
      label: 'Second job',
      action: () async {
        order.add('second-start');
        await logic.setRunDetail(
          'Running second job...',
          phase: RunActivityPhase.running,
        );
      },
      successDetail: () => 'Second complete.',
    );

    expect(logic.queuedRunJobs.value, hasLength(1));
    expect(logic.queuedRunJobs.value.single.label, 'Second job');

    releaseFirst.complete();
    await flushRunQueue();

    expect(await first, 'First complete.');
    expect(await second, 'Second complete.');
    expect(order, <String>['first-start', 'first-end', 'second-start']);
    expect(logic.queuedRunJobs.value, isEmpty);
    expect(logic.recentRunJobs.value.first.label, 'Second job');
  });

  test('active analysis cancels at a cooperative execution boundary', () async {
    final CanvasLogic logic = CanvasLogic(runUiYieldsEnabled: false);
    final Dataset dataset = Dataset('cancel-dataset', label: 'Cancel')
      ..timeSeries = TimeSeriesData(
        samples: const <double>[1, 2, 3],
        sampleRate: 100,
        channelLabels: const <String>['Cz'],
      );
    logic.datasets[dataset.id] = dataset;
    logic.addNode(ImportNodeType());
    logic.addNode(_CancelableNodeType());
    final NodeModel input = logic.nodes.first;
    final NodeModel analysis = logic.nodes.last;
    input.datasetStates[dataset.id] = DatasetState.done;
    logic.connections.add(_testConnection(input, analysis));

    final Future<String> result = logic.runQueued(
      label: 'Cancelable analysis',
      lockedNodeIds: <String>{analysis.id},
      action: () =>
          logic.runThisStep(analysis.id, datasetIds: <String>{dataset.id}),
      successDetail: () => 'Unexpected completion.',
    );
    for (int attempt = 0; attempt < 20 && !logic.hasActiveRun; attempt++) {
      await Future<void>.delayed(Duration.zero);
    }
    logic.cancelCurrentRun();

    expect(await result, 'Canceled by user.');
    expect(logic.recentRunJobs.value.first.state, RunJobState.canceled);
    expect(analysis.datasetStates[dataset.id], isNot(DatasetState.done));
  });

  test('run all executes graph layers breadth-first', () async {
    final CanvasLogic logic = CanvasLogic(runUiYieldsEnabled: false);
    final Dataset dataset = Dataset(
      'run-all-dataset',
      label: 'Run all',
      path: 'run_all.csv',
      sourceBytes: Uint8List.fromList(
        utf8.encode('time,Fz\n0.000,0\n0.004,1\n0.008,0\n0.012,-1\n'),
      ),
    );
    logic.datasets[dataset.id] = dataset;
    final List<String> order = <String>[];
    logic.addNode(ImportNodeType());
    logic.addNode(_RecordingNodeType('A', order));
    logic.addNode(_RecordingNodeType('B', order));
    logic.addNode(_RecordingNodeType('C', order));
    final NodeModel importNode = logic.nodes[0];
    final NodeModel a = logic.nodes[1];
    final NodeModel b = logic.nodes[2];
    final NodeModel c = logic.nodes[3];
    for (final NodeModel node in logic.nodes) {
      node.params['selectedDatasetIds'] = <String>[dataset.id];
    }
    logic.connections.addAll(<Map<String, dynamic>>[
      <String, dynamic>{
        'fromNode': importNode.id,
        'fromPort': 0,
        'toNode': a.id,
        'toPort': 0,
      },
      <String, dynamic>{
        'fromNode': importNode.id,
        'fromPort': 0,
        'toNode': b.id,
        'toPort': 0,
      },
      <String, dynamic>{
        'fromNode': a.id,
        'fromPort': 0,
        'toNode': c.id,
        'toPort': 0,
      },
      <String, dynamic>{
        'fromNode': b.id,
        'fromPort': 0,
        'toNode': c.id,
        'toPort': 0,
      },
    ]);

    await logic.runAllNodes();

    expect(order, <String>['A', 'B', 'C']);
    expect(
      logic.nodes.map((NodeModel node) => node.datasetStates[dataset.id]),
      everyElement(DatasetState.done),
    );
  });

  test('run from start follows only the target paths depth-first', () async {
    final CanvasLogic logic = CanvasLogic(runUiYieldsEnabled: false);
    final Dataset dataset = Dataset(
      'run-from-start-dataset',
      label: 'Run from start',
      path: 'run_from_start.csv',
      sourceBytes: Uint8List.fromList(
        utf8.encode('time,Fz\n0.000,0\n0.004,1\n0.008,0\n0.012,-1\n'),
      ),
    );
    logic.datasets[dataset.id] = dataset;
    final List<String> order = <String>[];
    logic.addNode(ImportNodeType());
    logic.addNode(_RecordingNodeType('Deep 1', order));
    logic.addNode(_RecordingNodeType('Deep 2', order));
    logic.addNode(_RecordingNodeType('Shallow', order));
    logic.addNode(_RecordingNodeType('Target', order));
    logic.addNode(_RecordingNodeType('Unrelated', order));
    final NodeModel importNode = logic.nodes[0];
    final NodeModel deep1 = logic.nodes[1];
    final NodeModel deep2 = logic.nodes[2];
    final NodeModel shallow = logic.nodes[3];
    final NodeModel target = logic.nodes[4];
    final NodeModel unrelated = logic.nodes[5];
    for (final NodeModel node in logic.nodes) {
      node.params['selectedDatasetIds'] = <String>[dataset.id];
    }
    logic.connections.addAll(<Map<String, dynamic>>[
      _testConnection(importNode, deep1),
      _testConnection(deep1, deep2),
      _testConnection(deep2, target),
      _testConnection(importNode, shallow),
      _testConnection(shallow, target),
      _testConnection(importNode, unrelated),
    ]);

    await logic.runFromStart(target.id, datasetIds: <String>{dataset.id});

    expect(order, <String>['Deep 1', 'Deep 2', 'Shallow', 'Target']);
    expect(unrelated.datasetStates[dataset.id], isNot(DatasetState.done));
  });

  test(
    'removeDataset removes project dataset state and cached references',
    () async {
      final CanvasLogic logic = CanvasLogic();
      final Dataset keep = Dataset('keep', label: 'Keep');
      final Dataset drop = Dataset('drop', label: 'Drop');
      logic.datasets['keep-path'] = keep;
      logic.datasets['drop-path'] = drop;

      logic.addNode(ImportNodeType());
      final NodeModel importNode = logic.nodes.single;
      importNode.params['selectedDatasetIds'] = <String>[keep.id, drop.id];
      importNode.params['datasetAliases'] = <String, dynamic>{
        keep.id: 'Keep alias',
        drop.id: 'Drop alias',
      };
      importNode.datasetStates[keep.id] = DatasetState.ready;
      importNode.datasetStates[drop.id] = DatasetState.done;

      await logic.removeDataset(drop.id);

      expect(
        logic.datasets.values.map((Dataset dataset) => dataset.id),
        <String>[keep.id],
      );
      expect(importNode.datasetStates.containsKey(drop.id), isFalse);
      expect(importNode.params['selectedDatasetIds'], <String>[keep.id]);
      expect(
        (importNode.params['datasetAliases'] as Map<String, dynamic>)
            .containsKey(drop.id),
        isFalse,
      );
    },
  );

  test(
    'node visual state becomes partial when some available datasets are done',
    () {
      final NodeModel node = NodeModel(
        id: 'node-1',
        type: ImportNodeType(),
        position: const Offset(0, 0),
        params: <String, dynamic>{},
      );

      node.datasetStates['dataset-a'] = DatasetState.done;
      node.datasetStates['dataset-b'] = DatasetState.ready;
      node.datasetStates['dataset-c'] = DatasetState.notReady;

      expect(node.visualState, DatasetState.partial);

      node.datasetStates['dataset-b'] = DatasetState.done;
      expect(node.visualState, DatasetState.done);
    },
  );

  test('purging active memory resets done node status', () async {
    final CanvasLogic logic = CanvasLogic();
    final Dataset dataset = Dataset('dataset-1', label: 'Example');
    dataset.timeSeries = TimeSeriesData(
      samples: const <double>[1, 2, 3],
      sampleRate: 1000,
      channelLabels: const <String>['Cz'],
    );
    logic.datasets[dataset.id] = dataset;
    logic.addNode(ImportNodeType());
    final NodeModel node = logic.nodes.single;
    node.datasetStates[dataset.id] = DatasetState.done;

    final String message = await logic.releaseNodeActiveMemoryForTest(
      node,
      <String>{dataset.id},
    );

    expect(message, contains('Released 1'));
    expect(node.datasetStates[dataset.id], DatasetState.ready);
    expect(node.visualState, DatasetState.ready);
  });

  test(
    'node descriptors assign branch letters only within split-rejoin regions',
    () {
      final CanvasLogic logic = CanvasLogic();
      logic.addNode(ImportNodeType());
      logic.addNode(BandpassNodeType());
      logic.addNode(PSDNodeType());
      logic.addNode(VisualizationNodeType());

      final NodeModel importNode = logic.nodes[0]
        ..position = const Offset(0, 0);
      final NodeModel leftBranchNode = logic.nodes[1]
        ..position = const Offset(-120, 140);
      final NodeModel rightBranchNode = logic.nodes[2]
        ..position = const Offset(120, 140);
      final NodeModel mergeNode = logic.nodes[3]
        ..position = const Offset(0, 280);

      logic.connections.addAll(<Map<String, dynamic>>[
        <String, dynamic>{
          'fromNode': importNode.id,
          'fromPort': 0,
          'toNode': leftBranchNode.id,
          'toPort': 0,
        },
        <String, dynamic>{
          'fromNode': importNode.id,
          'fromPort': 0,
          'toNode': rightBranchNode.id,
          'toPort': 0,
        },
        <String, dynamic>{
          'fromNode': leftBranchNode.id,
          'fromPort': 0,
          'toNode': mergeNode.id,
          'toPort': 0,
        },
        <String, dynamic>{
          'fromNode': rightBranchNode.id,
          'fromPort': 0,
          'toNode': mergeNode.id,
          'toPort': 0,
        },
      ]);

      expect(logic.descriptorForNode(importNode), '#1A Import');
      expect(logic.descriptorForNode(leftBranchNode), '#2A Bandpass Filter');
      expect(logic.descriptorForNode(rightBranchNode), '#3B PSD');
      expect(logic.descriptorForNode(mergeNode), '#4A EEG Visualization');
    },
  );

  test(
    'visualization source refs keep same dataset distinct across pathways',
    () async {
      final CanvasLogic logic = CanvasLogic();
      logic.addNode(ImportNodeType());
      logic.addNode(BandpassNodeType());
      logic.addNode(VisualizationNodeType());

      final NodeModel importNode = logic.nodes[0];
      final NodeModel bandpassNode = logic.nodes[1];
      final NodeModel visualizationNode = logic.nodes[2];

      logic.connections.addAll(<Map<String, dynamic>>[
        <String, dynamic>{
          'fromNode': importNode.id,
          'fromPort': 0,
          'toNode': bandpassNode.id,
          'toPort': 0,
        },
        <String, dynamic>{
          'fromNode': importNode.id,
          'fromPort': 0,
          'toNode': visualizationNode.id,
          'toPort': 0,
        },
        <String, dynamic>{
          'fromNode': bandpassNode.id,
          'fromPort': 0,
          'toNode': visualizationNode.id,
          'toPort': 0,
        },
      ]);

      final Dataset dataset = Dataset('dataset-1', label: 'PVT.set');
      dataset.path = 'C:\\raw\\PVT.set';
      dataset.ram['source.filename'] = 'PVT.set';
      dataset.timeSeries = TimeSeriesData(
        samples: const <double>[0.0, 1.0, 0.5, -0.5],
        sampleRate: 1000.0,
        source: 'synthetic_signal',
      );
      logic.datasets[dataset.label] = dataset;
      importNode.datasetStates[dataset.id] = DatasetState.done;
      bandpassNode.datasetStates[dataset.id] = DatasetState.done;

      final List<VisualizationSourceRef> refs = logic
          .visualizationSourceRefsForNode(visualizationNode.id);
      expect(refs, hasLength(2));
      expect(
        refs.map((VisualizationSourceRef ref) => ref.datasetId).toSet(),
        <String>{dataset.id},
      );
      expect(
        refs
            .map((VisualizationSourceRef ref) => ref.materializeFromNodeId)
            .toSet(),
        <String>{importNode.id, bandpassNode.id},
      );
      expect(
        refs
            .map((VisualizationSourceRef ref) => ref.sourceDescriptor)
            .toSet()
            .length,
        2,
      );

      final List<Dataset> views = await logic
          .materializedDatasetViewsForSourceRefs(refs);
      expect(views, hasLength(2));
      expect(
        views
            .map((Dataset view) => view.ram['viewer.sourceKey'])
            .toSet()
            .length,
        2,
      );
      expect(
        views.every(
          (Dataset view) =>
              view.label.contains('[') && view.label.contains(']'),
        ),
        isTrue,
      );
      expect(views.every((Dataset view) => view.timeSeries != null), isTrue);
      expect(views.every((Dataset view) => view.path.isEmpty), isTrue);
      expect(
        views.every((Dataset view) => !view.ram.containsKey('source.filename')),
        isTrue,
      );
    },
  );

  test('daughter nodes only inherit datasets processed by direct parents', () {
    final CanvasLogic logic = CanvasLogic();
    for (final String id in <String>['dataset-a', 'dataset-b']) {
      logic.datasets[id] = Dataset(id, label: '$id.set')
        ..timeSeries = TimeSeriesData(
          samples: const <double>[0, 1, 0, -1],
          sampleRate: 100,
        );
    }
    logic.addNode(ImportNodeType());
    logic.addNode(BandpassNodeType());
    logic.addNode(VisualizationNodeType());
    final NodeModel input = logic.nodes[0];
    final NodeModel parent = logic.nodes[1];
    final NodeModel daughter = logic.nodes[2];
    parent.params['selectedDatasetIds'] = <String>['dataset-a'];
    logic.connections.addAll(<Map<String, dynamic>>[
      <String, dynamic>{
        'fromNode': input.id,
        'fromPort': 0,
        'toNode': parent.id,
        'toPort': 0,
      },
      <String, dynamic>{
        'fromNode': parent.id,
        'fromPort': 0,
        'toNode': daughter.id,
        'toPort': 0,
      },
    ]);

    expect(
      logic
          .visualizationSourceRefsForNode(daughter.id)
          .map((VisualizationSourceRef ref) => ref.datasetId),
      <String>['dataset-a'],
    );
  });

  test('segmentation parameter inputs include direct parent markers', () async {
    final CanvasLogic logic = CanvasLogic(runUiYieldsEnabled: false);
    final Dataset dataset = Dataset('segmentation-marker-input', label: 'PVT')
      ..timeSeries = TimeSeriesData(
        samples: List<double>.filled(128, 0),
        sampleRate: 128,
      );
    logic.datasets[dataset.id] = dataset;
    logic.addNode(ImportNodeType());
    final NodeModel importNode = logic.nodes.single;
    importNode.params['selectedDatasetIds'] = <String>[dataset.id];
    importNode.datasetStates[dataset.id] = DatasetState.done;
    logic.applyMarkersFromVisualization(
      nodeId: importNode.id,
      dataset: dataset,
      rawMarkers: const <Map<String, dynamic>>[
        <String, dynamic>{
          'datasetId': 'segmentation-marker-input',
          'label': 'parent marker',
          'onsetMicros': 500000,
          'durationMicros': 0,
          'markerType': MarkerType.event,
        },
      ],
    );
    final NodeModel markerNode = logic.nodes.firstWhere(
      (NodeModel node) => node.type is AddRemoveMarkersNodeType,
    );
    logic.addNode(SegmentationNodeType());
    final NodeModel segmentationNode = logic.nodes.last;
    segmentationNode.params['selectedDatasetIds'] = <String>[dataset.id];
    logic.connections.add(<String, dynamic>{
      'fromNode': markerNode.id,
      'fromPort': 0,
      'toNode': segmentationNode.id,
      'toPort': 0,
    });

    final Map<String, Dataset> inputs = await logic.inputDatasetViewsForNode(
      segmentationNode.id,
    );

    expect(
      inputs[dataset.id]!.timeSeries!.markers.map(
        (TimeMarker marker) => marker.label,
      ),
      contains('parent marker'),
    );
  });

  test('bandpass passes markers through to downstream segmentation', () async {
    final CanvasLogic logic = CanvasLogic(runUiYieldsEnabled: false);
    final Dataset dataset = Dataset('bandpass-marker-input', label: 'PVT')
      ..timeSeries = TimeSeriesData(
        samples: List<double>.generate(
          256,
          (int index) => math.sin(2 * math.pi * 10 * index / 128),
        ),
        sampleRate: 128,
        markers: const <TimeMarker>[
          TimeMarker(label: 'target', onsetMicros: 500000),
        ],
      );
    logic.datasets[dataset.id] = dataset;
    logic.addNode(ImportNodeType());
    logic.addNode(BandpassNodeType());
    logic.addNode(SegmentationNodeType());
    final NodeModel importNode = logic.nodes[0];
    final NodeModel bandpassNode = logic.nodes[1];
    final NodeModel segmentationNode = logic.nodes[2];
    importNode.params['selectedDatasetIds'] = <String>[dataset.id];
    importNode.datasetStates[dataset.id] = DatasetState.done;
    bandpassNode.params['selectedDatasetIds'] = <String>[dataset.id];
    bandpassNode.datasetStates[dataset.id] = DatasetState.ready;
    logic.connections.addAll(<Map<String, dynamic>>[
      <String, dynamic>{
        'fromNode': importNode.id,
        'fromPort': 0,
        'toNode': bandpassNode.id,
        'toPort': 0,
      },
      <String, dynamic>{
        'fromNode': bandpassNode.id,
        'fromPort': 0,
        'toNode': segmentationNode.id,
        'toPort': 0,
      },
    ]);

    await logic.runThisStep(bandpassNode.id, datasetIds: <String>{dataset.id});
    final Map<String, Dataset> inputs = await logic.inputDatasetViewsForNode(
      segmentationNode.id,
    );

    expect(
      inputs[dataset.id]!.timeSeries!.markers.map(
        (TimeMarker marker) => marker.label,
      ),
      contains('target'),
    );
  });

  test(
    'unconsumed channel coordinates pass through to daughter nodes',
    () async {
      final CanvasLogic logic = CanvasLogic();
      final Dataset dataset = Dataset('dataset-a', label: 'dataset-a.set')
        ..timeSeries = TimeSeriesData(
          samples: const <double>[0, 1, 0, -1, 0, 1, 0, -1],
          sampleRate: 100,
          channelLabels: const <String>['Fp1'],
          channelCoordinates: const <String, ChannelCoordinate>{
            'Fp1': ChannelCoordinate(label: 'Fp1', x: -30, y: 80, z: 20),
          },
        );
      dataset.setArtifactIdentity(
        const ArtifactIdentity(
          artifactId: 'node-a:dataset-a:channelCoordinates',
          datasetId: 'dataset-a',
          kind: BrainStoryArtifactKind.channelCoordinates,
          createdAtUtcMicros: 1000000,
          producerNodeId: 'node-a',
        ),
      );
      logic.datasets[dataset.id] = dataset;
      logic.addNode(ImportNodeType());
      logic.addNode(BandpassNodeType());
      logic.addNode(VisualizationNodeType());
      final NodeModel nodeA = logic.nodes[0];
      final NodeModel nodeB = logic.nodes[1];
      final NodeModel nodeC = logic.nodes[2];
      logic.connections.addAll(<Map<String, dynamic>>[
        <String, dynamic>{
          'fromNode': nodeA.id,
          'fromPort': 0,
          'toNode': nodeB.id,
          'toPort': 0,
        },
        <String, dynamic>{
          'fromNode': nodeB.id,
          'fromPort': 0,
          'toNode': nodeC.id,
          'toPort': 0,
        },
      ]);
      nodeA.datasetStates[dataset.id] = DatasetState.done;
      nodeB.datasetStates[dataset.id] = DatasetState.ready;

      await logic.runThisStep(nodeB.id, datasetIds: <String>{dataset.id});
      final Dataset downstream = await logic.materializedDatasetViewForNode(
        nodeB.id,
        dataset,
      );

      expect(downstream.timeSeries!.channelCoordinates, contains('Fp1'));
      expect(
        downstream
            .artifactIdentityFor(BrainStoryArtifactKind.channelCoordinates)!
            .producerNodeId,
        'node-a',
      );
      expect(logic.visualizationSourceRefsForNode(nodeC.id), hasLength(1));
    },
  );

  test('a node inherits the union of datasets from its direct parents', () {
    final CanvasLogic logic = CanvasLogic();
    for (final String id in <String>['dataset-a', 'dataset-b']) {
      logic.datasets[id] = Dataset(id, label: '$id.set')
        ..timeSeries = TimeSeriesData(
          samples: const <double>[0, 1, 0, -1],
          sampleRate: 100,
        );
    }
    logic.addNode(ImportNodeType());
    logic.addNode(BandpassNodeType());
    logic.addNode(BandpassNodeType());
    logic.addNode(VisualizationNodeType());
    final NodeModel input = logic.nodes[0];
    final NodeModel firstParent = logic.nodes[1];
    final NodeModel secondParent = logic.nodes[2];
    final NodeModel daughter = logic.nodes[3];
    firstParent.params['selectedDatasetIds'] = <String>['dataset-a'];
    secondParent.params['selectedDatasetIds'] = <String>['dataset-b'];
    logic.connections.addAll(<Map<String, dynamic>>[
      for (final NodeModel parent in <NodeModel>[firstParent, secondParent])
        <String, dynamic>{
          'fromNode': input.id,
          'fromPort': 0,
          'toNode': parent.id,
          'toPort': 0,
        },
      <String, dynamic>{
        'fromNode': firstParent.id,
        'fromPort': 0,
        'toNode': daughter.id,
        'toPort': 0,
      },
      <String, dynamic>{
        'fromNode': secondParent.id,
        'fromPort': 0,
        'toNode': daughter.id,
        'toPort': 0,
      },
    ]);

    expect(
      logic
          .sourceDatasetsForVisualizationNode(daughter.id)
          .map((Dataset dataset) => dataset.id)
          .toSet(),
      <String>{'dataset-a', 'dataset-b'},
    );
  });

  test(
    'persistence table follows direct parent datasets and connections',
    () async {
      final CanvasLogic logic = CanvasLogic();
      logic.addNode(ImportNodeType());
      logic.addNode(BandpassNodeType());
      logic.addNode(VisualizationNodeType());
      final NodeModel importNode = logic.nodes[0];
      final NodeModel bandpassNode = logic.nodes[1];
      final NodeModel viewerNode = logic.nodes[2];
      logic.connections.addAll(<Map<String, dynamic>>[
        <String, dynamic>{
          'fromNode': importNode.id,
          'fromPort': 0,
          'toNode': bandpassNode.id,
          'toPort': 0,
        },
        <String, dynamic>{
          'fromNode': bandpassNode.id,
          'fromPort': 0,
          'toNode': viewerNode.id,
          'toPort': 0,
        },
      ]);
      final Dataset dataset = Dataset('persistence-dataset', label: 'PVT')
        ..timeSeries = TimeSeriesData(
          samples: const <double>[0, 1, 0],
          sampleRate: 100,
          channelLabels: const <String>['Cz'],
        );
      logic.datasets[dataset.id] = dataset;
      dataset.setArtifactIdentity(
        ArtifactIdentity(
          artifactId: '${importNode.id}:${dataset.id}:timeSeries',
          datasetId: dataset.id,
          kind: BrainStoryArtifactKind.timeSeries,
          createdAtUtcMicros: 987654321,
          producerNodeId: importNode.id,
          revision: 3,
        ),
      );
      importNode.datasetStates[dataset.id] = DatasetState.done;
      bandpassNode.datasetStates[dataset.id] = DatasetState.ready;

      final NodePersistenceTableSnapshot table =
          (await logic.datasetStatusSnapshotForNode(
            bandpassNode.id,
          )).persistenceTable;

      expect(
        table.rows.map((NodePersistenceRow row) => row.datasetId),
        <String>[dataset.id],
      );
      expect(
        table.columns.map(
          (NodePersistenceColumn column) =>
              '${column.direction.name}:${column.connectedNodeLabel}:${column.artifact.name}',
        ),
        containsAll(<Matcher>[
          contains('input:'),
          contains('output:'),
          contains(':timeSeries'),
          contains(':channelNames'),
        ]),
      );
      final NodePersistenceColumn inputSignal = table.columns.firstWhere(
        (NodePersistenceColumn column) =>
            column.direction == NodePersistenceDirection.input &&
            column.artifact == NodePersistenceArtifact.timeSeries,
      );
      final NodePersistenceColumn ownOutput = table.columns.firstWhere(
        (NodePersistenceColumn column) =>
            column.direction == NodePersistenceDirection.output &&
            column.connectedNodeId == bandpassNode.id &&
            column.artifact == NodePersistenceArtifact.timeSeries,
      );
      expect(
        table.rows.single.cells[inputSignal.id]!.status,
        NodePersistenceStatus.inputReady,
      );
      expect(
        table.rows.single.cells[inputSignal.id]!.createdAtUtcMicros,
        987654321,
      );
      expect(
        table.rows.single.cells[inputSignal.id]!.producerNodeId,
        importNode.id,
      );
      expect(table.rows.single.cells[inputSignal.id]!.revision, 3);
      expect(
        table.rows.single.cells[ownOutput.id]!.status,
        NodePersistenceStatus.outputReady,
      );
    },
  );

  test('signal connections satisfy embedded marker requirements', () async {
    final CanvasLogic logic = CanvasLogic();
    logic.addNode(ImportNodeType());
    logic.addNode(VisualizationNodeType());
    final NodeModel importNode = logic.nodes[0];
    final NodeModel viewerNode = logic.nodes[1];
    logic.connections.add(<String, dynamic>{
      'fromNode': importNode.id,
      'fromPort': 0,
      'toNode': viewerNode.id,
      'toPort': 0,
    });
    final Dataset dataset = Dataset(
      'missing-marker-dataset',
      label: 'PVT',
    )..timeSeries = TimeSeriesData(samples: const <double>[0], sampleRate: 100);
    logic.datasets[dataset.id] = dataset;
    importNode.datasetStates[dataset.id] = DatasetState.done;

    final NodePersistenceTableSnapshot table =
        (await logic.datasetStatusSnapshotForNode(
          viewerNode.id,
        )).persistenceTable;
    final NodePersistenceColumn markerInput = table.columns.singleWhere(
      (NodePersistenceColumn column) =>
          column.direction == NodePersistenceDirection.input &&
          column.artifact == NodePersistenceArtifact.markers,
    );

    expect(markerInput.synthetic, isFalse);
    expect(
      table.rows.single.cells[markerInput.id]!.status,
      NodePersistenceStatus.inputReady,
    );
  });

  testWidgets('visualization surface starts with no datasets selected', (
    WidgetTester tester,
  ) async {
    final CanvasLogic logic = CanvasLogic();
    logic.addNode(ImportNodeType());
    logic.addNode(VisualizationNodeType());

    final NodeModel importNode = logic.nodes[0];
    final NodeModel visualizationNode = logic.nodes[1];
    logic.connections.add(<String, dynamic>{
      'fromNode': importNode.id,
      'fromPort': 0,
      'toNode': visualizationNode.id,
      'toPort': 0,
    });

    final Dataset dataset = Dataset('dataset-1', label: 'PVT.set');
    dataset.timeSeries = TimeSeriesData(
      samples: const <double>[0.0, 1.0, 0.5, -0.5],
      sampleRate: 1000.0,
      source: 'synthetic_signal',
    );
    logic.datasets[dataset.label] = dataset;
    importNode.datasetStates[dataset.id] = DatasetState.done;

    final VisualizationSourceRef sourceRef = logic
        .visualizationSourceRefsForNode(visualizationNode.id)
        .single;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: VisualizationSurface(
            logic: logic,
            nodeId: visualizationNode.id,
            onChanged: null,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('No dataset selected'), findsOneWidget);
    expect(
      tester
          .widget<RadioGroup<String>>(
            find.byKey(const ValueKey<String>('viewer-dataset-radio-group')),
          )
          .groupValue,
      isNull,
    );
    expect(find.text(sourceRef.displayLabel), findsOneWidget);
  });

  testWidgets('time-series dataset selection is mutually exclusive', (
    WidgetTester tester,
  ) async {
    final CanvasLogic logic = CanvasLogic();
    logic.addNode(ImportNodeType());
    logic.addNode(VisualizationNodeType());

    final NodeModel importNode = logic.nodes[0];
    final NodeModel visualizationNode = logic.nodes[1];
    logic.connections.add(<String, dynamic>{
      'fromNode': importNode.id,
      'fromPort': 0,
      'toNode': visualizationNode.id,
      'toPort': 0,
    });

    for (final String id in <String>['dataset-a', 'dataset-b']) {
      final Dataset dataset = Dataset(id, label: '$id.set');
      dataset.timeSeries = TimeSeriesData(
        samples: const <double>[0.0, 1.0, 0.5, -0.5],
        sampleRate: 1000.0,
        source: 'synthetic_signal',
      );
      logic.datasets[id] = dataset;
      importNode.datasetStates[id] = DatasetState.done;
    }

    final List<VisualizationSourceRef> refs = logic
        .visualizationSourceRefsForNode(visualizationNode.id);
    expect(refs, hasLength(2));

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: VisualizationSurface(
            logic: logic,
            nodeId: visualizationNode.id,
            onChanged: null,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text(refs.first.displayLabel));
    await tester.pump();
    expect(
      tester
          .widget<RadioGroup<String>>(
            find.byKey(const ValueKey<String>('viewer-dataset-radio-group')),
          )
          .groupValue,
      refs.first.key,
    );

    await tester.tap(find.text(refs.last.displayLabel));
    await tester.pump();
    expect(
      tester
          .widget<RadioGroup<String>>(
            find.byKey(const ValueKey<String>('viewer-dataset-radio-group')),
          )
          .groupValue,
      refs.last.key,
    );
  });

  testWidgets('raw viewer Control-scroll zooms the voltage axis', (
    WidgetTester tester,
  ) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(1600, 900);
    addTearDown(tester.view.reset);

    final Dataset dataset = Dataset('scroll-zoom', label: 'scroll-zoom.set');
    dataset.timeSeries = TimeSeriesData(
      samples: List<double>.generate(1000, (int index) => index % 20 - 10),
      sampleRate: 100.0,
      source: 'synthetic_signal',
    );
    final Map<String, dynamic> params = <String, dynamic>{'y_scale_uv': 100.0};

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 1200,
            height: 700,
            child: RawSignalBrowser(dataset: dataset, params: params),
          ),
        ),
      ),
    );
    await tester.pump();

    final Offset traceCenter = tester.getCenter(
      find.byKey(const ValueKey<String>('raw-trace-viewport')),
    );
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendEventToBinding(
      PointerScrollEvent(
        position: traceCenter,
        scrollDelta: const Offset(0, -20),
      ),
    );
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();

    expect(params['y_scale_uv'], 50.0);
  });

  testWidgets('raw viewer uses close instead of quit', (
    WidgetTester tester,
  ) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(1600, 900);
    addTearDown(tester.view.reset);
    final Dataset dataset = Dataset('close-viewer', label: 'Example')
      ..timeSeries = TimeSeriesData(
        samples: List<double>.filled(100, 0),
        sampleRate: 100,
        channelLabels: const <String>['Cz'],
      );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 1200,
            height: 700,
            child: RawSignalBrowser(
              dataset: dataset,
              params: <String, dynamic>{},
              onClose: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Close'), findsOneWidget);
    expect(find.text('Quit'), findsNothing);
    expect(find.text('Save and run'), findsNothing);
    expect(find.byType(ViewerTraceSurface), findsOneWidget);
    expect(find.byType(ViewerScaleCluster), findsOneWidget);
    expect(find.byType(ViewerTimeAxisBar), findsOneWidget);
    expect(find.byType(ViewerTimelineBar), findsOneWidget);
  });

  test('impedance visualization selects imported impedance datasets', () {
    final CanvasLogic logic = CanvasLogic();
    logic.addNode(ImpedancesNodeType());
    final NodeModel node = logic.nodes.single;
    final Dataset dataset = Dataset('dataset-1', label: 'PVT');
    dataset.timeSeries = TimeSeriesData(
      samples: const <double>[0.0],
      sampleRate: 256.0,
      channelLabels: const <String>['Cz'],
      impedanceData: ImpedanceData(
        channelLabels: const <String>['Cz'],
        measurementTimesMicros: const <int>[0, 2000000],
        ohmsByChannel: const <List<double?>>[
          <double?>[10000.0, 12000.0],
        ],
      ),
    );
    logic.datasets[dataset.id] = dataset;
    node.datasetStates[dataset.id] = DatasetState.done;

    expect(
      logic.visualizationViewForNodeAndDatasets(node, <Dataset>[dataset]),
      'impedances',
    );
    expect(logic.visualizationSourceRefsForNode(node.id), hasLength(1));
  });

  test('impedance grid wraps at the nearest square-root column count', () {
    final ImpedanceLayout layout = layoutImpedanceCircles(
      channelLabels: List<String>.generate(8, (int index) => 'Ch$index'),
      coordinates: const <String, ChannelCoordinate>{},
      viewportSize: const Size(500, 500),
    );

    expect(layout.usesCoordinates, isFalse);
    expect(layout.positions[0].dy, layout.positions[2].dy);
    expect(layout.positions[3].dx, layout.positions[0].dx);
    expect(layout.positions[3].dy, greaterThan(layout.positions[0].dy));
  });

  test(
    'impedance coordinate layout preserves direction and avoids overlap',
    () {
      const Map<String, ChannelCoordinate> coordinates =
          <String, ChannelCoordinate>{
            'a': ChannelCoordinate(label: 'A', x: 1, y: 1, z: 0),
            'b': ChannelCoordinate(label: 'B', x: -1, y: 2, z: 0),
            'c': ChannelCoordinate(label: 'C', x: 2, y: -1, z: 0),
          };
      final ImpedanceLayout layout = layoutImpedanceCircles(
        channelLabels: const <String>['A', 'B', 'C'],
        coordinates: coordinates,
        viewportSize: const Size(500, 400),
      );
      final Offset origin = Offset(
        layout.surfaceSize.width / 2,
        layout.surfaceSize.height / 2,
      );

      expect(layout.usesCoordinates, isTrue);
      expect(
        (layout.positions[0] - origin).dy / (layout.positions[0] - origin).dx,
        closeTo(-1, 1e-9),
      );
      for (int first = 0; first < layout.positions.length; first++) {
        for (
          int second = first + 1;
          second < layout.positions.length;
          second++
        ) {
          expect(
            (layout.positions[first] - layout.positions[second]).distance,
            greaterThanOrEqualTo(layout.circleRadius * 2),
          );
        }
      }
    },
  );

  test('impedance neighbors reject a pair when either side is closer', () {
    const List<ChannelCoordinate> coordinates = <ChannelCoordinate>[
      ChannelCoordinate(label: 'A', x: 0, y: 0, z: 0),
      ChannelCoordinate(label: 'B', x: 2, y: 0, z: 0),
      ChannelCoordinate(label: 'C', x: -1, y: 0, z: 0),
    ];
    final List<ImpedanceNeighborPair> pairs = impedanceNeighborPairs(
      coordinates,
    );

    expect(
      pairs.map((ImpedanceNeighborPair pair) => '${pair.first}-${pair.second}'),
      <String>['0-2'],
    );
  });

  test(
    'impedance node accepts impedance data with optional coordinates',
    () async {
      final ImpedancesNodeType nodeType = ImpedancesNodeType();
      final Dataset dataset = Dataset('dataset-1', label: 'PVT');
      dataset.timeSeries = TimeSeriesData(
        samples: const <double>[0.0],
        sampleRate: 256.0,
        channelLabels: const <String>['Cz'],
        channelCoordinates: const <String, ChannelCoordinate>{
          'cz': ChannelCoordinate(label: 'Cz', x: 0, y: 0, z: 1),
        },
        impedanceData: ImpedanceData(
          channelLabels: const <String>['Cz'],
          measurementTimesMicros: const <int>[0, 2000000],
          ohmsByChannel: const <List<double?>>[
            <double?>[10000.0, 12000.0],
          ],
        ),
      );
      await nodeType.run(
        dataset,
        Map<String, dynamic>.from(nodeType.defaultParams),
      );

      expect(dataset.ram['impedances.config'], isA<Map<String, dynamic>>());
      expect(
        dataset.timeSeries!.impedanceData!.ohmsByChannel.single.last,
        12000,
      );
      expect(dataset.timeSeries!.channelCoordinates, contains('cz'));
    },
  );

  test('impedance node requires impedance input', () async {
    final ImpedancesNodeType nodeType = ImpedancesNodeType();
    final Dataset dataset = Dataset('no-impedance');

    await expectLater(
      nodeType.run(dataset, Map<String, dynamic>.from(nodeType.defaultParams)),
      throwsA(isA<StateError>()),
    );
  });

  testWidgets('node dialog exposes its save and run callback', (
    WidgetTester tester,
  ) async {
    final ImpedancesNodeType nodeType = ImpedancesNodeType();
    Map<String, dynamic>? runParams;
    final Dataset dataset = Dataset('dialog-dataset', label: 'PVT');
    final Dataset hiddenDataset = Dataset(
      'unavailable-dialog-dataset',
      label: 'Hidden sibling dataset',
    );
    Future<String> action(Map<String, dynamic> _, Set<String> __) async => 'ok';
    final NodeDatasetActions datasetActions = NodeDatasetActions(
      supportsDisk: true,
      refresh: (_) async => const NodeDatasetStatusSnapshot(
        availableDatasetIds: <String>{'dialog-dataset'},
        processedDatasetStates: <String, DatasetState>{
          'dialog-dataset': DatasetState.done,
        },
        ramLoadedDatasetIds: <String>{'dialog-dataset'},
        diskSavedDatasetIds: <String>{'dialog-dataset'},
        persistenceTable: NodePersistenceTableSnapshot(
          columns: <NodePersistenceColumn>[
            NodePersistenceColumn(
              id: 'input:source:timeSeries',
              direction: NodePersistenceDirection.input,
              connectedNodeId: 'source',
              connectedNodeLabel: '#1 Import',
              artifact: NodePersistenceArtifact.timeSeries,
            ),
            NodePersistenceColumn(
              id: 'output:node:timeSeries',
              direction: NodePersistenceDirection.output,
              connectedNodeId: 'node',
              connectedNodeLabel: '#2 Impedances output',
              artifact: NodePersistenceArtifact.timeSeries,
              selectedNodeOutput: true,
            ),
          ],
          rows: <NodePersistenceRow>[
            NodePersistenceRow(
              datasetId: 'dialog-dataset',
              datasetLabel: 'PVT',
              cells: <String, NodePersistenceCell>{
                'input:source:timeSeries': NodePersistenceCell(
                  status: NodePersistenceStatus.inputReady,
                ),
                'output:node:timeSeries': NodePersistenceCell(
                  status: NodePersistenceStatus.outputDone,
                  active: true,
                  artifactId: 'node:dialog-dataset:timeSeries',
                  producerNodeId: 'node',
                  revision: 2,
                  createdAtUtcMicros: 123456789,
                ),
              },
            ),
          ],
        ),
      ),
      hasLoadableDiskCache: (_, __) async => true,
      runAllPrevious: action,
      runThisNode: action,
      clearResults: action,
      loadFromDisk: action,
      purgeActiveMemory: action,
      saveToDisk: action,
      purgeFromDisk: action,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (BuildContext context) => TextButton(
              onPressed: () {
                showDialog<void>(
                  context: context,
                  builder: (_) => nodeType.buildConfigWidget(
                    Map<String, dynamic>.from(nodeType.defaultParams),
                    (_) {},
                    onSaveAndRun: (Map<String, dynamic> params) {
                      runParams = params;
                    },
                    datasetActions: datasetActions,
                    datasets: <String, Dataset>{
                      dataset.id: dataset,
                      hiddenDataset.id: hiddenDataset,
                    },
                    availableDatasetIds: <String>{dataset.id},
                    datasetSourceLabels: const <String, List<String>>{},
                    processedDatasetStates: const <String, DatasetState>{},
                    portStatusSummary: const NodePortStatusSummary(
                      inputs: <NodePortDatasetSummary>[],
                      outputs: <NodePortDatasetSummary>[],
                    ),
                    processingSteps: const <String>[],
                  ),
                );
              },
              child: const Text('Open editor'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open editor'));
    await tester.pumpAndSettle();
    expect(find.text('Save & Run'), findsOneWidget);
    expect(find.text('Parameters'), findsOneWidget);
    expect(find.text('Persistence'), findsNothing);
    expect(find.text('Algorithm'), findsOneWidget);
    expect(find.text('PVT'), findsOneWidget);
    expect(find.text('Hidden sibling dataset'), findsNothing);

    await tester.tap(find.text('Algorithm'));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'No reviewed algorithm description has been attached to this node yet.',
      ),
      findsOneWidget,
    );

    await tester.tap(find.text('Parameters'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('node-parameters-tab-content')),
      findsOneWidget,
    );

    await tester.tap(find.text('Save & Run'));
    await tester.pumpAndSettle();

    expect(runParams, isNotNull);
    expect(runParams!['display_mode'], 'window');
    expect(runParams!['impedance_measurement_index'], -1);
  });

  testWidgets(
    'import dialog keeps guidance in help and uses compact controls',
    (WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(1200, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final ImportNodeType nodeType = ImportNodeType();
      final Dataset dataset = Dataset('/tmp/recording.cnt', label: 'Recording');
      final Map<String, Dataset> datasets = <String, Dataset>{
        dataset.id: dataset,
      };

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (BuildContext context) => TextButton(
                onPressed: () {
                  showDialog<void>(
                    context: context,
                    builder: (_) => nodeType.buildConfigWidget(
                      Map<String, dynamic>.from(nodeType.defaultParams),
                      (_) {},
                      datasets: datasets,
                      availableDatasetIds: <String>{dataset.id},
                      datasetSourceLabels: const <String, List<String>>{},
                      processedDatasetStates: const <String, DatasetState>{},
                      portStatusSummary: const NodePortStatusSummary(
                        inputs: <NodePortDatasetSummary>[],
                        outputs: <NodePortDatasetSummary>[],
                      ),
                      processingSteps: const <String>[],
                    ),
                  );
                },
                child: const Text('Open import'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open import'));
      await tester.pumpAndSettle();

      expect(find.text('Filename'), findsOneWidget);
      expect(find.text('Name'), findsOneWidget);
      expect(find.text('Rename'), findsOneWidget);
      expect(find.textContaining('CSV, TSV'), findsNothing);

      await tester.tap(find.byTooltip('Help'));
      await tester.pumpAndSettle();
      expect(find.textContaining('CSV, TSV'), findsOneWidget);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();

      expect(find.text('Unselect all'), findsOneWidget);
      await tester.tap(find.text('Unselect all'));
      await tester.pumpAndSettle();
      expect(find.text('Select all'), findsOneWidget);
    },
  );

  test('artifact identity and change sets serialize cleanly', () {
    const ArtifactIdentity identity = ArtifactIdentity(
      artifactId: 'artifact-node-2-dataset-1-signal',
      datasetId: 'dataset-1',
      kind: BrainStoryArtifactKind.timeSeries,
      createdAtUtcMicros: 123456789,
      producerNodeId: 'node-2',
      sourceArtifactIds: <String>['artifact-node-1-dataset-1-signal'],
      revision: 3,
    );
    const ArtifactChangeSet changeSet = ArtifactChangeSet(
      datasetId: 'dataset-1',
      sourceNodeId: 'node-3',
      changeTypes: <ArtifactChangeType>{
        ArtifactChangeType.channelTopology,
        ArtifactChangeType.channelLabels,
      },
      artifactIds: <String>['artifact-node-2-dataset-1-signal'],
      affectedChannelLabels: <String>['Cz'],
      affectedChannelIndices: <int>[1],
      description: 'Removed Cz',
    );

    final ArtifactIdentity restoredIdentity = ArtifactIdentity.fromJson(
      identity.toJson(),
    );
    final ArtifactChangeSet restoredChangeSet = ArtifactChangeSet.fromJson(
      changeSet.toJson(),
    );

    expect(restoredIdentity.artifactId, identity.artifactId);
    expect(restoredIdentity.kind, BrainStoryArtifactKind.timeSeries);
    expect(restoredIdentity.createdAtUtcMicros, 123456789);
    expect(
      restoredIdentity.sourceArtifactIds.single,
      'artifact-node-1-dataset-1-signal',
    );
    expect(restoredChangeSet.touchesChannelTopology, isTrue);
    expect(restoredChangeSet.touchesSamples, isFalse);
    expect(restoredChangeSet.isChannelScoped, isTrue);
  });

  test('legacy artifact identities receive a migration timestamp', () {
    final int before = DateTime.now().toUtc().microsecondsSinceEpoch;
    final ArtifactIdentity identity =
        ArtifactIdentity.fromJson(<String, dynamic>{
          'artifactId': 'legacy-artifact',
          'datasetId': 'dataset-1',
          'kind': 'timeSeries',
        });
    final int after = DateTime.now().toUtc().microsecondsSinceEpoch;

    expect(identity.createdAtUtcMicros, inInclusiveRange(before, after));
    expect(identity.toJson(), contains('createdAtUtcMicros'));
  });

  test('dataset artifact snapshots preserve artifact identities', () {
    final Dataset dataset = Dataset('dataset-1', label: 'Example');
    dataset.timeSeries = TimeSeriesData(
      samples: <double>[1, 2, 3],
      sampleRate: 1000,
      channelLabels: <String>['Cz'],
    );
    dataset.setArtifactIdentity(
      const ArtifactIdentity(
        artifactId: 'node-1-dataset-1-time-series',
        datasetId: 'dataset-1',
        kind: BrainStoryArtifactKind.timeSeries,
        createdAtUtcMicros: 2000000,
        producerNodeId: 'node-1',
      ),
    );

    final DatasetArtifactSnapshot snapshot =
        DatasetArtifactSnapshot.fromDataset(dataset);
    final DatasetArtifactSnapshot restored = DatasetArtifactSnapshot.fromJson(
      snapshot.toJson(),
    );
    final Dataset target = Dataset('dataset-1', label: 'Target');

    restored.applyToDataset(target);

    expect(
      restored
          .artifactIdentities[BrainStoryArtifactKind.timeSeries]!
          .artifactId,
      'node-1-dataset-1-time-series',
    );
    expect(
      restored
          .artifactIdentities[BrainStoryArtifactKind.timeSeries]!
          .createdAtUtcMicros,
      2000000,
    );
    expect(
      target
          .artifactIdentityFor(BrainStoryArtifactKind.timeSeries)!
          .producerNodeId,
      'node-1',
    );
    expect(target.timeSeries!.sampleRate, 1000);
  });

  test(
    'RAM snapshots share stored artifacts but isolate restored branches',
    () {
      final Dataset source = Dataset('source', label: 'Source');
      source.timeSeries = TimeSeriesData(
        channelSamples: <List<double>>[
          <double>[1, 2, 3],
        ],
        sampleRate: 100,
        channelLabels: const <String>['Cz'],
      );
      source.spectrum = FrequencySpectrumData(
        frequencies: <double>[1, 2],
        power: <double>[3, 4],
        segmentCount: 1,
        source: 'test',
      );

      final DatasetArtifactSnapshot snapshot =
          DatasetArtifactSnapshot.fromDataset(source, copyArtifacts: false);
      expect(snapshot.timeSeries, same(source.timeSeries));
      expect(snapshot.spectrum, same(source.spectrum));

      final Dataset branch = Dataset('source', label: 'Branch');
      snapshot.applyToDataset(branch);
      expect(branch.timeSeries, isNot(same(snapshot.timeSeries)));
      expect(branch.spectrum, isNot(same(snapshot.spectrum)));

      branch.timeSeries!.channelSamples.first[0] = 99;
      branch.spectrum!.power[0] = 88;
      expect(snapshot.timeSeries!.channelSamples.first[0], 1);
      expect(snapshot.spectrum!.power[0], 3);
    },
  );

  test('BST artifact policy controls embedded snapshot round trips', () async {
    final CanvasLogic logic = CanvasLogic();
    final Dataset dataset = Dataset('dataset-1', label: 'Example')
      ..timeSeries = TimeSeriesData(
        samples: const <double>[0, 1, 0, -1],
        sampleRate: 100,
        channelLabels: const <String>['Cz'],
      );
    logic.datasets[dataset.id] = dataset;
    logic.addNode(ImportNodeType());
    logic.addNode(BandpassNodeType());
    final NodeModel input = logic.nodes[0];
    final NodeModel bandpass = logic.nodes[1];
    logic.connections.add(<String, dynamic>{
      'fromNode': input.id,
      'fromPort': 0,
      'toNode': bandpass.id,
      'toPort': 0,
    });
    input.datasetStates[dataset.id] = DatasetState.done;
    bandpass.datasetStates[dataset.id] = DatasetState.ready;
    await logic.runThisStep(bandpass.id, datasetIds: <String>{dataset.id});

    final Map<String, dynamic> pipelineOnly = logic.exportProjectJson();
    expect(pipelineOnly['artifactSavePolicy'], 'pipelineOnly');
    expect(pipelineOnly['artifacts'], isEmpty);

    final Map<String, dynamic> withArtifacts = logic.exportProjectJson(
      artifactSavePolicy: 'everything',
    );
    expect(withArtifacts['artifactSavePolicy'], 'everything');
    expect(withArtifacts['artifacts'], isNotEmpty);

    final CanvasLogic restored = CanvasLogic()
      ..importProjectJson(withArtifacts);
    final NodeModel restoredBandpass = restored.nodes.firstWhere(
      (NodeModel node) => node.type is BandpassNodeType,
    );
    final Dataset restoredDataset = restored.datasets.values.single;
    final NodeDatasetStatusSnapshot beforeMaterializing = await restored
        .datasetStatusSnapshotForNode(restoredBandpass.id);
    expect(beforeMaterializing.ramLoadedDatasetIds, isEmpty);
    final Dataset restoredView = await restored.materializedDatasetViewForNode(
      restoredBandpass.id,
      restoredDataset,
    );
    expect(restoredView.timeSeries, isNotNull);
    expect(restoredView.timeSeries!.channelLabels, <String>['Cz']);
    final NodeDatasetStatusSnapshot afterMaterializing = await restored
        .datasetStatusSnapshotForNode(restoredBandpass.id);
    expect(
      afterMaterializing.ramLoadedDatasetIds,
      contains(restoredDataset.id),
    );
  });

  test('channel edit change sets describe topology changes', () {
    final TimeSeriesData timeSeries = TimeSeriesData(
      channelSamples: const <List<double>>[
        <double>[1, 2, 3],
        <double>[4, 5, 6],
      ],
      sampleRate: 1000,
      channelLabels: const <String>['Fz', 'Cz'],
    );
    final ArtifactChangeSet changeSet = EditChannelsNodeType.changeSetForConfig(
      datasetId: 'dataset-1',
      timeSeries: timeSeries,
      config: <String, dynamic>{
        'edits': <String, dynamic>{
          '1': <String, dynamic>{'remove': true, 'removeMode': 'delete'},
        },
      },
    );

    expect(changeSet.touchesChannelTopology, isTrue);
    expect(changeSet.touchesSamples, isTrue);
    expect(changeSet.affectedChannelLabels, <String>['Cz']);
    expect(changeSet.affectedChannelIndices, <int>[1]);
  });

  test('channel deletion stays bound to its original label', () {
    final TimeSeriesData source = TimeSeriesData(
      channelSamples: const <List<double>>[
        <double>[1, 2, 3],
        <double>[4, 5, 6],
        <double>[7, 8, 9],
      ],
      sampleRate: 1000,
      channelLabels: const <String>['Fz', 'Cz', 'Pz'],
    );
    final Map<String, dynamic> config =
        EditChannelsNodeType.bindConfigToChannelLabels(<String, dynamic>{
          'edits': <String, dynamic>{
            '1': <String, dynamic>{'remove': true, 'removeMode': 'delete'},
          },
        }, source.channelLabels);

    final TimeSeriesData first = EditChannelsNodeType.applyChannelEdits(
      source,
      config,
    );
    final TimeSeriesData second = EditChannelsNodeType.applyChannelEdits(
      first,
      config,
    );

    expect(first.channelLabels, <String>['Fz', 'Pz']);
    expect(second.channelLabels, <String>['Fz', 'Pz']);
    expect(second.channels, first.channels);
  });

  test('channel removal marks downstream signal nodes stale', () async {
    final CanvasLogic logic = CanvasLogic();
    final Dataset dataset = Dataset('dataset-1', label: 'Example');
    dataset.timeSeries = TimeSeriesData(
      channelSamples: const <List<double>>[
        <double>[1, 2, 3],
        <double>[4, 5, 6],
        <double>[7, 8, 9],
      ],
      sampleRate: 1000,
      channelLabels: const <String>['Fz', 'Cz', 'Pz'],
    );
    logic.datasets[dataset.id] = dataset;
    logic.addNode(ImportNodeType());
    logic.addNode(EditChannelsNodeType());
    logic.addNode(PSDNodeType());

    final NodeModel importNode = logic.nodes[0];
    final NodeModel editNode = logic.nodes[1];
    final NodeModel psdNode = logic.nodes[2];
    logic.connections
      ..add(<String, dynamic>{
        'fromNode': importNode.id,
        'fromPort': 0,
        'toNode': editNode.id,
        'toPort': 0,
      })
      ..add(<String, dynamic>{
        'fromNode': editNode.id,
        'fromPort': 0,
        'toNode': psdNode.id,
        'toPort': 0,
      });
    importNode.datasetStates[dataset.id] = DatasetState.done;
    editNode.datasetStates[dataset.id] = DatasetState.ready;
    psdNode.datasetStates[dataset.id] = DatasetState.done;
    EditChannelsNodeType.setConfigForDataset(
      editNode.params,
      dataset.id,
      <String, dynamic>{
        'edits': <String, dynamic>{
          '1': <String, dynamic>{'remove': true, 'removeMode': 'delete'},
        },
      },
    );

    await logic.runThisStep(editNode.id, datasetIds: <String>{dataset.id});

    expect(editNode.datasetStates[dataset.id], DatasetState.done);
    expect(psdNode.datasetStates[dataset.id], DatasetState.stale);
    expect(dataset.timeSeries!.channelLabels, <String>['Fz', 'Pz']);

    editNode.datasetStates[dataset.id] = DatasetState.stale;
    await logic.runThisStep(editNode.id, datasetIds: <String>{dataset.id});

    expect(editNode.datasetStates[dataset.id], DatasetState.done);
    expect(dataset.timeSeries!.channelLabels, <String>['Fz', 'Pz']);
    expect(dataset.timeSeries!.channels.last, <double>[7, 8, 9]);
  });

  test('marker edits stale only marker-scoped ICA fits', () async {
    final CanvasLogic logic = CanvasLogic(runUiYieldsEnabled: false);
    final Dataset dataset = Dataset('ica-marker-dataset', label: 'Example')
      ..timeSeries = TimeSeriesData(
        channelSamples: const <List<double>>[
          <double>[1, 2, 3, 4],
          <double>[4, 3, 2, 1],
        ],
        sampleRate: 100,
        channelLabels: const <String>['Fz', 'Cz'],
        markers: const <TimeMarker>[
          TimeMarker(onsetMicros: 1000, label: 'blink'),
        ],
      );
    logic.datasets[dataset.id] = dataset;
    logic.addNode(ImportNodeType());
    logic.addNode(AddRemoveMarkersNodeType());
    logic.addNode(ICANodeType());
    logic.addNode(ICANodeType());
    final NodeModel source = logic.nodes[0];
    final NodeModel markerEdit = logic.nodes[1];
    final NodeModel markerIca = logic.nodes[2];
    final NodeModel wholeIca = logic.nodes[3];
    markerIca.params['fitScope'] = 'markers';
    wholeIca.params['fitScope'] = 'whole';
    markerEdit.params
      ..['markers'] = <Map<String, dynamic>>[
        <String, dynamic>{
          'datasetId': dataset.id,
          'label': 'blink',
          'onsetMicros': 2000,
          'durationMicros': 0,
          'markerType': MarkerType.event,
        },
      ]
      ..['applyEmptyMarkerSet'] = true
      ..['markerEditSourceDatasetId'] = dataset.id;
    logic.connections.addAll(<Map<String, dynamic>>[
      <String, dynamic>{
        'fromNode': source.id,
        'fromPort': 0,
        'toNode': markerEdit.id,
        'toPort': 0,
      },
      for (final NodeModel ica in <NodeModel>[markerIca, wholeIca])
        <String, dynamic>{
          'fromNode': markerEdit.id,
          'fromPort': 0,
          'toNode': ica.id,
          'toPort': 0,
        },
    ]);
    source.datasetStates[dataset.id] = DatasetState.done;
    markerEdit.datasetStates[dataset.id] = DatasetState.ready;
    markerIca.datasetStates[dataset.id] = DatasetState.done;
    wholeIca.datasetStates[dataset.id] = DatasetState.done;

    await logic.runThisStep(markerEdit.id, datasetIds: <String>{dataset.id});

    expect(markerIca.datasetStates[dataset.id], DatasetState.stale);
    expect(wholeIca.datasetStates[dataset.id], DatasetState.done);
  });

  test(
    'saving marker parameters preserves marker-independent ICA fits',
    () async {
      final CanvasLogic logic = CanvasLogic(runUiYieldsEnabled: false);
      final Dataset dataset =
          Dataset('ica-saved-marker-dataset', label: 'Example')
            ..timeSeries = TimeSeriesData(
              channelSamples: const <List<double>>[
                <double>[1, 2, 3, 4],
                <double>[4, 3, 2, 1],
              ],
              sampleRate: 100,
              channelLabels: const <String>['Fz', 'Cz'],
              markers: const <TimeMarker>[
                TimeMarker(onsetMicros: 1000, label: 'blink'),
              ],
            );
      logic.datasets[dataset.id] = dataset;
      logic.addNode(ImportNodeType());
      logic.addNode(AddRemoveMarkersNodeType());
      logic.addNode(ICANodeType());
      logic.addNode(ICANodeType());
      final NodeModel source = logic.nodes[0];
      final NodeModel markerEdit = logic.nodes[1];
      final NodeModel markerIca = logic.nodes[2];
      final NodeModel wholeIca = logic.nodes[3];
      markerIca.params['fitScope'] = 'markers';
      wholeIca.params['fitScope'] = 'whole';
      logic.connections.addAll(<Map<String, dynamic>>[
        <String, dynamic>{
          'fromNode': source.id,
          'fromPort': 0,
          'toNode': markerEdit.id,
          'toPort': 0,
        },
        for (final NodeModel ica in <NodeModel>[markerIca, wholeIca])
          <String, dynamic>{
            'fromNode': markerEdit.id,
            'fromPort': 0,
            'toNode': ica.id,
            'toPort': 0,
          },
      ]);
      source.datasetStates[dataset.id] = DatasetState.done;
      markerEdit.datasetStates[dataset.id] = DatasetState.done;
      markerIca.datasetStates[dataset.id] = DatasetState.done;
      wholeIca.datasetStates[dataset.id] = DatasetState.done;

      await logic.persistViewerEdits(
        viewerNodeId: source.id,
        dataset: dataset,
        markerEdits: <Map<String, dynamic>>[
          <String, dynamic>{
            'datasetId': dataset.id,
            'label': 'blink',
            'onsetMicros': 2000,
            'durationMicros': 0,
            'markerType': MarkerType.event,
          },
        ],
        saveToExistingNode: true,
      );

      expect(markerEdit.datasetStates[dataset.id], DatasetState.stale);
      expect(markerIca.datasetStates[dataset.id], DatasetState.stale);
      expect(wholeIca.datasetStates[dataset.id], DatasetState.done);
    },
  );

  test('node runs stamp output artifact identity and lineage', () async {
    final CanvasLogic logic = CanvasLogic();
    final Dataset dataset = Dataset('dataset-1', label: 'Example');
    dataset.timeSeries = TimeSeriesData(
      samples: List<double>.generate(
        128,
        (int index) => math.sin(2 * math.pi * 10 * index / 128),
      ),
      sampleRate: 128,
      channelLabels: const <String>['Cz'],
    );
    dataset.setArtifactIdentity(
      const ArtifactIdentity(
        artifactId: 'import-node:dataset-1:timeSeries',
        datasetId: 'dataset-1',
        kind: BrainStoryArtifactKind.timeSeries,
        createdAtUtcMicros: 3000000,
        producerNodeId: 'import-node',
      ),
    );
    logic.datasets[dataset.id] = dataset;
    logic.addNode(ImportNodeType());
    logic.addNode(PSDNodeType());

    final NodeModel importNode = logic.nodes[0];
    final NodeModel psdNode = logic.nodes[1];
    logic.connections.add(<String, dynamic>{
      'fromNode': importNode.id,
      'fromPort': 0,
      'toNode': psdNode.id,
      'toPort': 0,
    });
    importNode.datasetStates[dataset.id] = DatasetState.done;
    psdNode.datasetStates[dataset.id] = DatasetState.ready;

    await logic.runThisStep(psdNode.id, datasetIds: <String>{dataset.id});

    final ArtifactIdentity? spectrumIdentity = dataset.artifactIdentityFor(
      BrainStoryArtifactKind.spectrum,
    );
    expect(spectrumIdentity, isNotNull);
    expect(spectrumIdentity!.producerNodeId, psdNode.id);
    expect(spectrumIdentity.createdAtUtcMicros, greaterThan(0));
    expect(spectrumIdentity.datasetId, dataset.id);
    expect(spectrumIdentity.artifactId, '${psdNode.id}:${dataset.id}:spectrum');
    final NodeModel markerNode = logic.nodes.firstWhere(
      (NodeModel node) =>
          node.type is AddRemoveMarkersNodeType &&
          node.params['generatedMarkerLabel'] == 'FFT Window',
    );
    final NodeModel segmentationNode = logic.nodes.firstWhere(
      (NodeModel node) => node.type is SegmentationNodeType,
    );
    expect(markerNode.datasetStates[dataset.id], DatasetState.done);
    expect(segmentationNode.datasetStates[dataset.id], DatasetState.done);
    expect(psdNode.datasetStates[dataset.id], DatasetState.done);
    expect(
      spectrumIdentity.sourceArtifactIds,
      contains('${segmentationNode.id}:${dataset.id}:segmentedTimeSeries'),
    );
    expect(
      dataset
          .artifactIdentityFor(BrainStoryArtifactKind.timeSeries)!
          .producerNodeId,
      'import-node',
    );
    expect(
      dataset
          .artifactIdentityFor(BrainStoryArtifactKind.markers)!
          .producerNodeId,
      markerNode.id,
    );
  });

  test(
    'marker edits persist downstream while upstream markers stay original',
    () async {
      final Directory tempDir = await Directory.systemTemp.createTemp(
        'brainstory_marker_persistence_',
      );
      addTearDown(() async {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });
      final File vhdrFile = File(
        '${tempDir.path}${Platform.pathSeparator}sample.vhdr',
      );
      final File eegFile = File(
        '${tempDir.path}${Platform.pathSeparator}sample.eeg',
      );
      final File vmrkFile = File(
        '${tempDir.path}${Platform.pathSeparator}sample.vmrk',
      );
      await vhdrFile.writeAsString('''
Brain Vision Data Exchange Header File Version 1.0
[Common Infos]
DataFile=sample.eeg
MarkerFile=sample.vmrk
DataFormat=BINARY
DataOrientation=MULTIPLEXED
NumberOfChannels=1
SamplingInterval=1000

[Binary Infos]
BinaryFormat=INT_16

[Channel Infos]
Ch1=Cz,,
''');
      await vmrkFile.writeAsString('''
Brain Vision Data Exchange Marker File, Version 1.0
[Marker Infos]
Mk1=Stimulus,Cue,2,1,0
Mk2=Response,Response,4,1,0
''');
      final ByteData eegData = ByteData(8 * 2);
      for (int index = 0; index < 8; index++) {
        eegData.setInt16(index * 2, index + 1, Endian.little);
      }
      await eegFile.writeAsBytes(eegData.buffer.asUint8List());

      final CanvasLogic logic = CanvasLogic(runUiYieldsEnabled: false);
      final Dataset dataset = Dataset(
        'marker-persistence-dataset',
        label: 'sample.vhdr',
        path: vhdrFile.path,
      );
      logic.datasets[dataset.id] = dataset;
      logic.addNode(ImportNodeType());
      logic.addNode(AddRemoveMarkersNodeType());
      logic.addNode(ResampleNodeType());

      final NodeModel importNode = logic.nodes[0];
      final NodeModel editNode = logic.nodes[1];
      final NodeModel downstreamNode = logic.nodes[2];
      importNode.params['selectedDatasetIds'] = <String>[dataset.id];
      editNode.params['selectedDatasetIds'] = <String>[dataset.id];
      downstreamNode.params['selectedDatasetIds'] = <String>[dataset.id];
      logic.connections.addAll(<Map<String, dynamic>>[
        <String, dynamic>{
          'fromNode': importNode.id,
          'fromPort': 0,
          'toNode': editNode.id,
          'toPort': 0,
        },
        <String, dynamic>{
          'fromNode': editNode.id,
          'fromPort': 0,
          'toNode': downstreamNode.id,
          'toPort': 0,
        },
      ]);

      await logic.runThisStep(importNode.id, datasetIds: <String>{dataset.id});
      final List<TimeMarker> originalMarkers = dataset.timeSeries!.markers;
      expect(originalMarkers, isNotEmpty);
      final String originalLabel = originalMarkers.first.label;
      final List<TimeMarker> editedMarkers = originalMarkers
          .map(
            (TimeMarker marker) => marker.label == originalLabel
                ? marker.copyWith(label: 'Recoded marker')
                : marker,
          )
          .toList(growable: false);
      editNode.params['markers'] = editedMarkers
          .map(
            (TimeMarker marker) => <String, dynamic>{
              ...marker.toJson(),
              'datasetId': dataset.id,
            },
          )
          .toList(growable: false);
      editNode.params['applyEmptyMarkerSet'] = true;

      await logic.runThisStep(editNode.id, datasetIds: <String>{dataset.id});
      await logic.runThisStep(
        downstreamNode.id,
        datasetIds: <String>{dataset.id},
      );

      final Dataset upstreamView = await logic.materializedDatasetViewForNode(
        importNode.id,
        dataset,
      );
      final Dataset editView = await logic.materializedDatasetViewForNode(
        editNode.id,
        dataset,
      );
      final Dataset downstreamView = await logic.materializedDatasetViewForNode(
        downstreamNode.id,
        dataset,
      );

      expect(upstreamView.timeSeries!.markers.first.label, originalLabel);
      expect(editView.timeSeries!.markers.first.label, 'Recoded marker');
      expect(downstreamView.timeSeries!.markers.first.label, 'Recoded marker');
      expect(
        upstreamView.timeSeries!.channelSamples,
        editView.timeSeries!.channelSamples,
      );
      expect(
        editView
            .artifactIdentityFor(BrainStoryArtifactKind.timeSeries)!
            .producerNodeId,
        importNode.id,
      );
      expect(
        editView
            .artifactIdentityFor(BrainStoryArtifactKind.markers)!
            .producerNodeId,
        editNode.id,
      );

      final CanvasLogic restored = CanvasLogic()
        ..importProjectJson(logic.exportProjectJson());
      final NodeModel restoredEditNode = restored.nodes.firstWhere(
        (NodeModel node) => node.type is AddRemoveMarkersNodeType,
      );
      final Dataset restoredInput = Dataset(dataset.id, label: dataset.label)
        ..timeSeries = TimeSeriesData.fromJson(
          upstreamView.timeSeries!.toJson(),
        );
      await restoredEditNode.type.run(restoredInput, restoredEditNode.params);
      expect(restoredInput.timeSeries!.markers.first.label, 'Recoded marker');
    },
  );

  test('import keeps outputs available in RAM until a BST exists', () async {
    final CanvasLogic logic = CanvasLogic();
    final Dataset first = Dataset(
      'dataset-a',
      label: 'A.csv',
      path: 'A.csv',
      sourceBytes: Uint8List.fromList(
        utf8.encode('time,Cz\n0,0\n0.001,1\n0.002,0\n'),
      ),
    );
    final Dataset second = Dataset(
      'dataset-b',
      label: 'B.csv',
      path: 'B.csv',
      sourceBytes: Uint8List.fromList(
        utf8.encode('time,Cz\n0,2\n0.001,3\n0.002,2\n'),
      ),
    );
    logic.datasets[first.id] = first;
    logic.datasets[second.id] = second;
    logic.addNode(ImportNodeType());

    final NodeModel importNode = logic.nodes.single;
    importNode.params['selectedDatasetIds'] = <String>[first.id, second.id];

    await logic.runThisStep(
      importNode.id,
      datasetIds: <String>{first.id, second.id},
    );

    expect(importNode.datasetStates[first.id], DatasetState.done);
    expect(importNode.datasetStates[second.id], DatasetState.done);
    expect(first.timeSeries, isNotNull);
    expect(second.timeSeries, isNull);

    final Dataset reloadedSecond = await logic.materializedDatasetViewForNode(
      importNode.id,
      second,
    );
    expect(reloadedSecond.timeSeries, isNotNull);
    expect(reloadedSecond.timeSeries!.primaryChannel, <double>[2, 3, 2]);
  });

  test(
    'renaming a completed import does not reload data or stale consumers',
    () async {
      final CanvasLogic logic = CanvasLogic(runUiYieldsEnabled: false);
      final Dataset dataset = Dataset(
        'rename-only-import-dataset',
        label: 'Original.csv',
        path: 'Original.csv',
        sourceBytes: Uint8List.fromList(
          utf8.encode('time,Cz\n0,1\n0.001,2\n0.002,3\n'),
        ),
      );
      dataset.ram['source.filename'] = 'Original.csv';
      logic.datasets[dataset.id] = dataset;
      logic.addNode(ImportNodeType());
      logic.addNode(PSDNodeType());

      final NodeModel importNode = logic.nodes[0];
      final NodeModel consumerNode = logic.nodes[1];
      importNode.params['selectedDatasetIds'] = <String>[dataset.id];
      logic.connections.add(<String, dynamic>{
        'fromNode': importNode.id,
        'fromPort': 0,
        'toNode': consumerNode.id,
        'toPort': 0,
      });

      await logic.runThisStep(importNode.id, datasetIds: <String>{dataset.id});
      final ArtifactIdentity originalIdentity = dataset.artifactIdentityFor(
        BrainStoryArtifactKind.timeSeries,
      )!;
      consumerNode.datasetStates[dataset.id] = DatasetState.done;

      final Map<String, dynamic> renamedParams = Map<String, dynamic>.from(
        importNode.params,
      );
      renamedParams['datasetAliases'] = <String, dynamic>{
        dataset.id: 'Renamed recording',
      };
      logic.applyNodeParamsForTest(importNode, renamedParams);

      expect(dataset.label, 'Renamed recording');
      expect(importNode.datasetStates[dataset.id], DatasetState.done);
      expect(consumerNode.datasetStates[dataset.id], DatasetState.done);

      dataset
        ..path = '/definitely/missing/brainstory-source.csv'
        ..sourceBytes = null
        ..timeSeries = null;

      await logic.runThisStep(importNode.id, datasetIds: <String>{dataset.id});

      expect(importNode.datasetStates[dataset.id], DatasetState.done);
      expect(consumerNode.datasetStates[dataset.id], DatasetState.done);
      expect(dataset.timeSeries!.primaryChannel, <double>[1, 2, 3]);
      final Dataset cachedView = await logic.materializedDatasetViewForNode(
        importNode.id,
        dataset,
      );
      expect(cachedView.label, 'Renamed recording');
      expect(cachedView.timeSeries!.primaryChannel, <double>[1, 2, 3]);
      expect(
        cachedView
            .artifactIdentityFor(BrainStoryArtifactKind.timeSeries)!
            .revision,
        originalIdentity.revision,
      );

      final Map<String, dynamic> changedImportParams =
          Map<String, dynamic>.from(importNode.params);
      changedImportParams['sampleRateHz'] = 512.0;
      logic.applyNodeParamsForTest(importNode, changedImportParams);
      expect(importNode.datasetStates[dataset.id], DatasetState.stale);
      expect(consumerNode.datasetStates[dataset.id], DatasetState.stale);
    },
  );

  test('segmentation output stays scoped to its branch', () async {
    final CanvasLogic logic = CanvasLogic();
    final Dataset dataset = Dataset('dataset-1', label: 'Example');
    dataset.timeSeries = TimeSeriesData(
      samples: List<double>.generate(1000, (int index) => index.toDouble()),
      sampleRate: 1000,
      channelLabels: const <String>['Cz'],
      markers: const <TimeMarker>[
        TimeMarker(
          label: 'stim',
          onsetMicros: 400000,
          durationMicros: 0,
          markerType: MarkerType.event,
        ),
      ],
    );
    logic.datasets[dataset.id] = dataset;
    logic.addNode(ImportNodeType());
    logic.addNode(SegmentationNodeType());
    logic.addNode(PSDNodeType());

    final NodeModel importNode = logic.nodes[0];
    final NodeModel segmentationNode = logic.nodes[1];
    final NodeModel psdNode = logic.nodes[2];
    logic.connections.addAll(<Map<String, dynamic>>[
      <String, dynamic>{
        'fromNode': importNode.id,
        'fromPort': 0,
        'toNode': segmentationNode.id,
        'toPort': 0,
      },
      <String, dynamic>{
        'fromNode': importNode.id,
        'fromPort': 0,
        'toNode': psdNode.id,
        'toPort': 0,
      },
    ]);
    importNode.datasetStates[dataset.id] = DatasetState.done;
    segmentationNode.datasetStates[dataset.id] = DatasetState.ready;
    psdNode.datasetStates[dataset.id] = DatasetState.ready;
    segmentationNode.params['includedMarkers'] = <String, dynamic>{
      'stim': true,
    };

    await logic.runThisStep(
      segmentationNode.id,
      datasetIds: <String>{dataset.id},
    );

    final Dataset segmentationView = await logic.materializedDatasetViewForNode(
      segmentationNode.id,
      dataset,
    );
    final Dataset siblingView = await logic.materializedDatasetViewForNode(
      psdNode.id,
      dataset,
    );

    expect(segmentationView.segmentedTimeSeries, isNotNull);
    expect(siblingView.segmentedTimeSeries, isNull);
    expect(siblingView.timeSeries, isNotNull);
  });

  test(
    'saved segmentation baseline option updates graph-run segment samples',
    () async {
      final CanvasLogic logic = CanvasLogic();
      final Dataset dataset = Dataset('dataset-1', label: 'Example');
      dataset.timeSeries = TimeSeriesData(
        channelSamples: <List<double>>[
          List<double>.generate(1000, (int index) => 100.0 + index.toDouble()),
        ],
        sampleRate: 1000,
        channelLabels: const <String>['Cz'],
        markers: const <TimeMarker>[
          TimeMarker(
            label: 'stim',
            onsetMicros: 500000,
            durationMicros: 0,
            markerType: MarkerType.event,
          ),
        ],
      );
      logic.datasets[dataset.id] = dataset;
      logic.addNode(ImportNodeType());
      logic.addNode(SegmentationNodeType());
      logic.addNode(PSDNodeType());

      final NodeModel importNode = logic.nodes[0];
      final NodeModel segmentationNode = logic.nodes[1];
      final NodeModel psdNode = logic.nodes[2];
      logic.connections.addAll(<Map<String, dynamic>>[
        <String, dynamic>{
          'fromNode': importNode.id,
          'fromPort': 0,
          'toNode': segmentationNode.id,
          'toPort': 0,
        },
        <String, dynamic>{
          'fromNode': segmentationNode.id,
          'fromPort': 0,
          'toNode': psdNode.id,
          'toPort': 0,
        },
      ]);
      importNode.datasetStates[dataset.id] = DatasetState.done;
      segmentationNode.datasetStates[dataset.id] = DatasetState.ready;
      psdNode.datasetStates[dataset.id] = DatasetState.done;
      segmentationNode.params.addAll(<String, dynamic>{
        'mode': 'events',
        'eventWindowStartMs': -2.0,
        'eventWindowStopMs': 2.0,
        'eventApplyBaseline': false,
        'includedMarkers': <String, dynamic>{'event|stim': true},
      });

      await logic.runThisStep(
        segmentationNode.id,
        datasetIds: <String>{dataset.id},
      );
      expect(
        dataset.segmentedTimeSeries!
            .channelSamplesForSegment(
              dataset.segmentedTimeSeries!.segments.first,
            )
            .single,
        <double>[598.0, 599.0, 600.0, 601.0],
      );
      dataset.timeSeries = dataset.timeSeries!.copyWith(
        markers: const <TimeMarker>[],
      );

      logic.applyNodeParamsForTest(segmentationNode, <String, dynamic>{
        ...segmentationNode.params,
        'eventApplyBaseline': true,
        'eventBaselineStartMs': -2.0,
        'eventBaselineStopMs': 0.0,
      });

      expect(segmentationNode.datasetStates[dataset.id], DatasetState.stale);
      expect(psdNode.datasetStates[dataset.id], DatasetState.stale);

      await logic.runThisStep(
        segmentationNode.id,
        datasetIds: <String>{dataset.id},
      );
      final SignalSegmentData correctedSegment =
          dataset.segmentedTimeSeries!.segments.first;
      expect(correctedSegment.isSourceWindow, isFalse);
      expect(correctedSegment.channelSamples.single, <double>[
        -0.5,
        0.5,
        1.5,
        2.5,
      ]);
    },
  );

  test(
    'runThisStep refuses to recompute stale upstream dependencies',
    () async {
      final CanvasLogic logic = CanvasLogic();
      final Dataset dataset = Dataset('dataset-1', label: 'Example');
      dataset.timeSeries = TimeSeriesData(
        samples: List<double>.generate(128, (int index) => index.toDouble()),
        sampleRate: 128,
        channelLabels: const <String>['Cz'],
      );
      logic.datasets[dataset.id] = dataset;
      logic.addNode(ImportNodeType());
      logic.addNode(SegmentationNodeType());
      logic.addNode(PSDNodeType());

      final NodeModel importNode = logic.nodes[0];
      final NodeModel segmentationNode = logic.nodes[1];
      final NodeModel psdNode = logic.nodes[2];
      logic.connections.addAll(<Map<String, dynamic>>[
        <String, dynamic>{
          'fromNode': importNode.id,
          'fromPort': 0,
          'toNode': segmentationNode.id,
          'toPort': 0,
        },
        <String, dynamic>{
          'fromNode': segmentationNode.id,
          'fromPort': 0,
          'toNode': psdNode.id,
          'toPort': 0,
        },
      ]);
      importNode.datasetStates[dataset.id] = DatasetState.done;
      segmentationNode.datasetStates[dataset.id] = DatasetState.stale;
      psdNode.datasetStates[dataset.id] = DatasetState.ready;

      await expectLater(
        logic.runThisStep(psdNode.id, datasetIds: <String>{dataset.id}),
        throwsA(
          isA<StateError>().having(
            (StateError error) => error.message,
            'message',
            contains('Use Run From Start'),
          ),
        ),
      );
      expect(segmentationNode.datasetStates[dataset.id], DatasetState.stale);
    },
  );

  test('persistViewerEdits spawns a downstream edit markers node', () async {
    final CanvasLogic logic = CanvasLogic();
    final Dataset dataset = Dataset('dataset-1', label: 'Example');
    dataset.timeSeries = TimeSeriesData(
      samples: <double>[0, 1, 0, -1],
      sampleRate: 1000,
      channelLabels: <String>['Cz'],
    );
    logic.datasets['dataset-1'] = dataset;
    logic.addNode(ImportNodeType());
    final String sourceNodeId = logic.nodes.single.id;
    logic.nodes.single.datasetStates[dataset.id] = DatasetState.done;

    final String message = await logic.persistViewerEdits(
      viewerNodeId: sourceNodeId,
      dataset: dataset,
      markerEdits: <Map<String, dynamic>>[
        <String, dynamic>{
          'datasetId': dataset.id,
          'label': 'blink',
          'onsetMicros': 1000,
          'durationMicros': 500,
          'markerType': MarkerType.artifact,
        },
      ],
    );

    expect(message, 'Created Edit Markers.');
    expect(dataset.timeSeries?.markers, isEmpty);
    expect(
      logic.nodes.map((NodeModel node) => node.title),
      contains('Edit Markers'),
    );
    expect(logic.nodes, hasLength(2));

    final NodeModel editNode = logic.nodes.firstWhere(
      (NodeModel node) => node.type is AddRemoveMarkersNodeType,
    );

    expect(logic.selectedNodeId, sourceNodeId);
    expect(editNode.datasetStates[dataset.id], DatasetState.ready);
    expect(
      logic.connections.any(
        (Map<String, dynamic> connection) =>
            connection['fromNode'] == sourceNodeId &&
            connection['toNode'] == editNode.id,
      ),
      isTrue,
    );
  });

  test(
    'persistViewerEdits keeps interactive drafts in a detection node',
    () async {
      final CanvasLogic logic = CanvasLogic();
      final Dataset dataset = Dataset('dataset-1', label: 'Example');
      dataset.timeSeries = TimeSeriesData(
        samples: List<double>.filled(64, 0.0),
        sampleRate: 100,
        channelLabels: const <String>['Cz'],
        markers: const <TimeMarker>[
          TimeMarker(
            onsetMicros: 500000,
            label: 'Existing',
            markerType: MarkerType.event,
          ),
        ],
      );
      logic.datasets['dataset-1'] = dataset;
      logic.addNode(ImportNodeType());
      final String sourceNodeId = logic.nodes.single.id;
      logic.nodes.single.datasetStates[dataset.id] = DatasetState.done;

      final String message = await logic.persistViewerEdits(
        viewerNodeId: sourceNodeId,
        dataset: dataset,
        interactiveArtifactParams: <String, dynamic>{
          'artifactExemplars': <Map<String, dynamic>>[
            const ArtifactExemplarData(
              id: 'e1',
              datasetId: 'dataset-1',
              label: 'blink',
              onsetMicros: 1000000,
              durationMicros: 50000,
            ).toJson(),
          ],
          'artifactCandidates': <Map<String, dynamic>>[
            const ArtifactCandidateData(
              id: 'c1',
              datasetId: 'dataset-1',
              label: 'motion',
              onsetMicros: 2000000,
              durationMicros: 80000,
              score: 0.9,
              status: InteractiveArtifactDetectionNodeType.acceptedStatus,
            ).toJson(),
            const ArtifactCandidateData(
              id: 'c2',
              datasetId: 'dataset-1',
              label: 'blink',
              onsetMicros: 3000000,
              durationMicros: 80000,
              score: 0.8,
              status: InteractiveArtifactDetectionNodeType.pendingStatus,
            ).toJson(),
          ],
          'artifactTemplates': <Map<String, dynamic>>[],
        },
      );

      expect(message, 'Created Interactive Artifact Detection.');
      expect(
        logic.nodes.map((NodeModel node) => node.title),
        contains('Interactive Artifact Detection'),
      );

      final NodeModel detectionNode = logic.nodes.firstWhere(
        (NodeModel node) => node.type is InteractiveArtifactDetectionNodeType,
      );
      expect(detectionNode.params['selectedDatasetIds'], contains(dataset.id));
      await detectionNode.type.run(dataset, detectionNode.params);
      final List<TimeMarker> markers = dataset.timeSeries!.markers;

      expect(
        markers.map((TimeMarker marker) => marker.label),
        containsAll(<String>['Existing', 'blink', 'motion']),
      );
      expect(
        markers.where((TimeMarker marker) {
          return marker.attributes['brainstory.artifactStatus'] ==
              InteractiveArtifactDetectionNodeType.pendingStatus;
        }),
        isEmpty,
      );
    },
  );

  test(
    'marker edits stay global while interactive detection stays dataset-specific',
    () async {
      final CanvasLogic logic = CanvasLogic();
      final Dataset first = Dataset('dataset-1', label: 'First')
        ..timeSeries = TimeSeriesData(
          samples: List<double>.filled(64, 0.0),
          sampleRate: 100,
          channelLabels: const <String>['Cz'],
        );
      final Dataset second = Dataset('dataset-2', label: 'Second')
        ..timeSeries = TimeSeriesData(
          samples: List<double>.filled(64, 0.0),
          sampleRate: 100,
          channelLabels: const <String>['Cz'],
        );
      logic.datasets
        ..[first.id] = first
        ..[second.id] = second;
      logic.addNode(ImportNodeType());
      final NodeModel source = logic.nodes.single;
      source.datasetStates
        ..[first.id] = DatasetState.done
        ..[second.id] = DatasetState.done;

      await logic.persistViewerEdits(
        viewerNodeId: source.id,
        dataset: first,
        markerEdits: <Map<String, dynamic>>[
          <String, dynamic>{
            'datasetId': first.id,
            'label': 'task',
            'onsetMicros': 1000,
            'durationMicros': 0,
            'markerType': MarkerType.event,
          },
        ],
        interactiveArtifactParams: <String, dynamic>{
          'artifactExemplars': <Map<String, dynamic>>[
            const ArtifactExemplarData(
              id: 'blink-1',
              datasetId: 'dataset-1',
              label: 'blink',
              onsetMicros: 1000,
              durationMicros: 50000,
            ).toJson(),
          ],
          'artifactCandidates': <Map<String, dynamic>>[],
          'artifactTemplates': <Map<String, dynamic>>[],
        },
      );

      final NodeModel markerNode = logic.nodes.firstWhere(
        (NodeModel node) => node.type is AddRemoveMarkersNodeType,
      );
      final NodeModel detectionNode = logic.nodes.firstWhere(
        (NodeModel node) => node.type is InteractiveArtifactDetectionNodeType,
      );
      expect(markerNode.params['markerEditScope'], 'all');
      expect(detectionNode.params['selectedDatasetIds'], <String>[first.id]);
      expect(
        InteractiveArtifactDetectionNodeType.exemplarsForDataset(
          second.id,
          detectionNode.params,
        ),
        isEmpty,
      );
    },
  );

  test(
    'viewer marker recoding rules run across every parent dataset',
    () async {
      final CanvasLogic logic = CanvasLogic(runUiYieldsEnabled: false);
      final Dataset first = Dataset('dataset-1', label: 'First')
        ..timeSeries = TimeSeriesData(
          samples: const <double>[0, 1, 0],
          sampleRate: 100,
          channelLabels: const <String>['Cz'],
          markers: const <TimeMarker>[
            TimeMarker(onsetMicros: 0, label: 'cue'),
            TimeMarker(onsetMicros: 1000, label: 'correct'),
          ],
        );
      final Dataset second = Dataset('dataset-2', label: 'Second')
        ..timeSeries = TimeSeriesData(
          samples: const <double>[0, -1, 0],
          sampleRate: 100,
          channelLabels: const <String>['Cz'],
          markers: const <TimeMarker>[
            TimeMarker(onsetMicros: 0, label: 'cue'),
            TimeMarker(onsetMicros: 1000, label: 'incorrect'),
          ],
        );
      logic.datasets
        ..[first.id] = first
        ..[second.id] = second;
      logic.addNode(ImportNodeType());
      final NodeModel source = logic.nodes.single;
      source.params['selectedDatasetIds'] = <String>[first.id, second.id];
      source.datasetStates
        ..[first.id] = DatasetState.done
        ..[second.id] = DatasetState.done;

      final Map<String, dynamic> operations = <String, dynamic>{
        'renames': <String, dynamic>{},
        'deletedLabels': <String>[],
        'logicRules': <Map<String, dynamic>>[
          <String, dynamic>{
            'originLabel': 'cue',
            'timeLockLabels': <String>['cue'],
            'logicLabels': <String>['correct', 'incorrect'],
            'recodeLabels': <String, String>{
              'correct': 'correct response',
              'incorrect': 'incorrect response',
            },
            'matchMode': MarkerLogicMatchMode.firstSubsequent.name,
            'windowStartMs': 0.0,
            'windowEndMs': 1000.0,
            'keepOriginalMarkers': false,
          },
        ],
        'boundaryRules': <Map<String, dynamic>>[],
      };
      await logic.persistViewerEdits(
        viewerNodeId: source.id,
        dataset: first,
        markerEditOperations: operations,
        markerOriginalMarkers: first.timeSeries!.markers
            .map(
              (TimeMarker marker) => <String, dynamic>{
                'datasetId': first.id,
                ...marker.toJson(),
              },
            )
            .toList(growable: false),
      );
      final NodeModel edit = logic.nodes.firstWhere(
        (NodeModel node) => node.type is AddRemoveMarkersNodeType,
      );

      await logic.runThisStep(edit.id);

      expect(first.timeSeries!.markers.first.label, 'correct response');
      expect(second.timeSeries!.markers.first.label, 'incorrect response');
      expect(edit.datasetStates[first.id], DatasetState.done);
      expect(edit.datasetStates[second.id], DatasetState.done);

      await logic.persistViewerEdits(
        viewerNodeId: source.id,
        dataset: first,
        markerEditOperations: operations,
        markerOriginalMarkers: first.timeSeries!.markers
            .map(
              (TimeMarker marker) => <String, dynamic>{
                'datasetId': first.id,
                ...marker.toJson(),
              },
            )
            .toList(growable: false),
        saveToExistingNode: true,
      );
      expect(edit.datasetStates[first.id], DatasetState.stale);
      expect(edit.datasetStates[second.id], DatasetState.stale);
    },
  );

  test('viewer edits can update an existing child edit node', () async {
    final CanvasLogic logic = CanvasLogic();
    final Dataset dataset = Dataset('dataset-1', label: 'Example')
      ..timeSeries = TimeSeriesData(
        samples: const <double>[1, 2, 3],
        sampleRate: 100,
        channelLabels: const <String>['Cz'],
      );
    logic.datasets[dataset.id] = dataset;
    logic.addNode(ImportNodeType());
    logic.addNode(EditChannelsNodeType());
    final NodeModel source = logic.nodes[0];
    final NodeModel edit = logic.nodes[1];
    source.datasetStates[dataset.id] = DatasetState.done;
    logic.connections.add(<String, dynamic>{
      'fromNode': source.id,
      'fromPort': 0,
      'toNode': edit.id,
      'toPort': 0,
    });

    expect(
      logic.canSaveViewerEditsToExistingNode(
        viewerNodeId: source.id,
        dataset: dataset,
      ),
      isTrue,
    );
    final String message = await logic.persistViewerEdits(
      viewerNodeId: source.id,
      dataset: dataset,
      channelEditConfig: <String, dynamic>{
        'edits': <String, dynamic>{
          '0': <String, dynamic>{'rename': 'Cz edited'},
        },
      },
      saveToExistingNode: true,
    );

    expect(message, 'Updated Edit Channels.');
    expect(logic.nodes, hasLength(2));
    expect(
      EditChannelsNodeType.configForDataset(edit.params, dataset.id)['edits'],
      isNotEmpty,
    );
  });

  test(
    'editing an edit node uses parent data and can append to itself',
    () async {
      final CanvasLogic logic = CanvasLogic();
      final Dataset dataset = Dataset('dataset-1', label: 'Example')
        ..timeSeries = TimeSeriesData(
          samples: const <double>[1, 2, 3],
          sampleRate: 100,
          channelLabels: const <String>['Cz'],
        );
      logic.datasets[dataset.id] = dataset;
      logic.addNode(ImportNodeType());
      final NodeModel source = logic.nodes.single;
      source.datasetStates[dataset.id] = DatasetState.done;

      await logic.persistViewerEdits(
        viewerNodeId: source.id,
        dataset: dataset,
        markerEdits: <Map<String, dynamic>>[
          <String, dynamic>{
            'datasetId': dataset.id,
            'label': 'first',
            'onsetMicros': 1000,
            'durationMicros': 0,
            'markerType': MarkerType.event,
          },
        ],
      );
      final NodeModel edit = logic.nodes.firstWhere(
        (NodeModel node) => node.type is AddRemoveMarkersNodeType,
      );

      final List<VisualizationSourceRef> refs = logic
          .visualizationSourceRefsForNode(edit.id);
      expect(refs, hasLength(1));
      expect(refs.single.materializeFromNodeId, source.id);
      expect(
        logic.viewerEditExistingSaveLabel(edit.id),
        'Append changes to this node',
      );

      final String message = await logic.persistViewerEdits(
        viewerNodeId: edit.id,
        dataset: dataset,
        markerEdits: <Map<String, dynamic>>[
          <String, dynamic>{
            'datasetId': dataset.id,
            'label': 'first',
            'onsetMicros': 1000,
            'durationMicros': 0,
            'markerType': MarkerType.event,
          },
          <String, dynamic>{
            'datasetId': dataset.id,
            'label': 'second',
            'onsetMicros': 2000,
            'durationMicros': 0,
            'markerType': MarkerType.event,
          },
        ],
        saveToExistingNode: true,
      );

      expect(message, 'Updated Edit Markers.');
      expect(
        logic.nodes.where(
          (NodeModel node) => node.type is AddRemoveMarkersNodeType,
        ),
        hasLength(1),
      );
      expect(edit.params['markers'], hasLength(2));
    },
  );

  test('same-parent channel and marker edits combine when updated', () async {
    final CanvasLogic logic = CanvasLogic();
    final Dataset dataset = Dataset('dataset-1', label: 'Example')
      ..timeSeries = TimeSeriesData(
        samples: const <double>[1, 2, 3],
        sampleRate: 100,
        channelLabels: const <String>['Cz'],
      );
    logic.datasets[dataset.id] = dataset;
    logic.addNode(ImportNodeType());
    logic.addNode(EditChannelsNodeType());
    logic.addNode(AddRemoveMarkersNodeType());
    final NodeModel source = logic.nodes[0];
    final NodeModel channels = logic.nodes[1];
    final NodeModel markers = logic.nodes[2];
    source.datasetStates[dataset.id] = DatasetState.done;
    for (final NodeModel child in <NodeModel>[channels, markers]) {
      logic.connections.add(<String, dynamic>{
        'fromNode': source.id,
        'fromPort': 0,
        'toNode': child.id,
        'toPort': 0,
      });
    }

    await logic.persistViewerEdits(
      viewerNodeId: source.id,
      dataset: dataset,
      channelEditConfig: <String, dynamic>{
        'edits': <String, dynamic>{
          '0': <String, dynamic>{'rename': 'Cz edited'},
        },
      },
      markerEdits: <Map<String, dynamic>>[
        <String, dynamic>{
          'datasetId': dataset.id,
          'label': 'event',
          'onsetMicros': 1000,
          'durationMicros': 0,
          'markerType': MarkerType.event,
        },
      ],
      saveToExistingNode: true,
    );

    expect(
      logic.nodes.where(
        (NodeModel node) => node.type is EditChannelsAndMarkersNodeType,
      ),
      hasLength(1),
    );
    expect(
      logic.nodes.where(
        (NodeModel node) =>
            node.type is EditChannelsNodeType ||
            node.type is AddRemoveMarkersNodeType,
      ),
      isEmpty,
    );
  });

  test(
    'saving marker changes promotes a child channel edit to combined',
    () async {
      final CanvasLogic logic = CanvasLogic();
      final Dataset dataset = Dataset('dataset-1', label: 'Example')
        ..timeSeries = TimeSeriesData(
          samples: const <double>[1, 2, 3],
          sampleRate: 100,
          channelLabels: const <String>['Cz'],
        );
      logic.datasets[dataset.id] = dataset;
      logic.addNode(ImportNodeType());
      logic.addNode(EditChannelsNodeType());
      final NodeModel source = logic.nodes[0];
      final NodeModel edit = logic.nodes[1];
      source.datasetStates[dataset.id] = DatasetState.done;
      logic.connections.add(<String, dynamic>{
        'fromNode': source.id,
        'fromPort': 0,
        'toNode': edit.id,
        'toPort': 0,
      });

      await logic.persistViewerEdits(
        viewerNodeId: source.id,
        dataset: dataset,
        markerEdits: <Map<String, dynamic>>[
          <String, dynamic>{
            'datasetId': dataset.id,
            'label': 'event',
            'onsetMicros': 1000,
            'durationMicros': 0,
            'markerType': MarkerType.event,
          },
        ],
        saveToExistingNode: true,
      );

      expect(
        logic.nodes.singleWhere((NodeModel node) => node.id != source.id).type,
        isA<EditChannelsAndMarkersNodeType>(),
      );
    },
  );

  testWidgets('blink template summary shows waveform without a topomap', (
    WidgetTester tester,
  ) async {
    const ArtifactTemplateSummary template = ArtifactTemplateSummary(
      datasetId: 'dataset-1',
      label: 'blink',
      exemplarCount: 2,
      sampleCount: 3,
      durationMicros: 30000,
      previewSamples: <double>[0, 1, 0],
      previewChannels: <List<double>>[
        <double>[0, 1, 0],
        <double>[0, -1, 0],
        <double>[0, 0.5, 0],
      ],
      peakTopomapValues: <double>[1, -1, 0.5],
    );
    const Map<String, ChannelCoordinate> coordinates =
        <String, ChannelCoordinate>{
          'Fp1': ChannelCoordinate(label: 'Fp1', x: -0.5, y: 0.7, z: 0.5),
          'Fp2': ChannelCoordinate(label: 'Fp2', x: 0.5, y: 0.7, z: 0.5),
          'Cz': ChannelCoordinate(label: 'Cz', x: 0, y: 0, z: 1),
        };

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 700,
            child: ArtifactTemplatePreview(
              templates: <ArtifactTemplateSummary>[template],
              channelLabels: <String>['Fp1', 'Fp2', 'Cz'],
              channelCoordinates: coordinates,
              pixelsPerSecond: 100,
            ),
          ),
        ),
      ),
    );

    expect(find.text('Waveform'), findsOneWidget);
    expect(find.text('Topomap'), findsNothing);
    expect(find.byType(InterpolatedTopomap), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('interactive artifact review uses sortable candidate tables', (
    WidgetTester tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1600, 1000);
    addTearDown(tester.view.reset);
    final Dataset dataset = Dataset('artifact-review', label: 'Review')
      ..timeSeries = TimeSeriesData(
        channelSamples: <List<double>>[
          List<double>.generate(500, (int index) => math.sin(index / 10)),
          List<double>.generate(500, (int index) => math.cos(index / 12)),
          List<double>.generate(500, (int index) => math.sin(index / 8)),
        ],
        sampleRate: 100,
        channelLabels: const <String>['Fp1', 'Fp2', 'Cz'],
        channelCoordinates: const <String, ChannelCoordinate>{
          'Fp1': ChannelCoordinate(label: 'Fp1', x: -0.5, y: 0.7, z: 0.5),
          'Fp2': ChannelCoordinate(label: 'Fp2', x: 0.5, y: 0.7, z: 0.5),
          'Cz': ChannelCoordinate(label: 'Cz', x: 0, y: 0, z: 1),
        },
      );
    final Map<String, dynamic> params = <String, dynamic>{
      'interactiveArtifactDetection': true,
      'interaction_mode': 'edit',
      'artifactExemplars': <Map<String, dynamic>>[
        const ArtifactExemplarData(
          id: 'exemplar-1',
          datasetId: 'artifact-review',
          label: 'blink',
          onsetMicros: 1000000,
          durationMicros: 200000,
        ).toJson(),
      ],
      'artifactCandidates': <Map<String, dynamic>>[
        const ArtifactCandidateData(
          id: 'candidate-1',
          datasetId: 'artifact-review',
          label: 'blink',
          onsetMicros: 2000000,
          durationMicros: 200000,
          score: 0.94,
          status: InteractiveArtifactDetectionNodeType.pendingStatus,
        ).toJson(),
      ],
      'artifactTemplates': <Map<String, dynamic>>[
        const ArtifactTemplateSummary(
          datasetId: 'artifact-review',
          label: 'blink',
          exemplarCount: 1,
          sampleCount: 3,
          durationMicros: 200000,
          previewSamples: <double>[0, 1, 0],
          previewChannels: <List<double>>[
            <double>[0, 1, 0],
            <double>[0, -1, 0],
            <double>[0, 0.5, 0],
          ],
          peakTopomapValues: <double>[1, -1, 0.5],
        ).toJson(),
      ],
    };

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 1400,
            height: 900,
            child: RawSignalBrowser(dataset: dataset, params: params),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Candidates (1)'), findsOneWidget);
    expect(find.text('Exemplars (1)'), findsOneWidget);
    expect(find.text('Score >'), findsOneWidget);
    expect(find.text('Accept all'), findsOneWidget);
    expect(find.text('R'), findsWidgets);
    expect(find.text('A'), findsWidgets);
    expect(
      tester.getTopLeft(find.text('Candidates (1)')).dy,
      lessThan(tester.getTopLeft(find.text('Exemplars (1)')).dy),
    );
    expect(find.byType(InterpolatedTopomap), findsNWidgets(2));
    expect(find.text('blink template'), findsOneWidget);
    expect(find.text('Selected event: blink'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('interactive detection stores multiple files in one node', () async {
    final CanvasLogic logic = CanvasLogic();
    final Dataset first = Dataset('dataset-1', label: 'First')
      ..timeSeries = TimeSeriesData(
        samples: List<double>.filled(64, 0.0),
        sampleRate: 100,
        channelLabels: const <String>['Cz'],
      );
    final Dataset second = Dataset('dataset-2', label: 'Second')
      ..timeSeries = TimeSeriesData(
        samples: List<double>.filled(64, 0.0),
        sampleRate: 100,
        channelLabels: const <String>['Cz'],
      );
    logic.datasets[first.id] = first;
    logic.datasets[second.id] = second;
    logic.addNode(ImportNodeType());
    final NodeModel source = logic.nodes.single;
    source.datasetStates[first.id] = DatasetState.done;
    source.datasetStates[second.id] = DatasetState.done;

    Map<String, dynamic> paramsFor(Dataset dataset, String exemplarId) =>
        <String, dynamic>{
          'artifactExemplars': <Map<String, dynamic>>[
            ArtifactExemplarData(
              id: exemplarId,
              datasetId: dataset.id,
              label: 'blink',
              onsetMicros: 1000000,
              durationMicros: 50000,
            ).toJson(),
          ],
          'artifactCandidates': <Map<String, dynamic>>[],
          'artifactTemplates': <Map<String, dynamic>>[],
        };

    await logic.persistViewerEdits(
      viewerNodeId: source.id,
      dataset: first,
      interactiveArtifactParams: paramsFor(first, 'first-blink'),
    );
    final NodeModel detectionNode = logic.nodes.firstWhere(
      (NodeModel node) => node.type is InteractiveArtifactDetectionNodeType,
    );
    final String updateMessage = await logic.persistViewerEdits(
      viewerNodeId: detectionNode.id,
      dataset: second,
      interactiveArtifactParams: paramsFor(second, 'second-blink'),
      saveToExistingNode: true,
    );

    expect(updateMessage, 'Updated Interactive Artifact Detection.');
    expect(
      logic.nodes.where(
        (NodeModel node) => node.type is InteractiveArtifactDetectionNodeType,
      ),
      hasLength(1),
    );
    expect(
      InteractiveArtifactDetectionNodeType.exemplarsForDataset(
        first.id,
        detectionNode.params,
      ),
      hasLength(1),
    );
    expect(
      InteractiveArtifactDetectionNodeType.exemplarsForDataset(
        second.id,
        detectionNode.params,
      ),
      hasLength(1),
    );
    await detectionNode.type.run(second, detectionNode.params);
    expect(
      second.timeSeries!.markers.map((TimeMarker marker) => marker.label),
      contains('blink'),
    );
  });

  test(
    'persistViewerEdits creates one combined channel and marker edit node',
    () async {
      final CanvasLogic logic = CanvasLogic();
      final Dataset dataset = Dataset('dataset-1', label: 'Example');
      dataset.timeSeries = TimeSeriesData(
        channelSamples: const <List<double>>[
          <double>[1, 2, 3],
          <double>[4, 5, 6],
        ],
        sampleRate: 1000,
        channelLabels: const <String>['Fz', 'Cz'],
      );
      logic.datasets['dataset-1'] = dataset;
      logic.addNode(ImportNodeType());
      final NodeModel sourceNode = logic.nodes.single;
      sourceNode.datasetStates[dataset.id] = DatasetState.done;

      final String message = await logic.persistViewerEdits(
        viewerNodeId: sourceNode.id,
        dataset: dataset,
        markerEdits: <Map<String, dynamic>>[
          <String, dynamic>{
            'datasetId': dataset.id,
            'label': 'blink',
            'onsetMicros': 1000,
            'durationMicros': 500,
            'markerType': MarkerType.artifact,
          },
        ],
        channelEditConfig: <String, dynamic>{
          'edits': <String, dynamic>{
            '1': <String, dynamic>{
              'rename': '',
              'remove': true,
              'removeMode': 'delete',
            },
          },
          'newChannels': <Map<String, dynamic>>[],
          'visibleChannelIndices': <int>[1],
        },
      );

      expect(message, 'Created Edit Channels and Markers.');
      expect(dataset.timeSeries!.channelLabels, <String>['Fz', 'Cz']);

      final NodeModel editNode = logic.nodes.firstWhere(
        (NodeModel node) => node.type is EditChannelsAndMarkersNodeType,
      );
      expect(logic.nodeGroups, isEmpty);

      expect(
        logic.connections.any(
          (Map<String, dynamic> connection) =>
              connection['fromNode'] == sourceNode.id &&
              connection['toNode'] == editNode.id,
        ),
        isTrue,
      );

      final Map<String, dynamic> saved = logic.exportProjectJson();
      final CanvasLogic restored = CanvasLogic()..importProjectJson(saved);
      expect(restored.nodeGroups, isEmpty);
      expect(
        restored.nodes.where(
          (NodeModel node) => node.type is EditChannelsAndMarkersNodeType,
        ),
        hasLength(1),
      );
      final Dataset materialized = Dataset(dataset.id, label: 'Materialized')
        ..timeSeries = TimeSeriesData.fromJson(dataset.timeSeries!.toJson());
      await editNode.type.run(materialized, editNode.params);

      expect(materialized.timeSeries!.channelLabels, <String>['Fz']);
      expect(materialized.timeSeries!.markers, hasLength(1));
      expect(materialized.timeSeries!.markers.first.label, 'blink');
    },
  );

  test(
    'persistViewerEdits rewires a visualization node through the spawned edit node',
    () async {
      final CanvasLogic logic = CanvasLogic();
      final Dataset dataset = Dataset('dataset-1', label: 'Example');
      dataset.timeSeries = TimeSeriesData(
        samples: <double>[0, 1, 0, -1],
        sampleRate: 1000,
        channelLabels: const <String>['Cz'],
      );
      logic.datasets['dataset-1'] = dataset;
      logic.addNode(ImportNodeType());
      logic.addNode(VisualizationNodeType());
      final NodeModel importNode = logic.nodes[0];
      final NodeModel visualizationNode = logic.nodes[1];
      importNode.datasetStates[dataset.id] = DatasetState.done;
      logic.connections.add(<String, dynamic>{
        'fromNode': importNode.id,
        'fromPort': 0,
        'toNode': visualizationNode.id,
        'toPort': 0,
      });

      final VisualizationSourceRef sourceRef = logic
          .visualizationSourceRefsForNode(visualizationNode.id)
          .single;
      final Dataset view = await logic.materializedDatasetViewForSourceRef(
        sourceRef,
      );

      final String message = await logic.persistViewerEdits(
        viewerNodeId: visualizationNode.id,
        dataset: view,
        markerEdits: <Map<String, dynamic>>[
          <String, dynamic>{
            'datasetId': dataset.id,
            'label': 'blink',
            'onsetMicros': 1000,
            'durationMicros': 500,
            'markerType': MarkerType.artifact,
          },
        ],
      );

      final NodeModel editNode = logic.nodes.firstWhere(
        (NodeModel node) => node.type is AddRemoveMarkersNodeType,
      );
      expect(message, 'Created Edit Markers.');
      expect(logic.selectedNodeId, visualizationNode.id);
      expect(
        logic.connections.any(
          (Map<String, dynamic> connection) =>
              connection['fromNode'] == importNode.id &&
              connection['toNode'] == editNode.id,
        ),
        isTrue,
      );
      expect(
        logic.connections.any(
          (Map<String, dynamic> connection) =>
              connection['fromNode'] == editNode.id &&
              connection['toNode'] == visualizationNode.id,
        ),
        isTrue,
      );
      expect(
        logic.connections.any(
          (Map<String, dynamic> connection) =>
              connection['fromNode'] == importNode.id &&
              connection['toNode'] == visualizationNode.id,
        ),
        isFalse,
      );

      final VisualizationSourceRef rewiredSource = logic
          .visualizationSourceRefsForNode(visualizationNode.id)
          .single;

      expect(rewiredSource.materializeFromNodeId, editNode.id);
      expect(
        AddRemoveMarkersNodeType.markersForDataset(
          dataset.id,
          editNode.params['markers'] as List<dynamic>,
        ).map((TimeMarker marker) => marker.label),
        <String>['blink'],
      );
    },
  );

  test(
    'channel coordinates parse millimeter table and match decorated labels',
    () {
      const String csv = '''
channel,x,y,z
Fpz,-0.11,112.43,41.36
Fp1,30.7,107.17,41.45
Fp2,-30.7,107.13,41.35
Cz,0.32,3.4,147.92
''';
      final Map<String, ChannelCoordinate> coordinates =
          ChannelCoordinatesNodeType.parseChannelCoordinateCsv(csv);

      final ChannelCoordinate? fpz =
          ChannelCoordinatesNodeType.coordinateForChannelLabel(
            coordinates,
            'Fpz - AVG',
          );
      final ChannelCoordinate? cz =
          ChannelCoordinatesNodeType.coordinateForChannelLabel(
            coordinates,
            'Cz_ref',
          );

      expect(fpz, isNotNull);
      expect(fpz!.label, 'Fpz');
      expect(fpz.y, 112.43);
      expect(fpz.units, 'mm');
      expect(coordinates['fp1']!.x, -30.7);
      expect(coordinates['fp2']!.x, 30.7);
      expect(cz, isNotNull);
      expect(cz!.z, 147.92);
    },
  );

  test(
    'channel coordinates node assigns standard coordinates from asset',
    () async {
      final Dataset dataset = Dataset('coords', label: 'Coords');
      dataset.timeSeries = TimeSeriesData(
        channelSamples: const <List<double>>[
          <double>[1, 2, 3],
          <double>[4, 5, 6],
          <double>[7, 8, 9],
          <double>[10, 11, 12],
        ],
        sampleRate: 1000,
        channelLabels: const <String>[
          'Fpz - AVG',
          'Fp1',
          'Fp2',
          'NotAnElectrode',
        ],
      );

      await ChannelCoordinatesNodeType().run(dataset, <String, dynamic>{
        'mode': 'standard',
      });

      final Map<String, ChannelCoordinate> coordinates =
          dataset.timeSeries!.channelCoordinates;
      expect(coordinates.keys, contains('Fpz - AVG'));
      expect(coordinates['Fpz - AVG']!.label, 'Fpz - AVG');
      expect(coordinates['Fpz - AVG']!.units, 'mm');
      expect(coordinates['Fp1']!.x, lessThan(0));
      expect(coordinates['Fp2']!.x, greaterThan(0));
      expect(coordinates.keys, isNot(contains('NotAnElectrode')));
      expect(
        dataset.ram['channelCoordinates.params'],
        isA<Map<String, dynamic>>(),
      );
    },
  );

  test('coordinate provenance is created and passed through filters', () async {
    final CanvasLogic logic = CanvasLogic();
    final Dataset dataset = Dataset('coords-lineage', label: 'Coords lineage')
      ..timeSeries = TimeSeriesData(
        channelSamples: const <List<double>>[
          <double>[0, 1, 0, -1, 0, 1, 0, -1],
          <double>[1, 0, -1, 0, 1, 0, -1, 0],
        ],
        sampleRate: 100,
        channelLabels: const <String>['Fp1', 'Fp2'],
      );
    logic.datasets[dataset.id] = dataset;
    logic.addNode(ImportNodeType());
    logic.addNode(ChannelCoordinatesNodeType());
    logic.addNode(BandpassNodeType());
    final NodeModel importNode = logic.nodes[0];
    final NodeModel coordinatesNode = logic.nodes[1];
    final NodeModel filterNode = logic.nodes[2];
    logic.connections.addAll(<Map<String, dynamic>>[
      <String, dynamic>{
        'fromNode': importNode.id,
        'fromPort': 0,
        'toNode': coordinatesNode.id,
        'toPort': 0,
      },
      <String, dynamic>{
        'fromNode': coordinatesNode.id,
        'fromPort': 0,
        'toNode': filterNode.id,
        'toPort': 0,
      },
    ]);
    importNode.datasetStates[dataset.id] = DatasetState.done;
    coordinatesNode.datasetStates[dataset.id] = DatasetState.ready;
    filterNode.datasetStates[dataset.id] = DatasetState.ready;

    await logic.runThisStep(
      coordinatesNode.id,
      datasetIds: <String>{dataset.id},
    );
    final ArtifactIdentity coordinateIdentity = dataset.artifactIdentityFor(
      BrainStoryArtifactKind.channelCoordinates,
    )!;
    expect(coordinateIdentity.producerNodeId, coordinatesNode.id);

    await logic.runThisStep(filterNode.id, datasetIds: <String>{dataset.id});
    final Dataset downstream = await logic.materializedDatasetViewForNode(
      filterNode.id,
      dataset,
    );
    expect(
      downstream
          .artifactIdentityFor(BrainStoryArtifactKind.channelCoordinates)
          ?.producerNodeId,
      coordinatesNode.id,
    );
    expect(downstream.timeSeries!.channelCoordinates, contains('Fp1'));
  });

  test('parseSignalText infers sample rate from a time column', () {
    const String contents = '''
time,value
0,0.10
10,0.20
20,0.15
30,0.18
''';

    final ParsedSignalData parsed = parseSignalText(
      contents,
      fallbackSampleRate: 128.0,
      sourceDescription: 'inline.csv',
    );

    expect(parsed.samples.length, 4);
    expect(parsed.sampleRate, closeTo(100.0, 0.01));
    expect(parsed.channelLabels, <String>['value']);
    expect(parsed.samples[1], closeTo(0.20, 0.0001));
  });

  test('parseSignalText parses multiple channels from a time series table', () {
    const String contents = '''
time,Fz,Cz
0,1.0,10.0
10,2.0,20.0
20,3.0,30.0
''';

    final ParsedSignalData parsed = parseSignalText(
      contents,
      fallbackSampleRate: 128.0,
      sourceDescription: 'multichannel.csv',
    );

    expect(parsed.channelSamples.length, 2);
    expect(parsed.channelLabels, <String>['Fz', 'Cz']);
    expect(parsed.channelSamples[1], <double>[10.0, 20.0, 30.0]);
  });

  test('resampleSignal updates the sample rate and output length', () {
    final List<double> input = List<double>.generate(
      200,
      (int i) => math.sin(2 * math.pi * 8 * (i / 200.0)),
    );

    final List<double> output = resampleSignal(
      input,
      sourceSampleRate: 200.0,
      targetSampleRate: 100.0,
      method: 'cubic_spline',
    );

    expect(output.length, 100);
    expect(output.first, closeTo(input.first, 0.05));
    expect(output[25], closeTo(0.0, 0.25));
  });

  test('resampleSignal suppresses frequencies above the target Nyquist', () {
    const double sourceRate = 1000.0;
    const double targetRate = 200.0;
    final List<double> input = List<double>.generate(5000, (int index) {
      final double time = index / sourceRate;
      return math.sin(2 * math.pi * 40 * time) +
          math.sin(2 * math.pi * 180 * time);
    });

    final List<double> output = resampleSignal(
      input,
      sourceSampleRate: sourceRate,
      targetSampleRate: targetRate,
      method: 'linear',
    );

    double amplitudeAt(double frequency) {
      double real = 0;
      double imaginary = 0;
      for (int index = 0; index < output.length; index++) {
        final double angle = 2 * math.pi * frequency * index / targetRate;
        real += output[index] * math.cos(angle);
        imaginary -= output[index] * math.sin(angle);
      }
      return 2 * math.sqrt(real * real + imaginary * imaginary) / output.length;
    }

    final double retainedAmplitude = amplitudeAt(40);
    final double aliasedAmplitude = amplitudeAt(20);
    expect(retainedAmplitude, greaterThan(0.9));
    expect(aliasedAmplitude, lessThan(0.02));
  });

  test(
    'suppressSpikes replaces isolated outliers with neighborhood median',
    () {
      final List<double> cleaned = suppressSpikes(<double>[
        0,
        0,
        0,
        25,
        0,
        0,
        0,
      ]);

      expect(cleaned[3], closeTo(0.0, 0.001));
    },
  );

  test('parseSignalText falls back to the provided sample rate', () {
    const String contents = '''
1.2
0.8
0.4
-0.1
''';

    final ParsedSignalData parsed = parseSignalText(
      contents,
      fallbackSampleRate: 256.0,
      sourceDescription: 'single-column.txt',
    );

    expect(parsed.samples, <double>[1.2, 0.8, 0.4, -0.1]);
    expect(parsed.sampleRate, 256.0);
  });

  test('applyBandpassFilter changes the signal while preserving length', () {
    final List<double> input = List<double>.generate(
      512,
      (int i) => (i.isEven ? 1.0 : -1.0) + (i / 512.0),
    );

    final List<double> output = applyBandpassFilter(
      input,
      sampleRate: 256.0,
      lowCutHz: 1.0,
      highCutHz: 40.0,
      steepness: 0.8,
      notchHz: 60.0,
    );

    expect(output.length, input.length);
    expect(output.first, isNot(closeTo(input.first, 0.0001)));
  });

  test('segmentation time axes use 50 ms ticks within each segment', () {
    expect(
      segmentationTimeAxisInterval(
        stitchedSegments: false,
        visibleWindowMs: 1000,
      ),
      50,
    );
    expect(
      segmentationTimeAxisInterval(
        stitchedSegments: true,
        visibleWindowMs: 1000,
      ),
      greaterThan(50),
    );
  });

  test('segmentation trace tooltips use channel labels', () {
    expect(segmentationTraceTooltipLabel(<String>['Fp1', 'Cz'], 1), 'Cz');
    expect(segmentationTraceTooltipLabel(const <String>[], 1), 'Channel 2');
  });

  test('segmentation separates conditions independently of channel mode', () {
    expect(segmentationConditionsAreOverlaid('natural'), isFalse);
    expect(segmentationConditionsAreOverlaid('butterfly'), isTrue);
  });

  test('segmentation display options preserve their collapsed state', () {
    expect(segmentationDisplayOptionsCollapsed(<String, dynamic>{}), isFalse);
    expect(
      segmentationDisplayOptionsCollapsed(<String, dynamic>{
        'segmented_options_collapsed': true,
      }),
      isTrue,
    );
  });

  test('applyBandpassFilter notch attenuates the requested frequency', () {
    const double sampleRate = 256.0;
    const double targetFrequency = 60.0;
    final List<double> input = List<double>.generate(2048, (int i) {
      final double t = i / sampleRate;
      return math.sin(2 * math.pi * targetFrequency * t) +
          (0.25 * math.sin(2 * math.pi * 10.0 * t));
    });

    final List<double> withoutNotch = applyBandpassFilter(
      input,
      sampleRate: sampleRate,
      lowCutHz: 1.0,
      highCutHz: 100.0,
      steepness: 0.8,
    );
    final List<double> withNotch = applyBandpassFilter(
      input,
      sampleRate: sampleRate,
      lowCutHz: 1.0,
      highCutHz: 100.0,
      steepness: 0.8,
      notchHz: targetFrequency,
    );

    final double powerWithoutNotch = _singleFrequencyPower(
      withoutNotch,
      sampleRate,
      targetFrequency,
    );
    final double powerWithNotch = _singleFrequencyPower(
      withNotch,
      sampleRate,
      targetFrequency,
    );

    expect(powerWithNotch, lessThan(powerWithoutNotch * 0.2));
  });

  test('computeSpectrum identifies the dominant frequency of a sine wave', () {
    const double sampleRate = 256.0;
    const double targetFrequency = 12.0;
    final List<double> samples = List<double>.generate(256, (int i) {
      final double t = i / sampleRate;
      return math.sin(2 * math.pi * targetFrequency * t);
    });

    final SpectrumResult spectrum = computeSpectrum(
      samples,
      sampleRate: sampleRate,
      fLow: 1.0,
      fHigh: 40.0,
      averageSegments: true,
    );

    final int peakIndex = spectrum.power.indexWhere(
      (double value) => value == spectrum.power.reduce(math.max),
    );
    expect(spectrum.freqs[peakIndex], closeTo(targetFrequency, 1.5));
  });

  test('PSD butterfly trace shades preserve condition hue', () {
    const Color frequent = Color(0xFFFFD23F);
    const Color rare = Color(0xFF2F80ED);
    final List<Color> frequentTraces = List<Color>.generate(
      6,
      (int index) => psdConditionTraceColor(frequent, index),
    );
    final List<Color> rareTraces = List<Color>.generate(
      6,
      (int index) => psdConditionTraceColor(rare, index),
    );
    final double frequentHue = HSLColor.fromColor(frequent).hue;
    final double rareHue = HSLColor.fromColor(rare).hue;

    for (final Color color in frequentTraces) {
      expect(HSLColor.fromColor(color).hue, closeTo(frequentHue, 0.5));
    }
    for (final Color color in rareTraces) {
      expect(HSLColor.fromColor(color).hue, closeTo(rareHue, 0.5));
    }
    expect((frequentHue - rareHue).abs(), greaterThan(20));
    expect(frequentTraces.toSet().length, greaterThan(1));
  });

  test('PSD node retains spectra for every channel', () async {
    final Dataset dataset = Dataset('psd-multichannel', label: 'Multi');
    dataset.segmentedTimeSeries = SegmentedTimeSeriesData(
      sampleRate: 256.0,
      channelLabels: const <String>['Fz', 'Cz'],
      source: 'segmented',
      segments: <SignalSegmentData>[
        SignalSegmentData(
          channelSamples: <List<double>>[
            List<double>.generate(256, (int i) {
              final double t = i / 256.0;
              return math.sin(2 * math.pi * 10 * t);
            }),
            List<double>.filled(256, 0.0),
          ],
          startSeconds: 0,
          stopSeconds: 1,
          label: 'A',
        ),
      ],
    );

    await PSDNodeType().run(dataset, <String, dynamic>{
      'fLow': 1.0,
      'fHigh': 40.0,
      'outputMode': 'averaged',
    });

    expect(dataset.spectrum, isNotNull);
    expect(dataset.spectrum!.frequencies, isNotEmpty);
    expect(dataset.spectrum!.power, isNotEmpty);
    expect(dataset.spectrum!.channelLabels, <String>['Fz', 'Cz']);
    expect(dataset.spectrum!.channelPowers, hasLength(2));
    expect(dataset.spectrum!.channelSegmentPowers, hasLength(2));
    expect(
      dataset.spectrum!.power,
      same(dataset.spectrum!.channelPowers.first),
    );
    expect(
      dataset.spectrum!.segmentPowers,
      same(dataset.spectrum!.channelSegmentPowers.first),
    );
    expect(dataset.spectrum!.segments, hasLength(1));
    expect(dataset.spectrum!.segments.single.label, 'A');
    expect(dataset.spectrum!.segments.single.startSeconds, 0.0);
    expect(dataset.spectrum!.segments.single.stopSeconds, 1.0);
    final FrequencySpectrumData restored = FrequencySpectrumData.fromJson(
      dataset.spectrum!.toJson(),
    );
    expect(restored.segments.single.label, 'A');
    expect(
      dataset.spectrum!.channelPowers.first.reduce(math.max),
      greaterThan(dataset.spectrum!.channelPowers.last.reduce(math.max)),
    );
  });

  test('GED enhances a segmented time-domain contrast in Rust', () async {
    const int sampleCount = 256;
    final List<double> enhanced = List<double>.generate(
      sampleCount,
      (int index) => math.sin(index * 0.11) * 4.0,
      growable: false,
    );
    final List<double> baseline = List<double>.generate(
      sampleCount,
      (int index) => math.sin(index * 0.11),
      growable: false,
    );
    final List<double> comparison = List<double>.generate(
      sampleCount,
      (int index) => math.sin(index * 0.17),
      growable: false,
    );
    final TimeMarker marker = TimeMarker(label: 'event', onsetMicros: 1000);
    final Factor factor = Factor(
      name: 'condition',
      levels: const <FactorLevel>[
        FactorLevel(name: 'target', markerKeys: <String>{'event|target'}),
      ],
    );
    final Dataset dataset = Dataset('ged', label: 'GED')
      ..timeSeries = TimeSeriesData(
        channelSamples: <List<double>>[
          <double>[...enhanced, ...baseline],
          <double>[...comparison, ...comparison],
        ],
        sampleRate: 256,
        channelLabels: const <String>['Fz', 'Pz'],
        markers: <TimeMarker>[marker],
        factors: <Factor>[factor],
        source: 'contrast.edf',
      )
      ..segmentedTimeSeries = SegmentedTimeSeriesData(
        sampleRate: 256,
        channelLabels: const <String>['Fz', 'Pz'],
        source: 'segments',
        segments: <SignalSegmentData>[
          SignalSegmentData(
            channelSamples: <List<double>>[enhanced, comparison],
            startSeconds: 0,
            stopSeconds: 1,
            label: 'target',
          ),
          SignalSegmentData(
            channelSamples: <List<double>>[baseline, comparison],
            startSeconds: 1,
            stopSeconds: 2,
            label: 'control',
          ),
          const SignalSegmentData(
            startSeconds: 0,
            stopSeconds: 0.125,
            label: 'inspection',
            sourceStartSample: 0,
            sourceStopSampleExclusive: 32,
          ),
        ],
      );

    dataset.segmentedTimeSeries = dataset.segmentedTimeSeries!.copyWith(
      sourceTimeSeries: dataset.timeSeries,
    );
    final TimeSeriesData originalSeries = dataset.timeSeries!;
    final SegmentedTimeSeriesData originalSegments =
        dataset.segmentedTimeSeries!;
    await EigenvalueDecompositionNodeType().run(dataset, <String, dynamic>{
      'signalConditions': <String>['target'],
      'referenceConditions': <String>['control'],
      'componentCount': 2,
      'regularization': 0.01,
    });

    expect(dataset.timeSeries!.channelLabels, <String>['GED 1', 'GED 2']);
    expect(dataset.timeSeries!.markers.single.label, marker.label);
    expect(dataset.timeSeries!.factors.single.name, factor.name);
    final SegmentedTimeSeriesData transformedSegments =
        dataset.segmentedTimeSeries!;
    expect(transformedSegments.channelLabels, <String>['GED 1', 'GED 2']);
    expect(transformedSegments.segments, hasLength(3));
    expect(transformedSegments.segments.first.channelSamples, hasLength(2));
    expect(
      transformedSegments.segments.first.channelSamples.first,
      hasLength(sampleCount),
    );
    expect(transformedSegments.sourceTimeSeries, same(dataset.timeSeries));
    expect(transformedSegments.segments.last.isSourceWindow, isTrue);
    expect(
      transformedSegments.channelSamplesForSegment(
        transformedSegments.segments.last,
      ),
      everyElement(hasLength(32)),
    );
    expect(
      EigenvalueDecompositionNodeType().outputs,
      contains(
        isA<PortSpec>().having(
          (PortSpec port) => port.name,
          'name',
          'segments',
        ),
      ),
    );
    final MatrixTransformationData transform = dataset.matrixTransformation!;
    expect(transform.matrix, hasLength(2));
    expect(transform.generalizedEigenvalues, hasLength(2));
    expect(
      transform.generalizedEigenvalues.first,
      greaterThan(transform.generalizedEigenvalues.last),
    );
    expect(transform.componentMaps, hasLength(2));
    expect(
      transform.matrix.first[0].abs(),
      greaterThan(transform.matrix.first[1].abs()),
    );
    final MatrixTransformationData restored = MatrixTransformationData.fromJson(
      transform.toJson(),
    );
    expect(restored.generalizedEigenvalues, transform.generalizedEigenvalues);
    expect(restored.componentMaps, transform.componentMaps);

    final TimeSeriesData alternateSource = originalSeries.copyWith(
      channelSamples: originalSeries.channels
          .map((row) => row.map((value) => value * 2).toList())
          .toList(),
    );
    final Dataset alternate = Dataset('alternate')
      ..timeSeries = originalSeries
      ..segmentedTimeSeries = originalSegments.copyWith(
        sourceTimeSeries: alternateSource,
      );
    final params = <String, dynamic>{
      'signalConditions': <String>['target'],
      'referenceConditions': <String>['control'],
      'componentCount': 2,
      'regularization': 0.01,
    };
    await EigenvalueDecompositionNodeType().run(alternate, params);
    final inspection = alternate.segmentedTimeSeries!.segments.last;
    expect(inspection.isSourceWindow, isFalse);
    for (int i = 0; i < 32; i++) {
      expect(
        inspection.channelSamples.first[i],
        closeTo(alternate.timeSeries!.channels.first[i] * 2, 1e-9),
      );
    }

    final invalidSegments = originalSegments.copyWith(
      segments: [
        ...originalSegments.segments,
        const SignalSegmentData(
          channelSamples: [
            [1.0],
          ],
          startSeconds: 0,
          stopSeconds: 1,
          label: 'invalid',
        ),
      ],
    );
    final Dataset invalid = Dataset('invalid')
      ..timeSeries = originalSeries
      ..segmentedTimeSeries = invalidSegments;
    await expectLater(
      EigenvalueDecompositionNodeType().run(invalid, params),
      throwsArgumentError,
    );
    expect(invalid.timeSeries, same(originalSeries));
    expect(invalid.segmentedTimeSeries, same(invalidSegments));
  });

  test('Resample node reports execution chunks by channel', () async {
    final Dataset dataset = Dataset('chunked-resample', label: 'Chunked');
    dataset.timeSeries = TimeSeriesData(
      channelSamples: const <List<double>>[
        <double>[0, 1, 0, -1],
        <double>[1, 0, -1, 0],
      ],
      sampleRate: 4.0,
      channelLabels: const <String>['Cz', 'Pz'],
    );
    int progressCount = 0;
    int yieldCount = 0;

    await ResampleNodeType().runChunked(
      dataset,
      <String, dynamic>{
        'newSampleRate': 8.0,
        'method': 'linear',
        'omitSpikes': false,
      },
      NodeExecutionContext(
        setProgress: (String detail) async {
          progressCount++;
        },
        yieldIfNeeded: () async {
          yieldCount++;
        },
      ),
    );

    expect(progressCount, 2);
    expect(yieldCount, 2);
    expect(dataset.timeSeries!.channels, hasLength(2));
    expect(dataset.timeSeries!.sampleRate, 8.0);
  });

  test('Resample node preserves signal metadata', () async {
    final Dataset dataset = Dataset('resample-metadata', label: 'Metadata');
    const Map<String, ChannelCoordinate> coordinates =
        <String, ChannelCoordinate>{
          'Cz': ChannelCoordinate(label: 'Cz', x: 0, y: 0, z: 1),
          'Pz': ChannelCoordinate(label: 'Pz', x: 0, y: -0.5, z: 0.8),
        };
    const List<Factor> factors = <Factor>[
      Factor(
        name: 'Condition',
        levels: <FactorLevel>[
          FactorLevel(name: 'Target', markerKeys: <String>{'event|target'}),
        ],
      ),
    ];
    final ImpedanceData impedance = ImpedanceData(
      channelLabels: const <String>['Cz', 'Pz'],
      measurementTimesMicros: const <int>[0],
      ohmsByChannel: const <List<double?>>[
        <double?>[5000],
        <double?>[6000],
      ],
    );
    dataset.timeSeries = TimeSeriesData(
      channelSamples: const <List<double>>[
        <double>[0, 1, 0, -1],
        <double>[1, 0, -1, 0],
      ],
      sampleRate: 4,
      channelLabels: const <String>['Cz', 'Pz'],
      channelCoordinates: coordinates,
      impedanceData: impedance,
      markers: const <TimeMarker>[
        TimeMarker(onsetMicros: 250000, label: 'target'),
      ],
      factors: factors,
      source: 'metadata.edf',
    );

    await ResampleNodeType().run(dataset, <String, dynamic>{
      'newSampleRate': 8.0,
      'method': 'linear',
      'omitSpikes': false,
    });

    final TimeSeriesData output = dataset.timeSeries!;
    expect(output.channelCoordinates, coordinates);
    expect(output.factors, factors);
    expect(output.impedanceData, same(impedance));
    expect(output.markers.single.onsetMicros, 250000);
    expect(output.source, 'metadata.edf');
    expect(output.sampleRate, 8.0);
  });

  test('PSD node can compute from segmented time series', () async {
    final Dataset dataset = Dataset('psd-segments', label: 'Segments');
    final List<double> samples = List<double>.generate(512, (int i) {
      final double t = i / 256.0;
      return math.sin(2 * math.pi * 12 * t);
    });
    dataset.segmentedTimeSeries = SegmentedTimeSeriesData(
      sampleRate: 256.0,
      channelLabels: const <String>['Cz'],
      source: 'segmented',
      segments: <SignalSegmentData>[
        SignalSegmentData(
          channelSamples: <List<double>>[samples.sublist(0, 256)],
          startSeconds: 0,
          stopSeconds: 1,
          label: 'A',
        ),
        SignalSegmentData(
          channelSamples: <List<double>>[samples.sublist(256, 512)],
          startSeconds: 1,
          stopSeconds: 2,
          label: 'A',
        ),
      ],
    );

    await PSDNodeType().run(dataset, <String, dynamic>{
      'fLow': 1.0,
      'fHigh': 40.0,
      'outputMode': 'averaged',
    });

    expect(dataset.spectrum, isNotNull);
    expect(dataset.spectrum!.frequencies, isNotEmpty);
    final int peakIndex = dataset.spectrum!.power.indexWhere(
      (double value) => value == dataset.spectrum!.power.reduce(math.max),
    );
    expect(dataset.spectrum!.frequencies[peakIndex], closeTo(12.0, 1.5));
    expect(dataset.spectrum!.segmentCount, greaterThanOrEqualTo(2));
  });

  test(
    'running PSD expands visible marker and segmentation dependencies',
    () async {
      final CanvasLogic logic = CanvasLogic();
      final Dataset dataset = Dataset('dataset-1', label: 'Example');
      dataset.timeSeries = TimeSeriesData(
        samples: List<double>.filled(256, 0.0),
        sampleRate: 256,
        channelLabels: const <String>['Cz'],
      );
      logic.datasets[dataset.id] = dataset;
      logic.addNode(ImportNodeType());
      logic.addNode(PSDNodeType());
      final NodeModel importNode = logic.nodes[0];
      final NodeModel psdNode = logic.nodes[1];
      importNode.datasetStates[dataset.id] = DatasetState.done;
      psdNode.params.remove('windowOverlapPercent');
      logic.connections.add(<String, dynamic>{
        'fromNode': importNode.id,
        'fromPort': 0,
        'toNode': psdNode.id,
        'toPort': 0,
      });

      await logic.runFromStart(psdNode.id, datasetIds: <String>{dataset.id});

      final NodeModel markerNode = logic.nodes.firstWhere(
        (NodeModel node) =>
            node.type is AddRemoveMarkersNodeType &&
            node.params['generatedMarkerLabel'] == 'FFT Window',
      );
      final NodeModel segmentationNode = logic.nodes.firstWhere(
        (NodeModel node) => node.type is SegmentationNodeType,
      );
      expect(
        segmentationNode.params['equalWindowOverlapPercent'],
        PSDNodeType.defaultWindowOverlapPercent,
      );
      expect(
        markerNode.params['windowOverlapPercent'],
        PSDNodeType.defaultWindowOverlapPercent,
      );
      expect(
        logic.connections.any(
          (Map<String, dynamic> connection) =>
              connection['fromNode'] == importNode.id &&
              connection['toNode'] == markerNode.id,
        ),
        isTrue,
      );
      expect(
        logic.connections.any(
          (Map<String, dynamic> connection) =>
              connection['fromNode'] == markerNode.id &&
              connection['toNode'] == segmentationNode.id,
        ),
        isTrue,
      );
      expect(
        logic.connections.any(
          (Map<String, dynamic> connection) =>
              connection['fromNode'] == segmentationNode.id &&
              connection['toNode'] == psdNode.id,
        ),
        isTrue,
      );
      expect(logic.nodeGroups, hasLength(1));
      expect(logic.nodeGroups.single.label, 'PSD setup');
      expect(logic.nodeGroups.single.nodeIds, <String>{
        psdNode.id,
        markerNode.id,
        segmentationNode.id,
      });
      expect(
        logic.nodes.where((NodeModel node) => node.type is PSDAverageNodeType),
        isEmpty,
      );

      logic.ungroupNodes(logic.nodeGroups.single.id);
      expect(logic.nodeGroups, isEmpty);
      await logic.runFromStart(psdNode.id, datasetIds: <String>{dataset.id});
      expect(logic.nodeGroups, isEmpty);
    },
  );

  test('PSD-created equal FFT windows reach a downstream GMM', () async {
    final CanvasLogic logic = CanvasLogic();
    final Dataset dataset = Dataset('dataset-psd-child', label: 'Example');
    dataset.timeSeries = TimeSeriesData(
      samples: List<double>.generate(1200, (int index) {
        final double frequency = index < 600 ? 8.0 : 18.0;
        return math.sin(2 * math.pi * frequency * index / 100.0);
      }),
      sampleRate: 100,
      channelLabels: const <String>['Cz'],
    );
    logic.datasets[dataset.id] = dataset;
    logic.addNode(ImportNodeType());
    logic.addNode(PSDNodeType());
    logic.addNode(GaussianMixtureNodeType());
    final NodeModel importNode = logic.nodes[0];
    final NodeModel psdNode = logic.nodes[1];
    final NodeModel gmmNode = logic.nodes[2];
    importNode.datasetStates[dataset.id] = DatasetState.done;
    psdNode.params.addAll(<String, dynamic>{
      'windowLengthSec': 2.0,
      'windowOverlapPercent': 0,
    });
    gmmNode.params.addAll(<String, dynamic>{
      'observationSource': 'psd_segments',
      'componentCount': 2,
      'maxIterations': 20,
    });
    logic.connections.addAll(<Map<String, dynamic>>[
      <String, dynamic>{
        'fromNode': importNode.id,
        'fromPort': 0,
        'toNode': psdNode.id,
        'toPort': 0,
      },
      <String, dynamic>{
        'fromNode': psdNode.id,
        'fromPort': 0,
        'toNode': gmmNode.id,
        'toPort': 1,
      },
    ]);

    await logic.runFromStart(gmmNode.id, datasetIds: <String>{dataset.id});

    final FrequencySpectrumData spectrum = dataset.spectrum!;
    expect(spectrum.segmentPowers, hasLength(6));
    expect(spectrum.segmentCount, 6);
    expect(spectrum.channelSegmentPowers.single, hasLength(6));
    expect(spectrum.segments, hasLength(6));
    expect(
      spectrum.segments
          .map(
            (FrequencySpectrumSegmentInfo segment) =>
                ((segment.stopSeconds - segment.startSeconds) * 100).round(),
          )
          .toSet(),
      <int>{200},
    );
    expect(gmmNode.datasetStates[dataset.id], DatasetState.done);
    expect(dataset.gaussianMixture!.assignments, hasLength(6));
  });

  test('viewer average actions create explicit downstream nodes', () {
    final CanvasLogic logic = CanvasLogic();
    final Dataset dataset = Dataset('dataset-1', label: 'Example');
    logic.datasets[dataset.id] = dataset;
    logic.addNode(SegmentationNodeType());
    logic.addNode(PSDNodeType());
    final NodeModel segmentationNode = logic.nodes[0];
    final NodeModel psdNode = logic.nodes[1];
    segmentationNode.datasetStates[dataset.id] = DatasetState.done;
    psdNode.datasetStates[dataset.id] = DatasetState.done;

    expect(
      logic.createAverageNodeFromViewer(
        viewerNodeId: segmentationNode.id,
        dataset: dataset,
        spectrum: false,
      ),
      'Created Average Segments.',
    );
    expect(
      logic.createAverageNodeFromViewer(
        viewerNodeId: psdNode.id,
        dataset: dataset,
        spectrum: true,
      ),
      'Created Average Spectra.',
    );

    final NodeModel segmentAverage = logic.nodes.firstWhere(
      (NodeModel node) => node.type is SegmentAverageNodeType,
    );
    final NodeModel spectrumAverage = logic.nodes.firstWhere(
      (NodeModel node) => node.type is PSDAverageNodeType,
    );
    expect(
      logic.connections.any(
        (Map<String, dynamic> connection) =>
            connection['fromNode'] == segmentationNode.id &&
            connection['toNode'] == segmentAverage.id,
      ),
      isTrue,
    );
    expect(
      logic.connections.any(
        (Map<String, dynamic> connection) =>
            connection['fromNode'] == psdNode.id &&
            connection['toNode'] == spectrumAverage.id,
      ),
      isTrue,
    );
  });

  test(
    'PSD can use selected parent segments instead of creating windows',
    () async {
      final CanvasLogic logic = CanvasLogic();
      final Dataset dataset = Dataset('dataset-1', label: 'Example');
      dataset.timeSeries = TimeSeriesData(
        samples: List<double>.generate(
          512,
          (int index) => math.sin(2 * math.pi * 12 * index / 256),
        ),
        sampleRate: 256,
        channelLabels: const <String>['Cz'],
        markers: const <TimeMarker>[
          TimeMarker(
            label: 'stim',
            onsetMicros: 500000,
            durationMicros: 0,
            markerType: MarkerType.event,
          ),
        ],
      );
      logic.datasets[dataset.id] = dataset;
      logic.addNode(ImportNodeType());
      logic.addNode(SegmentationNodeType());
      logic.addNode(PSDNodeType());

      final NodeModel importNode = logic.nodes[0];
      final NodeModel segmentationNode = logic.nodes[1];
      final NodeModel psdNode = logic.nodes[2];
      logic.connections.addAll(<Map<String, dynamic>>[
        <String, dynamic>{
          'fromNode': importNode.id,
          'fromPort': 0,
          'toNode': segmentationNode.id,
          'toPort': 0,
        },
        <String, dynamic>{
          'fromNode': importNode.id,
          'fromPort': 0,
          'toNode': psdNode.id,
          'toPort': 0,
        },
        <String, dynamic>{
          'fromNode': segmentationNode.id,
          'fromPort': 0,
          'toNode': psdNode.id,
          'toPort': 1,
        },
      ]);
      importNode.datasetStates[dataset.id] = DatasetState.done;
      segmentationNode.datasetStates[dataset.id] = DatasetState.ready;
      psdNode.datasetStates[dataset.id] = DatasetState.ready;
      segmentationNode.params.addAll(<String, dynamic>{
        'mode': 'events',
        'eventWindowStartMs': -100.0,
        'eventWindowStopMs': 400.0,
        'includedMarkers': <String, dynamic>{'event|stim': true},
      });
      psdNode.params.addAll(<String, dynamic>{
        'useParentSegments': true,
        'parentSegmentsNodeId': segmentationNode.id,
        'outputMode': 'segments',
      });

      await logic.runFromStart(psdNode.id, datasetIds: <String>{dataset.id});

      expect(
        logic.nodes.where(
          (NodeModel node) => node.type is SegmentationNodeType,
        ),
        hasLength(1),
      );
      expect(
        logic.nodes.any(
          (NodeModel node) =>
              node.type is AddRemoveMarkersNodeType &&
              node.params['generatedMarkerLabel'] == 'FFT Window',
        ),
        isFalse,
      );
      expect(segmentationNode.datasetStates[dataset.id], DatasetState.done);
      expect(psdNode.datasetStates[dataset.id], DatasetState.done);
      expect(dataset.spectrum, isNotNull);
      expect(
        dataset
            .artifactIdentityFor(BrainStoryArtifactKind.spectrum)!
            .sourceArtifactIds,
        contains('${segmentationNode.id}:${dataset.id}:segmentedTimeSeries'),
      );
    },
  );

  test(
    'running standalone equal-window segmentation creates named window markers',
    () async {
      final CanvasLogic logic = CanvasLogic();
      final Dataset dataset = Dataset('dataset-1', label: 'Example');
      dataset.timeSeries = TimeSeriesData(
        samples: List<double>.filled(300, 0.0),
        sampleRate: 100,
        channelLabels: const <String>['Cz'],
      );
      logic.datasets[dataset.id] = dataset;
      logic.addNode(ImportNodeType());
      logic.addNode(SegmentationNodeType());
      final NodeModel importNode = logic.nodes[0];
      final NodeModel segmentationNode = logic.nodes[1];
      importNode.datasetStates[dataset.id] = DatasetState.done;
      segmentationNode.params['mode'] = 'equal_windows';
      segmentationNode.params['windowMarkerName'] = 'Welch Window';
      segmentationNode.params['equalWindowWidthMs'] = 1000.0;
      segmentationNode.params['equalWindowOverlapPercent'] = 0.0;
      logic.connections.add(<String, dynamic>{
        'fromNode': importNode.id,
        'fromPort': 0,
        'toNode': segmentationNode.id,
        'toPort': 0,
      });

      await logic.runFromStart(
        segmentationNode.id,
        datasetIds: <String>{dataset.id},
      );

      expect(
        logic.nodes.where(
          (NodeModel node) =>
              node.type is AddRemoveMarkersNodeType &&
              node.params['generatedMarkerLabel'] == 'Welch Window',
        ),
        hasLength(1),
      );
      expect(logic.nodeGroups, hasLength(1));
      expect(logic.nodeGroups.single.label, 'Segmentation setup');
      expect(logic.nodeGroups.single.nodeIds, contains(segmentationNode.id));
      expect(dataset.segmentedTimeSeries, isNotNull);
      expect(
        dataset.segmentedTimeSeries!.segments
            .map((SignalSegmentData segment) => segment.label)
            .toSet(),
        <String>{'Welch Window'},
      );
    },
  );

  test('Average Spectra node averages stored PSD segment powers', () async {
    final Dataset dataset = Dataset('psd-average', label: 'PSD Average');
    dataset.spectrum = const FrequencySpectrumData(
      frequencies: <double>[1, 2],
      power: <double>[1, 3],
      segmentPowers: <List<double>>[
        <double>[1, 3],
        <double>[3, 5],
      ],
      segmentCount: 2,
    );

    await PSDAverageNodeType().run(dataset, <String, dynamic>{});

    expect(dataset.spectrum!.power, <double>[2, 4]);
    expect(dataset.spectrum!.segmentCount, 2);
  });

  test(
    'Average Segments creates one channel-wise mean per condition',
    () async {
      final Dataset dataset = Dataset('segment-average', label: 'Average');
      dataset.segmentedTimeSeries = const SegmentedTimeSeriesData(
        sampleRate: 2,
        channelLabels: <String>['Fz', 'Cz'],
        segments: <SignalSegmentData>[
          SignalSegmentData(
            channelSamples: <List<double>>[
              <double>[1, 3],
              <double>[10, 20],
            ],
            startSeconds: 0,
            stopSeconds: 1,
            label: 'rare',
          ),
          SignalSegmentData(
            channelSamples: <List<double>>[
              <double>[3, 5],
              <double>[30, 40],
            ],
            startSeconds: 0,
            stopSeconds: 1,
            label: 'rare',
          ),
          SignalSegmentData(
            channelSamples: <List<double>>[
              <double>[8, 12],
              <double>[50, 70],
            ],
            startSeconds: 0,
            stopSeconds: 1,
            label: 'frequent',
          ),
        ],
      );

      await SegmentAverageNodeType().run(dataset, const <String, dynamic>{});

      final SegmentedTimeSeriesData averaged = dataset.segmentedTimeSeries!;
      expect(averaged.segments, hasLength(2));
      final SignalSegmentData rare = averaged.segments.firstWhere(
        (SignalSegmentData segment) => segment.label == 'rare',
      );
      expect(rare.kind, 'average');
      expect(rare.channelSamples[0], <double>[2, 4]);
      expect(rare.channelSamples[1], <double>[20, 30]);
    },
  );

  test(
    'Edit Channels node can rename, delete, and build derived channels',
    () async {
      final Dataset dataset = Dataset('edit-channels', label: 'Edit');
      dataset.timeSeries = TimeSeriesData(
        channelSamples: const <List<double>>[
          <double>[1, 2, 3],
          <double>[4, 5, 6],
          <double>[7, 8, 9],
        ],
        sampleRate: 100.0,
        channelLabels: const <String>['Fz', 'Cz', 'Pz'],
        channelCoordinates: const <String, ChannelCoordinate>{
          'Fz': ChannelCoordinate(label: 'Fz', x: -1, y: 1, z: 0),
          'Cz': ChannelCoordinate(label: 'Cz', x: 0, y: 0, z: 1),
          'Pz': ChannelCoordinate(label: 'Pz', x: 1, y: -1, z: 0),
        },
      );

      await EditChannelsNodeType().run(dataset, <String, dynamic>{
        'channelEditsByDataset': <String, dynamic>{
          dataset.id: <String, dynamic>{
            'edits': <String, dynamic>{
              '0': <String, dynamic>{
                'rename': 'Frontal',
                'remove': false,
                'removeMode': 'delete',
              },
              '1': <String, dynamic>{
                'rename': '',
                'remove': true,
                'removeMode': 'delete',
              },
            },
            'newChannels': <Map<String, dynamic>>[
              <String, dynamic>{
                'id': 'pool-1',
                'name': 'Difference',
                'addSourceIndices': <int>[0, 2],
                'subtractSourceIndices': <int>[1],
                'normalize': true,
              },
            ],
          },
        },
      });

      expect(dataset.timeSeries, isNotNull);
      expect(dataset.timeSeries!.channelLabels, <String>[
        'Frontal',
        'Pz',
        'Difference',
      ]);
      expect(dataset.timeSeries!.channelSamples[2], <double>[
        4.0 / 3.0,
        5.0 / 3.0,
        2.0,
      ]);
      final ChannelCoordinate derived =
          dataset.timeSeries!.channelCoordinates['Difference']!;
      expect(derived.label, 'Difference');
      expect(derived.x, closeTo(0, 1.0e-12));
      expect(derived.y, closeTo(0, 1.0e-12));
      expect(derived.z, closeTo(1 / 3, 1.0e-12));
    },
  );

  test(
    'channel edit scopes default deletion global and interpolation local',
    () async {
      final EditChannelsNodeType node = EditChannelsNodeType();
      final Map<String, dynamic> deleteParams = <String, dynamic>{
        ...node.defaultParams,
        'channelEditSourceDatasetId': 'a',
        'channelEditsByDataset': <String, dynamic>{
          'a': <String, dynamic>{
            'edits': <String, dynamic>{
              '0': <String, dynamic>{
                'sourceLabel': 'Cz',
                'remove': true,
                'removeMode': 'delete',
              },
            },
          },
        },
      };
      final Dataset first = Dataset('a')
        ..timeSeries = TimeSeriesData(
          channelSamples: <List<double>>[
            <double>[1, 2],
            <double>[3, 4],
          ],
          sampleRate: 100,
          channelLabels: <String>['Cz', 'Pz'],
        );
      final Dataset second = Dataset('b')
        ..timeSeries = TimeSeriesData(
          channelSamples: <List<double>>[
            <double>[5, 6],
            <double>[7, 8],
          ],
          sampleRate: 100,
          channelLabels: <String>['Cz', 'Pz'],
        );

      await node.run(first, deleteParams);
      await node.run(second, deleteParams);
      expect(first.timeSeries!.channelLabels, <String>['Pz']);
      expect(second.timeSeries!.channelLabels, <String>['Pz']);
      final Map<String, dynamic> savedDeleteConfig =
          EditChannelsNodeType.configForDataset(deleteParams, 'a');
      expect(
        EditChannelsNodeType.channelLabelsForEditor(
          savedDeleteConfig,
          first.timeSeries!.channelLabels,
        ),
        <String>['Cz', 'Pz'],
      );
      expect(
        ((savedDeleteConfig['edits'] as Map<String, dynamic>)['0']
            as Map<String, dynamic>)['remove'],
        isTrue,
      );

      final Map<String, dynamic> interpolateParams = <String, dynamic>{
        ...node.defaultParams,
        'channelEditSourceDatasetId': 'a',
        'channelEditsByDataset': <String, dynamic>{
          'a': <String, dynamic>{
            'edits': <String, dynamic>{
              '0': <String, dynamic>{
                'sourceLabel': 'Cz',
                'remove': true,
                'removeMode': 'interpolate',
              },
            },
          },
        },
      };
      final TimeSeriesData scopeSeries = TimeSeriesData(
        channelSamples: <List<double>>[
          <double>[1, 2],
          <double>[3, 4],
        ],
        sampleRate: 100,
        channelLabels: <String>['Cz', 'Pz'],
      );
      expect(
        EditChannelsNodeType.resolvedEditsForSeries(
          scopeSeries,
          EditChannelsNodeType.executionConfigForDataset(
            interpolateParams,
            'a',
          ),
        ),
        isNotEmpty,
      );
      expect(
        EditChannelsNodeType.resolvedEditsForSeries(
          scopeSeries,
          EditChannelsNodeType.executionConfigForDataset(
            interpolateParams,
            'b',
          ),
        ),
        isEmpty,
      );
      final Map<String, dynamic> interpolationEdit = Map<String, dynamic>.from(
        Map<String, dynamic>.from(
              Map<String, dynamic>.from(
                    interpolateParams['channelEditsByDataset'] as Map,
                  )['a']
                  as Map,
            )['edits']
            as Map,
      );
      (interpolationEdit['0'] as Map<String, dynamic>)['datasetScope'] = 'all';
      expect(
        EditChannelsNodeType.resolvedEditsForSeries(
          scopeSeries,
          EditChannelsNodeType.executionConfigForDataset(
            interpolateParams,
            'b',
          ),
        ),
        isNotEmpty,
      );
    },
  );

  test(
    'global channel changes expand beyond the node dataset checkbox',
    () async {
      final CanvasLogic logic = CanvasLogic(runUiYieldsEnabled: false);
      final Dataset first = Dataset(
        'scope-a',
        label: 'A.csv',
        path: 'A.csv',
        sourceBytes: Uint8List.fromList(
          utf8.encode('time,Cz,Pz\n0,1,2\n0.01,3,4\n'),
        ),
      );
      final Dataset second = Dataset(
        'scope-b',
        label: 'B.csv',
        path: 'B.csv',
        sourceBytes: Uint8List.fromList(
          utf8.encode('time,Cz,Pz\n0,5,6\n0.01,7,8\n'),
        ),
      );
      logic.datasets[first.id] = first;
      logic.datasets[second.id] = second;
      logic.addNode(ImportNodeType());
      logic.addNode(EditChannelsNodeType());
      final NodeModel importNode = logic.nodes[0];
      final NodeModel editNode = logic.nodes[1];
      importNode.params['selectedDatasetIds'] = <String>[first.id, second.id];
      editNode.params['selectedDatasetIds'] = <String>[first.id];
      editNode.params['channelEditSourceDatasetId'] = first.id;
      EditChannelsNodeType.setConfigForDataset(
        editNode.params,
        first.id,
        <String, dynamic>{
          'coordinateImportMode': EditChannelsNodeType.coordinateImportStandard,
          'edits': <String, dynamic>{
            '0': <String, dynamic>{
              'sourceLabel': 'Cz',
              'remove': true,
              'removeMode': 'delete',
            },
          },
        },
      );
      logic.connections.add(<String, dynamic>{
        'fromNode': importNode.id,
        'fromPort': 0,
        'toNode': editNode.id,
        'toPort': 0,
      });

      await logic.runThisStep(
        importNode.id,
        datasetIds: <String>{first.id, second.id},
      );
      await logic.runThisStep(editNode.id);

      expect(editNode.datasetStates[first.id], DatasetState.done);
      expect(editNode.datasetStates[second.id], DatasetState.done);
      final Dataset firstView = await logic.materializedDatasetViewForNode(
        editNode.id,
        first,
      );
      final Dataset secondView = await logic.materializedDatasetViewForNode(
        editNode.id,
        second,
      );
      expect(firstView.timeSeries!.channelLabels, <String>['Pz']);
      expect(secondView.timeSeries!.channelLabels, <String>['Pz']);
      expect(firstView.timeSeries!.channelCoordinates, contains('Pz'));
      expect(secondView.timeSeries!.channelCoordinates, contains('Pz'));
    },
  );

  test(
    'combined channel and marker edits still import channel coordinates',
    () async {
      final Dataset dataset = Dataset('combined-coordinate-edits')
        ..timeSeries = TimeSeriesData(
          channelSamples: const <List<double>>[
            <double>[1, 2],
            <double>[3, 4],
          ],
          sampleRate: 100,
          channelLabels: const <String>['Cz', 'Aux'],
          markers: const <TimeMarker>[TimeMarker(onsetMicros: 0, label: 'cue')],
        );
      final EditChannelsAndMarkersNodeType node =
          EditChannelsAndMarkersNodeType();
      await node.run(dataset, <String, dynamic>{
        ...node.defaultParams,
        'channelEditSourceDatasetId': dataset.id,
        'channelEditsByDataset': <String, dynamic>{
          dataset.id: <String, dynamic>{
            'coordinateImportMode':
                EditChannelsNodeType.coordinateImportStandard,
            'edits': <String, dynamic>{
              '1': <String, dynamic>{
                'sourceLabel': 'Aux',
                'remove': true,
                'removeMode': 'delete',
              },
            },
          },
        },
        'markerEditOperations': <String, dynamic>{
          'renames': <String, String>{'cue': 'task cue'},
        },
        'markerEditScope': 'all',
      });

      expect(dataset.timeSeries!.channelLabels, <String>['Cz']);
      expect(dataset.timeSeries!.channelCoordinates, contains('Cz'));
      expect(dataset.timeSeries!.markers.single.label, 'task cue');
    },
  );

  test(
    'Edit Channels can assign standard coordinates and average rereference',
    () async {
      final Dataset dataset = Dataset('edit-channels-meta', label: 'Edit Meta');
      dataset.timeSeries = TimeSeriesData(
        channelSamples: const <List<double>>[
          <double>[1, 4],
          <double>[3, 8],
        ],
        sampleRate: 100.0,
        channelLabels: const <String>['Fpz - AVG', 'Cz'],
      );

      await EditChannelsNodeType().run(dataset, <String, dynamic>{
        'channelEditsByDataset': <String, dynamic>{
          dataset.id: <String, dynamic>{
            'coordinateImportMode':
                EditChannelsNodeType.coordinateImportStandard,
            'rereferenceMode': EditChannelsNodeType.rereferenceAverage,
          },
        },
      });

      expect(dataset.timeSeries!.channelSamples[0], <double>[-1, -2]);
      expect(dataset.timeSeries!.channelSamples[1], <double>[1, 2]);
      expect(
        dataset.timeSeries!.channelCoordinates.keys,
        contains('Fpz - AVG'),
      );
      expect(dataset.timeSeries!.channelCoordinates.keys, contains('Cz'));
      expect(dataset.timeSeries!.channelCoordinates['Fpz - AVG']!.units, 'mm');
    },
  );

  test('Edit Channels rereferences against only selected channels', () {
    final TimeSeriesData edited = EditChannelsNodeType.applyChannelEdits(
      TimeSeriesData(
        channelSamples: const <List<double>>[
          <double>[1, 2],
          <double>[3, 4],
          <double>[10, 20],
        ],
        sampleRate: 100,
        channelLabels: <String>['Fz', 'Cz', 'Pz'],
      ),
      <String, dynamic>{
        'rereferenceMode': EditChannelsNodeType.rereferenceAverage,
        'rereferenceChannelLabels': <String>['Fz', 'Cz'],
      },
    );

    expect(edited.channelSamples[0], <double>[-1, -1]);
    expect(edited.channelSamples[1], <double>[1, 1]);
    expect(edited.channelSamples[2], <double>[8, 17]);
  });

  test('Edit Channels applies custom coordinates through a rename', () async {
    final Dataset dataset = Dataset('custom-coordinates')
      ..timeSeries = TimeSeriesData(
        channelSamples: const <List<double>>[
          <double>[1, 2],
        ],
        sampleRate: 100,
        channelLabels: <String>['Cz'],
      );

    await EditChannelsNodeType().run(dataset, <String, dynamic>{
      'channelEditsByDataset': <String, dynamic>{
        dataset.id: <String, dynamic>{
          'coordinateImportMode': EditChannelsNodeType.coordinateImportCustom,
          'customCoordinates': <String, dynamic>{
            'Cz': <String, dynamic>{'x': 1, 'y': 2, 'z': 3},
          },
          'edits': <String, dynamic>{
            '0': <String, dynamic>{'sourceLabel': 'Cz', 'rename': 'Central'},
          },
        },
      },
    });

    expect(dataset.timeSeries!.channelLabels, <String>['Central']);
    expect(dataset.timeSeries!.channelCoordinates['Central']!.x, 1);
    expect(dataset.timeSeries!.channelCoordinates['Central']!.y, 2);
    expect(dataset.timeSeries!.channelCoordinates['Central']!.z, 3);
  });

  test('Edit Channels also transforms segmented data', () async {
    final Dataset dataset = Dataset('edit-segments', label: 'Segments');
    dataset.timeSeries = TimeSeriesData(
      channelSamples: const <List<double>>[
        <double>[1, 2],
        <double>[3, 4],
      ],
      sampleRate: 100,
      channelLabels: const <String>['Fz', 'Cz'],
    );
    dataset.segmentedTimeSeries = const SegmentedTimeSeriesData(
      sampleRate: 100,
      channelLabels: <String>['Fz', 'Cz'],
      segments: <SignalSegmentData>[
        SignalSegmentData(
          channelSamples: <List<double>>[
            <double>[10, 20],
            <double>[30, 40],
          ],
          startSeconds: 0,
          stopSeconds: 0.02,
          label: 'A',
        ),
      ],
    );

    await EditChannelsNodeType().run(dataset, <String, dynamic>{
      'channelEditsByDataset': <String, dynamic>{
        dataset.id: <String, dynamic>{
          'edits': <String, dynamic>{
            '0': <String, dynamic>{'rename': 'Frontal'},
            '1': <String, dynamic>{'remove': true, 'removeMode': 'delete'},
          },
          'newChannels': <Map<String, dynamic>>[
            <String, dynamic>{
              'id': 'sum',
              'name': 'Sum',
              'addSourceIndices': <int>[0, 1],
            },
          ],
        },
      },
    });

    expect(dataset.segmentedTimeSeries!.channelLabels, <String>[
      'Frontal',
      'Sum',
    ]);
    expect(
      dataset.segmentedTimeSeries!.segments.single.channelSamples,
      <List<double>>[
        <double>[10, 20],
        <double>[40, 60],
      ],
    );
  });

  testWidgets('Edit Channels controls fit without internal overflow', (
    WidgetTester tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(385, 260));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: ChannelEditConfigEditor(
              channelLabels: const <String>['ECG1'],
              config: const <String, dynamic>{},
              initialVisibleChannelIndices: const <int>[0],
              onChanged: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.text('Edit channels'), findsOneWidget);
    expect(find.text('Re-reference'), findsOneWidget);
    expect(find.text('Coordinates'), findsOneWidget);
    expect(find.text('Sort channels'), findsNothing);
    expect(find.text('Ch#'), findsOneWidget);
    expect(find.text('Name'), findsOneWidget);
    expect(find.text('X'), findsOneWidget);
    expect(find.text('Y'), findsOneWidget);
    expect(find.text('Z'), findsOneWidget);
  });

  testWidgets('Edit Channels node parameters reuse the viewer channel panel', (
    WidgetTester tester,
  ) async {
    final Dataset dataset = Dataset('shared-channel-panel', label: 'PVT')
      ..timeSeries = TimeSeriesData(
        channelSamples: const <List<double>>[
          <double>[1, 2, 3],
          <double>[4, 5, 6],
        ],
        sampleRate: 100,
        channelLabels: const <String>['Fz', 'Cz'],
      );
    final Map<String, dynamic> params = <String, dynamic>{
      'selectedDatasetIds': <String>[dataset.id],
      'channelEditsByDataset': <String, dynamic>{
        dataset.id: <String, dynamic>{
          'sourceChannelLabels': <String>['Fz', 'Cz'],
          'edits': <String, dynamic>{
            '0': <String, dynamic>{
              'sourceLabel': 'Fz',
              'rename': 'Frontal',
              'remove': false,
            },
          },
        },
      },
    };

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: Scaffold(
          body: SizedBox(
            width: 1180,
            height: 700,
            child: StatefulBuilder(
              builder: (BuildContext context, StateSetter setState) {
                return EditChannelsNodeType().buildBody(
                  params,
                  datasets: <String, Dataset>{dataset.id: dataset},
                  setState: setState,
                );
              },
            ),
          ),
        ),
      ),
    );

    expect(find.byType(ChannelEditPanel), findsOneWidget);
    expect(find.text('Channel positions'), findsOneWidget);
    expect(find.text('Configured changes'), findsOneWidget);
    expect(find.text('Renamed: Fz -> Frontal'), findsOneWidget);
    expect(find.text('Edit channels'), findsOneWidget);
    expect(find.text('Re-reference'), findsOneWidget);
    expect(find.text('Coordinates'), findsOneWidget);
    expect(find.byType(TextField), findsWidgets);
  });

  testWidgets('channel identity headers sort every channel table', (
    WidgetTester tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1400, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: Scaffold(
          body: ChannelEditConfigEditor(
            channelLabels: const <String>['Beta', 'Alpha'],
            currentCoordinates: const <String, ChannelCoordinate>{
              'Beta': ChannelCoordinate(label: 'Beta', x: 1, y: -1, z: 0.5),
              'Alpha': ChannelCoordinate(label: 'Alpha', x: -1, y: 1, z: -0.5),
            },
            config: const <String, dynamic>{},
            onChanged: (_) {},
          ),
        ),
      ),
    );

    double rowTop(String label) => tester.getTopLeft(find.text(label)).dy;
    expect(rowTop('Beta'), lessThan(rowTop('Alpha')));

    await tester.tap(find.text('Name'));
    await tester.pump();
    expect(rowTop('Alpha'), lessThan(rowTop('Beta')));

    await tester.tap(find.text('Name'));
    await tester.pump();
    expect(rowTop('Beta'), lessThan(rowTop('Alpha')));

    await tester.tap(find.text('X'));
    await tester.pump();
    expect(rowTop('Alpha'), lessThan(rowTop('Beta')));

    await tester.tap(find.text('Re-reference'));
    await tester.pumpAndSettle();
    expect(find.text('Select all'), findsOneWidget);
    expect(find.byType(Wrap), findsWidgets);
    expect((rowTop('Alpha') - rowTop('Beta')).abs(), lessThan(2));

    await tester.tap(find.text('Coordinates'));
    await tester.pumpAndSettle();
    expect(find.text('Ch#'), findsOneWidget);
    expect(find.text('Name'), findsOneWidget);
    expect(find.text('X'), findsWidgets);
    expect(find.text('New X'), findsOneWidget);
  });

  testWidgets('Edit Channels keeps a deleted channel in altered parameters', (
    WidgetTester tester,
  ) async {
    final Map<String, dynamic> config = <String, dynamic>{
      'sourceChannelLabels': <String>['Cz', 'Pz'],
      'edits': <String, dynamic>{
        '0': <String, dynamic>{
          'sourceLabel': 'Cz',
          'remove': true,
          'removeMode': 'delete',
        },
      },
    };
    final List<String> editorLabels =
        EditChannelsNodeType.channelLabelsForEditor(config, <String>['Pz']);

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: Scaffold(
          body: SizedBox(
            width: 950,
            height: 500,
            child: ChannelEditConfigEditor(
              channelLabels: editorLabels,
              config: config,
              onChanged: (_) {},
            ),
          ),
        ),
      ),
    );

    expect(find.text('Altered channels'), findsOneWidget);
    expect(find.text('Cz'), findsOneWidget);
    expect(find.text('Pz'), findsOneWidget);
    expect(
      tester.widgetList<Checkbox>(find.byType(Checkbox)).first.value,
      isTrue,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Edit Channels summarizes configured changes and stays editable',
    (WidgetTester tester) async {
      final Map<String, dynamic> config = <String, dynamic>{
        'sourceChannelLabels': <String>['Fz', 'Cz'],
        'edits': <String, dynamic>{
          '0': <String, dynamic>{
            'sourceLabel': 'Fz',
            'rename': 'Frontal',
            'remove': false,
          },
        },
        'newChannels': <Map<String, dynamic>>[
          <String, dynamic>{
            'id': 'difference',
            'name': 'Difference',
            'addSourceIndices': <int>[0],
            'subtractSourceIndices': <int>[1],
          },
        ],
      };

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: Scaffold(
            body: SizedBox(
              width: 950,
              height: 600,
              child: ChannelEditConfigEditor(
                channelLabels: EditChannelsNodeType.channelLabelsForEditor(
                  config,
                  <String>['Frontal', 'Cz', 'Difference'],
                ),
                config: config,
                onChanged: (_) {},
              ),
            ),
          ),
        ),
      );

      expect(find.text('Configured changes'), findsOneWidget);
      expect(find.text('Renamed: Fz -> Frontal'), findsOneWidget);
      expect(find.text('Added: Difference = Fz - Cz'), findsOneWidget);
      expect(find.text('Edit formula'), findsOneWidget);
      expect(find.byType(TextField), findsWidgets);
    },
  );

  test('channel editor merges live channels missing from stored inventory', () {
    final Map<String, dynamic> config = <String, dynamic>{
      'sourceChannelLabels': <String>['Fp1', 'Fp2', 'F7', 'F8'],
    };

    expect(
      EditChannelsNodeType.channelLabelsForEditor(config, <String>[
        'Fp1',
        'Fp2',
        'F7',
        'F8',
        'F9',
        'F10',
      ]),
      <String>['Fp1', 'Fp2', 'F7', 'F8', 'F9', 'F10'],
    );
  });

  test(
    'channel editor retains renamed originals without duplicating outputs',
    () {
      final Map<String, dynamic> config = <String, dynamic>{
        'sourceChannelLabels': <String>['F9', 'F10'],
        'edits': <String, dynamic>{
          '0': <String, dynamic>{'sourceLabel': 'F9', 'rename': 'Left frontal'},
        },
      };

      expect(
        EditChannelsNodeType.channelLabelsForEditor(config, <String>[
          'Left frontal',
          'F10',
        ]),
        <String>['F9', 'F10'],
      );
    },
  );

  testWidgets('combined edit parameters share channel and marker tabs', (
    WidgetTester tester,
  ) async {
    final Dataset dataset = Dataset('dataset-1', label: 'Example')
      ..timeSeries = TimeSeriesData(
        channelSamples: const <List<double>>[
          <double>[1, 2, 3],
          <double>[4, 5, 6],
        ],
        sampleRate: 1000,
        channelLabels: const <String>['Fz', 'Cz'],
        markers: const <TimeMarker>[
          TimeMarker(onsetMicros: 1000, label: 'blink'),
        ],
      );

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: Scaffold(
          body: SizedBox(
            width: 900,
            height: 700,
            child: ChannelMarkerEditConfigEditor(
              dataset: dataset,
              channelConfig: const <String, dynamic>{},
              markers: dataset.timeSeries!.markers,
              onChannelConfigChanged: (_) {},
              onMarkersChanged: (_) {},
            ),
          ),
        ),
      ),
    );

    expect(find.text('Channels'), findsOneWidget);
    expect(find.text('Markers'), findsOneWidget);
    expect(find.text('Altered channels'), findsOneWidget);
    expect(find.text('No altered channels.'), findsOneWidget);
    expect(find.text('Other channels'), findsOneWidget);
    expect(find.text('Apply to'), findsOneWidget);
    expect(find.byType(DropdownButtonFormField<String>), findsNWidgets(4));
    expect(find.text('Delete'), findsNWidgets(2));
    expect(find.byType(Radio<String>), findsNothing);
    expect(find.text('this dataset'), findsNothing);
    expect(find.text('all datasets'), findsNothing);
    await tester.enterText(find.byType(TextField).first, 'Fz renamed');
    await tester.tap(find.text('Markers'));
    await tester.pumpAndSettle();
    expect(find.text('Rename or delete marker labels.'), findsOneWidget);
    expect(find.text('blink'), findsNWidgets(2));
    expect(find.text('Recode'), findsOneWidget);
    await tester.tap(find.text('Recode'));
    await tester.pumpAndSettle();
    expect(find.text('Recode markers using logic'), findsOneWidget);
    expect(find.text('Time lock to'), findsOneWidget);
    expect(find.text('and look for'), findsOneWidget);
    expect(find.text('The first subsequent'), findsOneWidget);
    expect(
      find.text('Keep original time-lock markers (add recoded copies)'),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey<String>('logic-markers')));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(CheckboxMenuButton));
    await tester.pumpAndSettle();
    expect(find.text('\u2022 If blink, recode original as'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('logic-markers')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey<String>('recode-blink')),
      'Blink response',
    );
    await tester.pump();
    final Finder saveRecode = find.widgetWithText(FilledButton, 'Save recode');
    expect(tester.widget<FilledButton>(saveRecode).onPressed, isNotNull);
    await tester.tap(saveRecode);
    await tester.pumpAndSettle();
    expect(find.text('Recode markers using logic'), findsNothing);
    expect(find.byIcon(Icons.check), findsOneWidget);
    await tester.tap(find.text('Channels'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widgetList<TextField>(find.byType(TextField))
          .any((TextField field) => field.controller?.text == 'Fz renamed'),
      isTrue,
    );
    await tester.tap(find.text('Markers'));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.check), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'marker parameters show original labels for saved recoding rules',
    (WidgetTester tester) async {
      final Dataset dataset = Dataset('dataset-1', label: 'Example')
        ..timeSeries = TimeSeriesData(
          samples: const <double>[0, 1, 0],
          sampleRate: 100,
          channelLabels: const <String>['Cz'],
          markers: const <TimeMarker>[
            TimeMarker(onsetMicros: 0, label: 'correct response'),
          ],
        );
      final Map<String, dynamic> params = <String, dynamic>{
        ...AddRemoveMarkersNodeType().defaultParams,
        'selectedDatasetIds': <String>[dataset.id],
        'markerEditOriginalMarkers': <Map<String, dynamic>>[
          <String, dynamic>{
            'datasetId': dataset.id,
            ...const TimeMarker(onsetMicros: 0, label: 'cue').toJson(),
          },
          <String, dynamic>{
            'datasetId': dataset.id,
            ...const TimeMarker(onsetMicros: 1000, label: 'correct').toJson(),
          },
        ],
        'markerEditOperations': <String, dynamic>{
          'logicRules': <Map<String, dynamic>>[
            <String, dynamic>{
              'originLabel': 'cue',
              'timeLockLabels': <String>['cue'],
              'logicLabels': <String>['correct'],
              'recodeLabels': <String, String>{'correct': 'correct response'},
              'matchMode': MarkerLogicMatchMode.firstSubsequent.name,
            },
          ],
        },
      };

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: Scaffold(
            body: AddRemoveMarkersNodeType().buildBody(
              params,
              datasets: <String, Dataset>{dataset.id: dataset},
              setState: (VoidCallback change) => change(),
            ),
          ),
        ),
      );

      expect(find.text('cue'), findsNWidgets(2));
      expect(find.text('correct'), findsNWidgets(2));
      expect(find.byIcon(Icons.check), findsOneWidget);
      await tester.tap(
        find.ancestor(
          of: find.byIcon(Icons.check),
          matching: find.byType(OutlinedButton),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Recode markers using logic'), findsOneWidget);
      expect(find.text('• If correct, recode original as'), findsOneWidget);
      expect(find.text('correct response'), findsOneWidget);
    },
  );

  test('loadDatasetSignal imports the sample EDF fixture', () async {
    final ParsedSignalData parsed = await loadDatasetSignal(
      '..\\tests\\Zhao_Alex_2024-09-24_16-47-37_highpass_Segment_0.edf',
      fallbackSampleRate: 256.0,
    );

    expect(parsed.samples, isNotEmpty);
    expect(parsed.sampleRate, greaterThan(0));
    expect(parsed.sourceDescription, contains('.edf'));
  });

  test('loadDatasetSignal imports the sample CSV fixture', () async {
    final ParsedSignalData parsed = await loadDatasetSignal(
      '..\\tests\\test_data.csv',
      fallbackSampleRate: 256.0,
    );

    expect(parsed.samples, isNotEmpty);
    expect(parsed.sampleRate, greaterThan(0));
  });

  test('loadDatasetSignal imports the sample EEGLAB fixture', () async {
    final ParsedSignalData parsed = await loadDatasetSignal(
      '..\\tests\\PVT.set',
      fallbackSampleRate: 256.0,
    );

    expect(parsed.channelSamples.length, 63);
    expect(parsed.channelLabels.first, 'Fp1');
    expect(parsed.sampleRate, closeTo(500.0, 0.001));
    expect(parsed.samples.length, 306060);
    expect(parsed.markers, isNotEmpty);
    expect(parsed.markers.first.label, isNotEmpty);
  });

  test('loadDatasetSignal imports a synthetic BrainVision fixture', () async {
    final Directory tempDir = await Directory.systemTemp.createTemp(
      'brainstory_bv_',
    );
    addTearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    final File vhdrFile = File(
      '${tempDir.path}${Platform.pathSeparator}sample.vhdr',
    );
    final File eegFile = File(
      '${tempDir.path}${Platform.pathSeparator}sample.eeg',
    );
    final File vmrkFile = File(
      '${tempDir.path}${Platform.pathSeparator}sample.vmrk',
    );

    await vhdrFile.writeAsString('''
Brain Vision Data Exchange Header File Version 1.0
[Common Infos]
DataFile=sample.eeg
MarkerFile=sample.vmrk
DataFormat=BINARY
DataOrientation=MULTIPLEXED
NumberOfChannels=2
SamplingInterval=2000

[Binary Infos]
BinaryFormat=INT_16

[Channel Infos]
Ch1=Fp1,,
Ch2=Fp2,,
''');

    await vmrkFile.writeAsString('''
Brain Vision Data Exchange Marker File, Version 1.0
[Marker Infos]
Mk1=Stimulus,S  1,1,1,0
Mk2=Artifact,Bad Segment,11,5,0
''');

    final ByteData eegData = ByteData(4 * 2 * 2);
    final List<int> values = <int>[100, 1000, 200, 900, 300, 800, 400, 700];
    for (int i = 0; i < values.length; i++) {
      eegData.setInt16(i * 2, values[i], Endian.little);
    }
    await eegFile.writeAsBytes(eegData.buffer.asUint8List());

    final ParsedSignalData parsed = await loadDatasetSignal(
      vhdrFile.path,
      fallbackSampleRate: 256.0,
    );

    expect(parsed.channelSamples.length, 2);
    expect(parsed.channelLabels, <String>['Fp1', 'Fp2']);
    expect(parsed.sampleRate, closeTo(500.0, 0.001));
    expect(parsed.channelSamples[0], <double>[100, 200, 300, 400]);
    expect(parsed.channelSamples[1], <double>[1000, 900, 800, 700]);
    expect(parsed.markers, hasLength(2));
    expect(parsed.markers.first.label, 'S  1');
    expect(parsed.markers.first.markerType, MarkerType.event);
    expect(parsed.markers.last.label, 'Bad Segment');
    expect(parsed.markers.last.markerType, MarkerType.artifact);
  });

  test('parseAntCntPayload decodes channel-major float32 data and markers', () {
    final BytesBuilder bytes = BytesBuilder();
    for (final double value in <double>[1, 2, 3, 4, 5, 6]) {
      final ByteData encoded = ByteData(4)..setFloat32(0, value, Endian.little);
      bytes.add(encoded.buffer.asUint8List());
    }

    final AntCntImportData parsed = parseAntCntPayload(<String, dynamic>{
      'sourceDescription': 'sample.cnt',
      'sampleRate': 500.0,
      'channelCount': 2,
      'sampleCount': 3,
      'channelLabels': <String>['Fp1', 'Fp2'],
      'impedance': <String, dynamic>{
        'channelLabels': <String>['Fp1', 'Fp2'],
        'measurementTimesMicros': <int>[2000, 4000],
        'ohmsByChannel': <List<double?>>[
          <double?>[12.5, 11.0],
          <double?>[18.0, null],
        ],
      },
      'markers': <Map<String, dynamic>>[
        <String, dynamic>{
          'label': 'Stim',
          'onsetMicros': 2000,
          'durationMicros': 0,
          'markerType': MarkerType.event,
        },
      ],
    }, bytes.toBytes());

    expect(parsed.sourceDescription, 'sample.cnt');
    expect(parsed.sampleRate, 500.0);
    expect(parsed.channelLabels, <String>['Fp1', 'Fp2']);
    expect(parsed.channelSamples, <List<double>>[
      <double>[1, 2, 3],
      <double>[4, 5, 6],
    ]);
    expect(parsed.markers.single.label, 'Stim');
    expect(parsed.markers.single.onsetMicros, 2000);
    expect(parsed.impedanceData?.channelLabels, <String>['Fp1', 'Fp2']);
    expect(parsed.impedanceData?.measurementTimesMicros, <int>[2000, 4000]);
    expect(parsed.impedanceData?.ohmsByChannel, <List<double?>>[
      <double?>[12.5, 11.0],
      <double?>[18.0, null],
    ]);

    final TimeSeriesData restored = TimeSeriesData.fromJson(
      TimeSeriesData(
        channelSamples: parsed.channelSamples,
        sampleRate: parsed.sampleRate,
        channelLabels: parsed.channelLabels,
        impedanceData: parsed.impedanceData,
        markers: parsed.markers,
      ).toJson(),
    );
    expect(restored.impedanceData?.ohmsByChannel, <List<double?>>[
      <double?>[12.5, 11.0],
      <double?>[18.0, null],
    ]);
  });

  test('buildSingleChannelEdfBytes round-trips through EDF parsing', () async {
    final List<double> samples = List<double>.generate(
      128,
      (int i) => math.sin(2 * math.pi * 8 * (i / 128.0)),
    );

    final List<int> bytes = buildSingleChannelEdfBytes(
      samples: samples,
      sampleRate: 128.0,
      label: 'RoundTrip',
    );
    final ParsedSignalData parsed = parseEdfBytes(
      Uint8List.fromList(bytes),
      sourceDescription: 'memory.edf',
    );

    expect(parsed.samples.length, samples.length);
    expect(parsed.sampleRate, closeTo(128.0, 0.001));
    expect(parsed.samples.first, closeTo(samples.first, 0.05));
  });

  test(
    'buildEdfBytes round-trips multiple channels through EDF parsing',
    () async {
      final List<double> channelOne = List<double>.generate(
        64,
        (int i) => math.sin(2 * math.pi * 6 * (i / 128.0)),
      );
      final List<double> channelTwo = List<double>.generate(
        64,
        (int i) => math.cos(2 * math.pi * 10 * (i / 128.0)),
      );

      final List<int> bytes = buildEdfBytes(
        channelSamples: <List<double>>[channelOne, channelTwo],
        sampleRate: 128.0,
        labels: const <String>['Fz', 'Cz'],
      );
      final ParsedSignalData parsed = parseEdfBytes(
        Uint8List.fromList(bytes),
        sourceDescription: 'multichannel.edf',
      );

      expect(parsed.channelSamples.length, 2);
      expect(parsed.channelLabels, <String>['Fz', 'Cz']);
      expect(
        parsed.channelSamples.first.first,
        closeTo(channelOne.first, 0.05),
      );
      expect(parsed.channelSamples.last.first, closeTo(channelTwo.first, 0.05));
    },
  );

  test('parseEdfBytes extracts EDF+ annotation markers', () {
    String field(String value, int width) {
      final String trimmed = value.length > width
          ? value.substring(0, width)
          : value;
      return trimmed.padRight(width);
    }

    Uint8List buildAnnotatedEdfBytes() {
      const int numSignals = 2;
      const int numRecords = 2;
      const double recordDurationSeconds = 1.0;
      const int dataSamplesPerRecord = 1;
      const int annotationSamplesPerRecord = 32;
      const int headerBytes = 256 + (numSignals * 256);

      final StringBuffer header = StringBuffer()
        ..write(field('0', 8))
        ..write(field('BrainStory', 80))
        ..write(field('BrainStory', 80))
        ..write(field('01.01.26', 8))
        ..write(field('01.01.01', 8))
        ..write(field('$headerBytes', 8))
        ..write(field('', 44))
        ..write(field('$numRecords', 8))
        ..write(field(recordDurationSeconds.toStringAsFixed(1), 8))
        ..write(field('$numSignals', 4));

      for (final String label in <String>['C3', 'EDF Annotations']) {
        header.write(field(label, 16));
      }
      for (int i = 0; i < numSignals; i++) {
        header.write(field('', 80));
      }
      for (int i = 0; i < numSignals; i++) {
        header.write(field(i == 0 ? 'uV' : '', 8));
      }
      header
        ..write(field('-100', 8))
        ..write(field('-1', 8));
      header
        ..write(field('100', 8))
        ..write(field('1', 8));
      header
        ..write(field('-32768', 8))
        ..write(field('-32768', 8));
      header
        ..write(field('32767', 8))
        ..write(field('32767', 8));
      for (int i = 0; i < numSignals; i++) {
        header.write(field('', 80));
      }
      header
        ..write(field('$dataSamplesPerRecord', 8))
        ..write(field('$annotationSamplesPerRecord', 8));
      for (int i = 0; i < numSignals; i++) {
        header.write(field('', 32));
      }

      final BytesBuilder builder = BytesBuilder();
      builder.add(ascii.encode(header.toString()));

      List<int> annotationRecord(String tal) {
        final List<int> bytes = ascii.encode(tal);
        return <int>[
          ...bytes,
          ...List<int>.filled(
            (annotationSamplesPerRecord * 2) - bytes.length,
            0,
          ),
        ];
      }

      final ByteData signalData = ByteData(numRecords * 2);
      signalData.setInt16(0, 100, Endian.little);
      signalData.setInt16(2, 200, Endian.little);

      builder.add(signalData.buffer.asUint8List(0, 2));
      builder.add(annotationRecord('+0\x14Stim\x14\x00'));
      builder.add(signalData.buffer.asUint8List(2, 2));
      builder.add(annotationRecord('+1\x150.5\x14Bad Segment\x14\x00'));

      return builder.toBytes();
    }

    final ParsedSignalData parsed = parseEdfBytes(
      buildAnnotatedEdfBytes(),
      sourceDescription: 'annotated.edf',
    );

    expect(parsed.channelLabels, <String>['C3']);
    expect(parsed.channelSamples.single.length, 2);
    expect(parsed.markers, hasLength(2));
    expect(parsed.markers.first.label, 'Stim');
    expect(parsed.markers.first.markerType, MarkerType.event);
    expect(parsed.markers.first.onsetMicros, 0);
    expect(parsed.markers.last.label, 'Bad Segment');
    expect(parsed.markers.last.markerType, MarkerType.artifact);
    expect(parsed.markers.last.onsetMicros, 1000000);
    expect(parsed.markers.last.durationMicros, 500000);
  });

  test('resolveEdfExportFile builds a filename next to the source file', () {
    final Dataset dataset = Dataset(
      '1',
      label: 'My Signal',
      path: 'C:\\temp\\example.csv',
    );

    final String target = resolveEdfExportFile(
      dataset: dataset,
      outputDirectory: '',
      filenameSuffix: '_brainstory',
    );

    expect(target, 'C:\\temp\\example_brainstory.edf');
  });

  test(
    'resolveTextExportFile builds a csv filename next to the source file',
    () {
      final Dataset dataset = Dataset(
        '2',
        label: 'Feature Table',
        path: 'C:\\temp\\example.csv',
      );

      final String target = resolveTextExportFile(
        dataset: dataset,
        outputDirectory: '',
        filenameSuffix: '_brainstory',
        fileExtension: 'csv',
      );

      expect(target, 'C:\\temp\\example_brainstory.csv');
    },
  );

  test('factor resolves the matching level for a marker key', () {
    const Factor factor = Factor(
      name: 'Condition',
      levels: <FactorLevel>[
        FactorLevel(
          name: 'Target',
          markerKeys: <String>{'stim/target', 'stim/go'},
        ),
        FactorLevel(name: 'Non-target', markerKeys: <String>{'stim/nontarget'}),
      ],
    );

    expect(factor.levelForMarker('stim/go')?.name, 'Target');
    expect(factor.levelForMarker('missing'), isNull);
    expect(factor.isValid, isTrue);
  });

  test('factor becomes invalid when a marker belongs to multiple levels', () {
    const Factor factor = Factor(
      name: 'Artifact State',
      levels: <FactorLevel>[
        FactorLevel(name: 'Clean', markerKeys: <String>{'segment/keep'}),
        FactorLevel(
          name: 'Artifact',
          markerKeys: <String>{'segment/keep', 'segment/reject'},
        ),
      ],
    );

    expect(factor.markerBelongsToMultipleLevels(), isTrue);
    expect(factor.isValid, isFalse);
  });

  test('segmentation enables event baseline correction by default', () {
    expect(SegmentationNodeType().defaultParams['eventApplyBaseline'], isTrue);
  });

  test('segmentation node creates event-based segments', () async {
    final Dataset dataset = Dataset('segments', label: 'Segmented');
    dataset.timeSeries = TimeSeriesData(
      channelSamples: <List<double>>[
        List<double>.generate(1000, (int index) => index.toDouble()),
      ],
      sampleRate: 1000.0,
      channelLabels: const <String>['Cz'],
      markers: const <TimeMarker>[
        TimeMarker(
          onsetMicros: 500000,
          durationMicros: 0,
          label: 'Pulse',
          markerType: MarkerType.event,
        ),
      ],
    );

    await SegmentationNodeType().run(dataset, <String, dynamic>{
      'mode': 'events',
      'eventWindowStartMs': -100.0,
      'eventWindowStopMs': 100.0,
      'eventApplyBaseline': false,
      'includedMarkers': <String, dynamic>{'event|Pulse': true},
    });

    expect(dataset.segmentedTimeSeries, isNotNull);
    expect(dataset.segmentedTimeSeries!.segmentCount, 1);
    final SegmentedTimeSeriesData segmented = dataset.segmentedTimeSeries!;
    final SignalSegmentData segment = segmented.segments.first;
    expect(segment.sampleCount, 200);
    expect(segment.channelSamples, isEmpty);
    expect(segment.isSourceWindow, isTrue);
    expect(segmented.sourceTimeSeries, same(dataset.timeSeries));
    expect(segmented.channelSamplesForSegment(segment).single.first, 400.0);
    expect(segmented.channelSamplesForSegment(segment).single.last, 599.0);
    expect(segment.anchorTimeSeconds, closeTo(0.5, 0.0001));
    final Map<String, dynamic> averages = Map<String, dynamic>.from(
      dataset.ram['segmentation.precomputedConditionAverages'] as Map? ??
          const <String, dynamic>{},
    );
    expect(averages, contains('Pulse'));
    final Map<String, dynamic> pulseAverage = Map<String, dynamic>.from(
      averages['Pulse'] as Map,
    );
    expect(pulseAverage['segmentCount'], 1);
    expect(pulseAverage['sampleCount'], 200);
  });

  test('event segmentation anchors windows to the event sample', () async {
    final Dataset dataset = Dataset('sample-alignment', label: 'Alignment')
      ..timeSeries = TimeSeriesData(
        samples: List<double>.generate(512, (int index) => index.toDouble()),
        sampleRate: 256.0,
        channelLabels: const <String>['Cz'],
        markers: const <TimeMarker>[
          TimeMarker(onsetMicros: 1000001, label: 'rare'),
        ],
      );

    await SegmentationNodeType().run(dataset, <String, dynamic>{
      'mode': 'events',
      'eventWindowStartMs': -200.0,
      'eventWindowStopMs': 800.0,
      'eventApplyBaseline': false,
      'includedMarkers': <String, dynamic>{'event|rare': true},
    });

    final SignalSegmentData segment =
        dataset.segmentedTimeSeries!.segments.single;
    expect(segment.sourceStartSample, 205);
    expect(segment.sourceStopSampleExclusive, 461);
    expect(segment.anchorTimeSeconds, 1.0);
    expect(
      (segment.startSeconds - segment.anchorTimeSeconds!) * 1000.0,
      closeTo(-199.21875, 0.000001),
    );
  });

  test('bad markers exclude epochs by overlap rather than condition label', () {
    final TimeSeriesData source = TimeSeriesData(
      samples: <double>[0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
      sampleRate: 10.0,
      markers: <TimeMarker>[
        TimeMarker(onsetMicros: 500000, label: 'rare'),
        TimeMarker(
          onsetMicros: 650000,
          durationMicros: 200000,
          label: 'blink',
          markerType: MarkerType.artifact,
        ),
      ],
    );
    const SignalSegmentData overlapping = SignalSegmentData(
      startSeconds: 0.3,
      stopSeconds: 0.8,
      label: 'rare',
      kind: MarkerType.event,
      sourceStartSample: 3,
      sourceStopSampleExclusive: 8,
    );
    const SignalSegmentData clean = SignalSegmentData(
      startSeconds: 0.0,
      stopSeconds: 0.4,
      label: 'rare',
      kind: MarkerType.event,
      sourceStartSample: 0,
      sourceStopSampleExclusive: 4,
    );
    const Set<String> badKeys = <String>{'artifact|blink'};

    expect(
      segmentOverlapsSelectedBadMarker(
        segment: overlapping,
        sourceTimeSeries: source,
        badMarkerKeys: badKeys,
      ),
      isTrue,
    );
    expect(
      segmentOverlapsSelectedBadMarker(
        segment: clean,
        sourceTimeSeries: source,
        badMarkerKeys: badKeys,
      ),
      isFalse,
    );
  });

  test(
    'event segmentation optionally baseline-corrects output artifacts',
    () async {
      final Dataset rawDataset = Dataset('segments-raw', label: 'Raw');
      rawDataset.timeSeries = TimeSeriesData(
        channelSamples: <List<double>>[
          List<double>.generate(1000, (int index) => 100.0 + index.toDouble()),
        ],
        sampleRate: 1000.0,
        channelLabels: const <String>['Cz'],
        markers: const <TimeMarker>[
          TimeMarker(
            onsetMicros: 500000,
            durationMicros: 0,
            label: 'Pulse',
            markerType: MarkerType.event,
          ),
        ],
      );
      await SegmentationNodeType().run(rawDataset, <String, dynamic>{
        'mode': 'events',
        'eventWindowStartMs': -2.0,
        'eventWindowStopMs': 2.0,
        'eventApplyBaseline': false,
        'includedMarkers': <String, dynamic>{'event|Pulse': true},
      });
      expect(
        rawDataset.segmentedTimeSeries!
            .channelSamplesForSegment(
              rawDataset.segmentedTimeSeries!.segments.first,
            )
            .single,
        <double>[598.0, 599.0, 600.0, 601.0],
      );

      final Dataset correctedDataset = Dataset(
        'segments-corrected',
        label: 'Corrected',
      );
      correctedDataset.timeSeries = rawDataset.timeSeries;
      await SegmentationNodeType().run(correctedDataset, <String, dynamic>{
        'mode': 'events',
        'eventWindowStartMs': -2.0,
        'eventWindowStopMs': 2.0,
        'eventApplyBaseline': true,
        'eventBaselineStartMs': -2.0,
        'eventBaselineStopMs': 0.0,
        'includedMarkers': <String, dynamic>{'event|Pulse': true},
      });
      final SignalSegmentData correctedSegment =
          correctedDataset.segmentedTimeSeries!.segments.first;
      expect(correctedSegment.isSourceWindow, isFalse);
      expect(correctedSegment.channelSamples.single, <double>[
        -0.5,
        0.5,
        1.5,
        2.5,
      ]);
    },
  );

  test(
    'event baseline means are independent for every segment and channel',
    () async {
      final List<double> firstChannel = List<double>.filled(20, 0);
      final List<double> secondChannel = List<double>.filled(20, 0);
      firstChannel.setRange(3, 7, const <double>[10, 12, 20, 22]);
      secondChannel.setRange(3, 7, const <double>[100, 104, 120, 124]);
      firstChannel.setRange(13, 17, const <double>[30, 34, 50, 54]);
      secondChannel.setRange(13, 17, const <double>[200, 206, 230, 236]);
      final Dataset dataset = Dataset('multi-baseline', label: 'Example')
        ..timeSeries = TimeSeriesData(
          channelSamples: <List<double>>[firstChannel, secondChannel],
          sampleRate: 1000,
          channelLabels: const <String>['Cz', 'Pz'],
          markers: const <TimeMarker>[
            TimeMarker(
              onsetMicros: 5000,
              label: 'stim',
              markerType: MarkerType.event,
            ),
            TimeMarker(
              onsetMicros: 15000,
              label: 'stim',
              markerType: MarkerType.event,
            ),
          ],
        );

      await SegmentationNodeType().run(dataset, <String, dynamic>{
        'mode': 'events',
        'eventWindowStartMs': -2.0,
        'eventWindowStopMs': 2.0,
        'eventApplyBaseline': true,
        'eventBaselineStartMs': -2.0,
        'eventBaselineStopMs': 0.0,
        'includedMarkers': <String, dynamic>{'event|stim': true},
      });

      final List<SignalSegmentData> segments =
          dataset.segmentedTimeSeries!.segments;
      expect(segments, hasLength(2));
      expect(segments[0].channelSamples, <List<double>>[
        <double>[-1, 1, 9, 11],
        <double>[-2, 2, 18, 22],
      ]);
      expect(segments[1].channelSamples, <List<double>>[
        <double>[-2, 2, 18, 22],
        <double>[-3, 3, 27, 33],
      ]);
    },
  );

  test(
    'segmented snapshots materialize source-window samples for persistence',
    () async {
      final Dataset dataset = Dataset('segments', label: 'Segmented');
      dataset.timeSeries = TimeSeriesData(
        channelSamples: <List<double>>[
          List<double>.generate(100, (int index) => index.toDouble()),
        ],
        sampleRate: 1000.0,
        channelLabels: const <String>['Cz'],
        markers: const <TimeMarker>[
          TimeMarker(
            onsetMicros: 50000,
            label: 'Pulse',
            markerType: MarkerType.event,
          ),
        ],
      );

      await SegmentationNodeType().run(dataset, <String, dynamic>{
        'mode': 'events',
        'eventWindowStartMs': -10.0,
        'eventWindowStopMs': 10.0,
        'eventApplyBaseline': false,
        'includedMarkers': <String, dynamic>{'event|Pulse': true},
      });

      final Map<String, dynamic> json = DatasetArtifactSnapshot.fromDataset(
        dataset,
      ).toJson();
      final DatasetArtifactSnapshot restored = DatasetArtifactSnapshot.fromJson(
        json,
      );

      expect(restored.segmentedTimeSeries, isNotNull);
      expect(
        restored.segmentedTimeSeries!.segments.first.channelSamples.single,
        List<double>.generate(20, (int index) => (40 + index).toDouble()),
      );
    },
  );

  test('block segmentation consumes one duration-bearing marker', () async {
    final Dataset dataset = Dataset('block-window', label: 'Block window');
    dataset.timeSeries = TimeSeriesData(
      samples: List<double>.generate(100, (int index) => index.toDouble()),
      sampleRate: 10.0,
      channelLabels: const <String>['Cz'],
      markers: const <TimeMarker>[
        TimeMarker(
          onsetMicros: 2000000,
          durationMicros: 3000000,
          label: 'Task block',
          markerType: MarkerType.window,
        ),
      ],
    );

    await SegmentationNodeType().run(dataset, <String, dynamic>{
      'mode': 'blocks',
      'includedMarkers': <String, dynamic>{'window|Task block': true},
      'blockConcatenate': false,
      'blockInvert': false,
    });

    final SignalSegmentData segment =
        dataset.segmentedTimeSeries!.segments.single;
    expect(segment.label, 'Task block');
    expect(segment.startSeconds, 2.0);
    expect(segment.stopSeconds, 5.0);
    expect(segment.sourceStartSample, 20);
    expect(segment.sourceStopSampleExclusive, 50);
    expect(
      dataset.segmentedTimeSeries!.channelSamplesForSegment(segment).single,
      List<double>.generate(30, (int index) => (20 + index).toDouble()),
    );
  });

  test('block concatenation keeps conditions separate', () async {
    final Dataset dataset = Dataset(
      'condition-blocks',
      label: 'Condition blocks',
    );
    dataset.timeSeries = TimeSeriesData(
      samples: List<double>.generate(10, (int index) => index.toDouble()),
      sampleRate: 1.0,
      channelLabels: const <String>['Cz'],
      markers: const <TimeMarker>[
        TimeMarker(
          onsetMicros: 0,
          durationMicros: 2000000,
          label: 'Condition A',
          markerType: MarkerType.window,
        ),
        TimeMarker(
          onsetMicros: 2000000,
          durationMicros: 2000000,
          label: 'Condition B',
          markerType: MarkerType.window,
        ),
        TimeMarker(
          onsetMicros: 4000000,
          durationMicros: 2000000,
          label: 'Condition A',
          markerType: MarkerType.window,
        ),
        TimeMarker(
          onsetMicros: 6000000,
          durationMicros: 2000000,
          label: 'Condition B',
          markerType: MarkerType.window,
        ),
      ],
    );
    final Map<String, dynamic> params = <String, dynamic>{
      'mode': 'blocks',
      'includedMarkers': <String, dynamic>{
        'window|Condition A': true,
        'window|Condition B': true,
      },
      'blockConcatenate': false,
      'blockInvert': false,
    };

    await SegmentationNodeType().run(dataset, params);
    expect(
      dataset.segmentedTimeSeries!.segments
          .map((SignalSegmentData segment) => segment.label)
          .toList(growable: false),
      <String>['Condition A', 'Condition B', 'Condition A', 'Condition B'],
    );

    params['blockConcatenate'] = true;
    await SegmentationNodeType().run(dataset, params);

    final List<SignalSegmentData> concatenated =
        dataset.segmentedTimeSeries!.segments;
    expect(
      concatenated.map((SignalSegmentData segment) => segment.label),
      <String>['Condition A', 'Condition B'],
    );
    expect(concatenated[0].primaryChannel, <double>[0, 1, 4, 5]);
    expect(concatenated[1].primaryChannel, <double>[2, 3, 6, 7]);
  });

  test('realign node shifts segmented artifacts back into alignment', () async {
    final List<double> reference = List<double>.filled(64, 0.0);
    reference[20] = 5.0;
    reference[21] = 2.5;
    final List<double> shifted = List<double>.filled(64, 0.0);
    shifted[24] = 5.0;
    shifted[25] = 2.5;

    final Dataset dataset = Dataset('realign', label: 'Realign');
    dataset.segmentedTimeSeries = SegmentedTimeSeriesData(
      sampleRate: 1000.0,
      channelLabels: const <String>['Cz'],
      segments: <SignalSegmentData>[
        SignalSegmentData(
          channelSamples: <List<double>>[reference],
          startSeconds: 0.0,
          stopSeconds: 0.064,
          label: 'A',
          kind: 'event',
        ),
        SignalSegmentData(
          channelSamples: <List<double>>[shifted],
          startSeconds: 0.1,
          stopSeconds: 0.164,
          label: 'B',
          kind: 'event',
        ),
      ],
    );

    await RealignNodeType().run(dataset, <String, dynamic>{
      'upsampleRateHz': 100000.0,
      'method': 'cubic_spline',
      'maxShiftMs': 10.0,
    });

    final SegmentedTimeSeriesData? aligned = dataset.segmentedTimeSeries;
    expect(aligned, isNotNull);
    final int referencePeak = aligned!.segments.first.primaryChannel.indexOf(
      aligned.segments.first.primaryChannel.reduce(math.max),
    );
    final int shiftedPeak = aligned.segments.last.primaryChannel.indexOf(
      aligned.segments.last.primaryChannel.reduce(math.max),
    );
    expect((shiftedPeak - referencePeak).abs(), lessThanOrEqualTo(1));
    expect(aligned.segments.last.appliedShiftMs.abs(), greaterThan(0.5));
  });

  test(
    'sleep staging node adds WAKE/REM/SWS markers without changing signal',
    () async {
      final Dataset dataset = Dataset('sleep', label: 'Sleep');
      final List<double> samples = List<double>.generate(
        120,
        (int index) => math.sin(index / 10.0),
      );
      dataset.timeSeries = TimeSeriesData(
        samples: samples,
        sampleRate: 1.0,
        markers: const <TimeMarker>[
          TimeMarker(
            onsetMicros: 5 * 1000000,
            label: 'Existing',
            markerType: MarkerType.event,
          ),
        ],
      );

      await SleepStagingNodeType().run(dataset, <String, dynamic>{
        'epochSeconds': 30.0,
        'stagePattern': 'WAKE,SWS,REM',
      });

      final TimeSeriesData? staged = dataset.timeSeries;
      expect(staged, isNotNull);
      expect(staged!.primaryChannel, samples);
      expect(
        staged.markers.any((TimeMarker marker) => marker.label == 'Existing'),
        isTrue,
      );
      final List<TimeMarker> sleepMarkers = staged.markers
          .where(isSleepStageMarker)
          .toList(growable: false);
      expect(sleepMarkers, hasLength(4));
      expect(
        sleepMarkers.map((TimeMarker marker) => marker.label).toList(),
        <String>['WAKE', 'SWS', 'REM', 'WAKE'],
      );
      expect(
        sleepMarkers.every(
          (TimeMarker marker) => marker.markerType == MarkerType.window,
        ),
        isTrue,
      );
    },
  );

  test(
    'recode markers node renames selected marker labels and leaves others alone',
    () async {
      final Dataset dataset = Dataset('recode', label: 'Recode');
      dataset.timeSeries = TimeSeriesData(
        samples: List<double>.generate(32, (int index) => index.toDouble()),
        sampleRate: 256.0,
        markers: const <TimeMarker>[
          TimeMarker(onsetMicros: 0, label: '1', markerType: MarkerType.event),
          TimeMarker(
            onsetMicros: 1000000,
            label: '2',
            markerType: MarkerType.event,
          ),
          TimeMarker(
            onsetMicros: 2000000,
            label: '1',
            markerType: MarkerType.event,
          ),
        ],
      );

      await RecodeMarkersNodeType().run(dataset, <String, dynamic>{
        'recodeMap': <String, dynamic>{'event|1': 'Target'},
      });

      expect(
        dataset.timeSeries!.markers
            .map((TimeMarker marker) => marker.label)
            .toList(),
        <String>['Target', '2', 'Target'],
      );
    },
  );

  test('marker boundaries combine into blocks without dropping orphans', () {
    final List<TimeMarker> markers = <TimeMarker>[
      const TimeMarker(onsetMicros: 500, label: 'Stop'),
      const TimeMarker(onsetMicros: 1000, label: 'Start'),
      const TimeMarker(onsetMicros: 2500, label: 'Stop'),
      const TimeMarker(onsetMicros: 3000, label: 'Note'),
      const TimeMarker(onsetMicros: 4000, label: 'Start'),
      const TimeMarker(onsetMicros: 7000, label: 'Stop'),
      const TimeMarker(onsetMicros: 9000, label: 'Start'),
    ];

    final MarkerBoundaryCombinationResult result =
        AddRemoveMarkersNodeType.combineBoundaryMarkers(
          markers,
          startLabel: 'Start',
          stopLabel: 'Stop',
          blockLabel: 'Task block',
        );

    expect(result.combinedCount, 2);
    expect(result.unmatchedStartCount, 1);
    expect(result.unmatchedStopCount, 1);
    final List<TimeMarker> blocks = result.markers
        .where((TimeMarker marker) => marker.label == 'Task block')
        .toList(growable: false);
    expect(blocks, hasLength(2));
    expect(blocks.first.onsetMicros, 1000);
    expect(blocks.first.durationMicros, 1500);
    expect(blocks.first.markerType, MarkerType.window);
    expect(blocks.last.onsetMicros, 4000);
    expect(blocks.last.durationMicros, 3000);
    expect(
      result.markers
          .where((TimeMarker marker) => marker.label == 'Start')
          .map((TimeMarker marker) => marker.onsetMicros),
      <int>[9000],
    );
    expect(
      result.markers
          .where((TimeMarker marker) => marker.label == 'Stop')
          .map((TimeMarker marker) => marker.onsetMicros),
      <int>[500],
    );
    expect(
      result.markers.any((TimeMarker marker) => marker.label == 'Note'),
      isTrue,
    );
  });

  test('boundary replacement waits until every block is generated', () {
    const List<TimeMarker> markers = <TimeMarker>[
      TimeMarker(onsetMicros: 1000, label: 'A'),
      TimeMarker(onsetMicros: 2000, label: 'B'),
      TimeMarker(onsetMicros: 3000, label: 'C'),
    ];

    final List<TimeMarker> result =
        AddRemoveMarkersNodeType.applyMarkerEditOperations(
          markers,
          <String, dynamic>{
            'boundaryRules': <Map<String, dynamic>>[
              <String, dynamic>{
                'startLabel': 'A',
                'stopLabel': 'B',
                'blockLabel': 'A to B',
                'replaceBoundaries': true,
              },
              <String, dynamic>{
                'startLabel': 'B',
                'stopLabel': 'C',
                'blockLabel': 'B to C',
                'replaceBoundaries': true,
              },
            ],
          },
        );

    expect(result.map((TimeMarker marker) => marker.label), <String>[
      'A to B',
      'B to C',
    ]);
    expect(result[0].durationMicros, 1000);
    expect(result[1].durationMicros, 1000);
  });

  test('marker boundaries can use file edges', () {
    const List<TimeMarker> markers = <TimeMarker>[
      TimeMarker(onsetMicros: 2500, label: 'Stop'),
      TimeMarker(onsetMicros: 4000, label: 'Start'),
    ];

    final MarkerBoundaryCombinationResult fromStart =
        AddRemoveMarkersNodeType.combineBoundaryMarkers(
          markers,
          startLabel: AddRemoveMarkersNodeType.startOfFileBoundary,
          stopLabel: 'Stop',
          blockLabel: 'Opening',
          fileEndMicros: 10000,
        );
    final TimeMarker opening = fromStart.markers.singleWhere(
      (TimeMarker marker) => marker.label == 'Opening',
    );
    expect(opening.onsetMicros, 0);
    expect(opening.durationMicros, 2500);

    final MarkerBoundaryCombinationResult toEnd =
        AddRemoveMarkersNodeType.combineBoundaryMarkers(
          markers,
          startLabel: 'Start',
          stopLabel: AddRemoveMarkersNodeType.endOfFileBoundary,
          blockLabel: 'Closing',
          fileEndMicros: 10000,
        );
    final TimeMarker closing = toEnd.markers.singleWhere(
      (TimeMarker marker) => marker.label == 'Closing',
    );
    expect(closing.onsetMicros, 4000);
    expect(closing.durationMicros, 6000);

    final MarkerBoundaryCombinationResult wholeFile =
        AddRemoveMarkersNodeType.combineBoundaryMarkers(
          const <TimeMarker>[],
          startLabel: AddRemoveMarkersNodeType.startOfFileBoundary,
          stopLabel: AddRemoveMarkersNodeType.endOfFileBoundary,
          blockLabel: 'Whole file',
          fileEndMicros: 10000,
        );
    expect(wholeFile.combinedCount, 1);
    expect(wholeFile.markers.single.onsetMicros, 0);
    expect(wholeFile.markers.single.durationMicros, 10000);
  });

  test('marker enumeration supports combined and individual counters', () {
    const List<TimeMarker> markers = <TimeMarker>[
      TimeMarker(onsetMicros: 3000, label: 'B'),
      TimeMarker(onsetMicros: 1000, label: 'A'),
      TimeMarker(onsetMicros: 2000, label: 'B'),
      TimeMarker(onsetMicros: 4000, label: 'Other'),
    ];

    final List<TimeMarker> combined = AddRemoveMarkersNodeType.enumerateMarkers(
      markers,
      labels: <String>{'A', 'B'},
      combined: true,
    );
    expect(combined.map((TimeMarker marker) => marker.label), <String>[
      'B_2',
      'A_0',
      'B_1',
      'Other',
    ]);

    final List<TimeMarker> individual =
        AddRemoveMarkersNodeType.enumerateMarkers(
          markers,
          labels: <String>{'A', 'B'},
        );
    expect(individual.map((TimeMarker marker) => marker.label), <String>[
      'B_1',
      'A_0',
      'B_0',
      'Other',
    ]);
  });

  test('marker edit operations persist and apply enumeration', () {
    final List<TimeMarker> result =
        AddRemoveMarkersNodeType.applyMarkerEditOperations(
          const <TimeMarker>[
            TimeMarker(onsetMicros: 0, label: 's4'),
            TimeMarker(onsetMicros: 1000, label: 'keep'),
            TimeMarker(onsetMicros: 2000, label: 's4'),
          ],
          <String, dynamic>{
            'enumeration': <String, dynamic>{
              'labels': <String>['s4'],
              'mode': 'individual',
            },
          },
        );

    expect(result.map((TimeMarker marker) => marker.label), <String>[
      's4_0',
      'keep',
      's4_1',
    ]);
  });

  testWidgets('enumeration mode enables after selecting multiple labels', (
    WidgetTester tester,
  ) async {
    Map<String, dynamic> savedOperations = <String, dynamic>{};
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: Scaffold(
          body: MarkerLabelEditConfigEditor(
            markers: const <TimeMarker>[
              TimeMarker(onsetMicros: 0, label: 'A'),
              TimeMarker(onsetMicros: 1000, label: 'B'),
            ],
            onChanged: (_) {},
            onOperationsChanged: (Map<String, dynamic> operations) {
              savedOperations = operations;
            },
          ),
        ),
      ),
    );

    expect(find.text('Enumerate'), findsOneWidget);
    DropdownButtonFormField<String> modeDropdown() =>
        tester.widget<DropdownButtonFormField<String>>(
          find.ancestor(
            of: find.text('Numbering'),
            matching: find.byType(DropdownButtonFormField<String>),
          ),
        );
    expect(modeDropdown().onChanged, isNull);

    await tester.tap(find.widgetWithText(FilterChip, 'A'));
    await tester.pump();
    expect(modeDropdown().onChanged, isNull);

    await tester.tap(find.widgetWithText(FilterChip, 'B'));
    await tester.pump();
    expect(modeDropdown().onChanged, isNotNull);
    expect(
      ((savedOperations['enumeration'] as Map)['labels'] as List<dynamic>)
          .toSet(),
      <String>{'A', 'B'},
    );
  });

  test('marker logic recodes anchors using the first subsequent condition', () {
    final List<TimeMarker> result =
        AddRemoveMarkersNodeType.recodeByMarkerLogic(
          const <TimeMarker>[
            TimeMarker(onsetMicros: 0, label: 'Cue'),
            TimeMarker(onsetMicros: 1000, label: 'Response'),
            TimeMarker(onsetMicros: 1100, label: 'Correct'),
            TimeMarker(onsetMicros: 2000, label: 'Response'),
            TimeMarker(onsetMicros: 2100, label: 'Incorrect'),
          ],
          timeLockLabels: <String>{'Response'},
          logicLabels: <String>{'Correct', 'Incorrect'},
          recodeLabels: <String, String>{
            'Correct': 'Correct response',
            'Incorrect': 'Incorrect response',
          },
          matchMode: MarkerLogicMatchMode.firstSubsequent,
        );

    expect(result.map((TimeMarker marker) => marker.label), <String>[
      'Cue',
      'Correct response',
      'Correct',
      'Incorrect response',
      'Incorrect',
    ]);
    expect(result[1].attributes['brainstory.logicMarkerLabel'], 'Correct');
  });

  test(
    'marker operations apply across datasets without copying timelines',
    () async {
      final AddRemoveMarkersNodeType node = AddRemoveMarkersNodeType();
      final Map<String, dynamic> params = <String, dynamic>{
        ...node.defaultParams,
        'markerEditSourceDatasetId': 'a',
        'markerEditOperations': <String, dynamic>{
          'renames': <String, dynamic>{'Response': 'Correct response'},
          'deletedLabels': <String>['Noise'],
          'logicRules': <dynamic>[],
          'boundaryRules': <dynamic>[],
        },
      };
      final Dataset first = Dataset('a')
        ..timeSeries = TimeSeriesData(
          samples: <double>[1, 2],
          sampleRate: 100,
          channelLabels: <String>['Cz'],
          markers: <TimeMarker>[
            TimeMarker(onsetMicros: 1000, label: 'Response'),
            TimeMarker(onsetMicros: 2000, label: 'Noise'),
          ],
        );
      final Dataset second = Dataset('b')
        ..timeSeries = TimeSeriesData(
          samples: <double>[3, 4],
          sampleRate: 100,
          channelLabels: <String>['Cz'],
          markers: <TimeMarker>[
            TimeMarker(onsetMicros: 9000, label: 'Response'),
            TimeMarker(onsetMicros: 12000, label: 'Other'),
          ],
        );

      await node.run(first, params);
      await node.run(second, params);
      expect(first.timeSeries!.markers, hasLength(1));
      expect(first.timeSeries!.markers.single.label, 'Correct response');
      expect(first.timeSeries!.markers.single.onsetMicros, 1000);
      expect(
        second.timeSeries!.markers.map((TimeMarker marker) => marker.label),
        <String>['Correct response', 'Other'],
      );
      expect(second.timeSeries!.markers.first.onsetMicros, 9000);

      final Dataset excluded = Dataset('b')
        ..timeSeries = TimeSeriesData(
          samples: <double>[3, 4],
          sampleRate: 100,
          channelLabels: <String>['Cz'],
          markers: <TimeMarker>[
            TimeMarker(onsetMicros: 9000, label: 'Response'),
          ],
        );
      params['markerEditScope'] = 'selected';
      params['markerEditDatasetIds'] = <String>['a'];
      await node.run(excluded, params);
      expect(excluded.timeSeries!.markers.single.label, 'Response');
    },
  );

  test('marker logic supports recent, windowed, and keep-original matches', () {
    const List<TimeMarker> markers = <TimeMarker>[
      TimeMarker(onsetMicros: 0, label: 'Correct'),
      TimeMarker(onsetMicros: 1000, label: 'Response'),
      TimeMarker(onsetMicros: 1400, label: 'Incorrect'),
      TimeMarker(onsetMicros: 2000, label: 'Correct'),
    ];
    final List<TimeMarker> recent =
        AddRemoveMarkersNodeType.recodeByMarkerLogic(
          markers,
          timeLockLabels: <String>{'Response'},
          logicLabels: <String>{'Correct', 'Incorrect'},
          recodeLabels: <String, String>{
            'Correct': 'Recent correct',
            'Incorrect': 'Recent incorrect',
          },
          matchMode: MarkerLogicMatchMode.mostRecent,
        );
    expect(recent[1].label, 'Recent correct');

    final List<TimeMarker> windowed =
        AddRemoveMarkersNodeType.recodeByMarkerLogic(
          markers,
          timeLockLabels: <String>{'Response'},
          logicLabels: <String>{'Correct', 'Incorrect'},
          recodeLabels: <String, String>{
            'Correct': 'Window correct',
            'Incorrect': 'Window incorrect',
          },
          matchMode: MarkerLogicMatchMode.withinWindow,
          windowStartMs: 0.2,
          windowEndMs: 0.6,
          keepOriginalMarkers: true,
        );
    expect(windowed.map((TimeMarker marker) => marker.label), <String>[
      'Correct',
      'Response',
      'Window incorrect',
      'Incorrect',
      'Correct',
    ]);
  });

  test(
    'FOOOF node estimates aperiodic fit and detects oscillatory peaks',
    () async {
      final Dataset dataset = Dataset('fooof', label: 'FOOOF');
      final List<double> freqs = List<double>.generate(
        80,
        (int index) => index + 1.0,
      );
      final List<double> power = freqs
          .map((double frequency) {
            final double aperiodic = 1 / math.pow(frequency, 1.5);
            final double alphaPeak =
                0.8 * math.exp(-math.pow((frequency - 10.0) / 2.0, 2));
            final double betaPeak =
                0.35 * math.exp(-math.pow((frequency - 20.0) / 2.8, 2));
            return aperiodic + alphaPeak + betaPeak;
          })
          .toList(growable: false);

      dataset.spectrum = FrequencySpectrumData(
        frequencies: freqs,
        power: power,
        source: 'synthetic',
      );

      await FooofNodeType().run(dataset, <String, dynamic>{
        'fLow': 1.0,
        'fHigh': 40.0,
        'maxPeaks': 4,
        'minPeakAmplitude': 0.03,
      });

      final FooofResultData? result = dataset.fooofResult;
      expect(result, isNotNull);
      expect(result!.exponent, closeTo(1.5, 0.7));
      expect(result.peaks, isNotEmpty);
      expect(
        result.peaks.any(
          (FooofPeakData peak) => (peak.centerFrequencyHz - 10.0).abs() < 2.0,
        ),
        isTrue,
      );
    },
  );

  test(
    'eye blinks node preserves signal and existing markers while placeholder detection is off',
    () async {
      final Dataset dataset = Dataset('eye', label: 'Eye');
      final List<double> samples = List<double>.generate(
        32,
        (int index) => index.toDouble(),
      );
      const TimeMarker existing = TimeMarker(
        onsetMicros: 1000000,
        label: 'Existing',
        markerType: MarkerType.event,
      );
      dataset.timeSeries = TimeSeriesData(
        samples: samples,
        sampleRate: 256.0,
        markers: const <TimeMarker>[existing],
      );

      await EyeBlinksNodeType().run(dataset, <String, dynamic>{
        'detectBlink': true,
        'detectSaccadeVertical': true,
        'detectSaccadeHorizontal': true,
      });

      final TimeSeriesData? result = dataset.timeSeries;
      expect(result, isNotNull);
      expect(result!.primaryChannel, samples);
      expect(result.markers, const <TimeMarker>[existing]);
      expect(dataset.ram['eye_blinks.params'], isA<Map<String, dynamic>>());
    },
  );

  test('interactive artifact detection builds candidates from exemplars', () {
    final List<double> samples = List<double>.filled(512, 0.0);
    const List<double> blinkShape = <double>[0.0, 1.0, 4.0, 7.0, 4.0, 1.0, 0.0];
    for (int index = 0; index < blinkShape.length; index++) {
      samples[100 + index] = blinkShape[index];
      samples[300 + index] = blinkShape[index];
    }

    final ArtifactDetectionComputation computation =
        InteractiveArtifactDetectionNodeType.recomputeDetectionsForDataset(
          datasetId: 'interactive',
          timeSeries: TimeSeriesData(samples: samples, sampleRate: 100.0),
          exemplars: const <ArtifactExemplarData>[
            ArtifactExemplarData(
              id: 'e1',
              datasetId: 'interactive',
              label: 'blink',
              onsetMicros: 1000000,
              durationMicros: 70000,
            ),
          ],
          existingCandidates: const <ArtifactCandidateData>[],
          threshold: 0.75,
        );

    expect(computation.templates, hasLength(1));
    expect(computation.templates.first.previewSamples, isNotEmpty);
    expect(computation.templates.first.previewChannels, isNotEmpty);
    expect(computation.templates.first.durationMicros, greaterThan(0));
    expect(
      computation.templates.first.previewSamples.length,
      lessThanOrEqualTo(160),
    );
    expect(computation.candidates, isNotEmpty);
    expect(
      computation.candidates.any(
        (ArtifactCandidateData candidate) =>
            candidate.label == 'blink' &&
            (candidate.onsetMicros - 3000000).abs() <= 30000,
      ),
      isTrue,
    );
  });

  test(
    'interactive artifact edit backend can compute templates without candidates',
    () {
      final List<double> samples = List<double>.filled(512, 0.0);
      const List<double> blinkShape = <double>[
        0.0,
        1.0,
        4.0,
        7.0,
        4.0,
        1.0,
        0.0,
      ];
      for (int index = 0; index < blinkShape.length; index++) {
        samples[100 + index] = blinkShape[index];
        samples[300 + index] = blinkShape[index];
      }

      final ArtifactDetectionComputation computation =
          InteractiveArtifactDetectionNodeType.recomputeDetectionsForDataset(
            datasetId: 'interactive',
            timeSeries: TimeSeriesData(samples: samples, sampleRate: 100.0),
            exemplars: const <ArtifactExemplarData>[
              ArtifactExemplarData(
                id: 'e1',
                datasetId: 'interactive',
                label: 'blink',
                onsetMicros: 1000000,
                durationMicros: 70000,
              ),
            ],
            existingCandidates: const <ArtifactCandidateData>[],
            threshold: 0.75,
            enableTemplateMatching: false,
          );

      expect(computation.templates, hasLength(1));
      expect(computation.candidates, isEmpty);
    },
  );

  test('interactive artifact matching survives cross-channel cancellation', () {
    const List<double> blinkShape = <double>[0.0, 1.0, 4.0, 7.0, 4.0, 1.0, 0.0];
    final List<List<double>> channels = List<List<double>>.generate(6, (
      int channelIndex,
    ) {
      final List<double> samples = List<double>.filled(512, 0.0);
      final double polarity = channelIndex < 3 ? 1.0 : -1.0;
      for (final int onset in <int>[100, 300]) {
        for (int index = 0; index < blinkShape.length; index++) {
          samples[onset + index] = blinkShape[index] * polarity;
        }
      }
      return samples;
    });

    final ArtifactDetectionComputation computation =
        InteractiveArtifactDetectionNodeType.recomputeDetectionsForDataset(
          datasetId: 'multichannel-cancellation',
          timeSeries: TimeSeriesData(
            channelSamples: channels,
            sampleRate: 100.0,
          ),
          exemplars: const <ArtifactExemplarData>[
            ArtifactExemplarData(
              id: 'e1',
              datasetId: 'multichannel-cancellation',
              label: 'blink',
              onsetMicros: 1000000,
              durationMicros: 70000,
            ),
          ],
          existingCandidates: const <ArtifactCandidateData>[],
          threshold: 0.75,
        );

    expect(
      computation.candidates.any(
        (ArtifactCandidateData candidate) =>
            (candidate.onsetMicros - 3000000).abs() <= 30000,
      ),
      isTrue,
    );
  });

  test(
    'interactive artifact template preview summarizes multichannel templates',
    () {
      final ArtifactDetectionComputation computation =
          InteractiveArtifactDetectionNodeType.recomputeDetectionsForDataset(
            datasetId: 'interactive',
            timeSeries: TimeSeriesData(
              channelSamples: const <List<double>>[
                <double>[2, 4, 3, 5],
                <double>[10, 12, 10, 14],
              ],
              sampleRate: 100.0,
              channelLabels: const <String>['Fz', 'Cz'],
            ),
            exemplars: const <ArtifactExemplarData>[
              ArtifactExemplarData(
                id: 'e1',
                datasetId: 'interactive',
                label: 'blink',
                onsetMicros: 0,
                durationMicros: 40000,
              ),
            ],
            existingCandidates: const <ArtifactCandidateData>[],
            threshold: 0.75,
          );

      expect(computation.templates, hasLength(1));
      expect(computation.templates.first.previewSamples, <double>[
        0,
        4,
        0.5,
        12.5,
      ]);
      expect(computation.templates.first.previewChannels, hasLength(2));
      expect(computation.templates.first.peakTopomapValues, <double>[
        -0.5,
        -1.5,
      ]);
    },
  );

  test('interactive artifact topomap snapshot centers channel baselines', () {
    final ArtifactDetectionComputation computation =
        InteractiveArtifactDetectionNodeType.recomputeDetectionsForDataset(
          datasetId: 'interactive',
          timeSeries: TimeSeriesData(
            channelSamples: const <List<double>>[
              <double>[100, 102, 100, 100],
              <double>[10, 10, 14, 10],
            ],
            sampleRate: 100.0,
            channelLabels: const <String>['Fz', 'Cz'],
          ),
          exemplars: const <ArtifactExemplarData>[
            ArtifactExemplarData(
              id: 'e1',
              datasetId: 'interactive',
              label: 'blink',
              onsetMicros: 0,
              durationMicros: 40000,
            ),
          ],
          existingCandidates: const <ArtifactCandidateData>[],
          threshold: 0.75,
        );

    expect(computation.templates, hasLength(1));
    expect(computation.templates.first.peakTopomapValues, <double>[-0.5, 3.0]);
  });

  test(
    'interactive artifact detection node merges accepted markers into output',
    () async {
      final Dataset dataset = Dataset('interactive-run', label: 'Interactive');
      dataset.timeSeries = TimeSeriesData(
        samples: List<double>.filled(64, 0.0),
        sampleRate: 100.0,
        markers: const <TimeMarker>[
          TimeMarker(
            onsetMicros: 500000,
            label: 'Existing',
            markerType: MarkerType.event,
          ),
        ],
      );

      await InteractiveArtifactDetectionNodeType().run(
        dataset,
        <String, dynamic>{
          'artifactExemplars': <Map<String, dynamic>>[
            const ArtifactExemplarData(
              id: 'e1',
              datasetId: 'interactive-run',
              label: 'blink',
              onsetMicros: 1000000,
              durationMicros: 50000,
            ).toJson(),
          ],
          'artifactCandidates': <Map<String, dynamic>>[
            const ArtifactCandidateData(
              id: 'c1',
              datasetId: 'interactive-run',
              label: 'motion',
              onsetMicros: 2000000,
              durationMicros: 80000,
              score: 0.9,
              status: InteractiveArtifactDetectionNodeType.acceptedStatus,
            ).toJson(),
            const ArtifactCandidateData(
              id: 'c2',
              datasetId: 'interactive-run',
              label: 'blink',
              onsetMicros: 3000000,
              durationMicros: 80000,
              score: 0.8,
              status: InteractiveArtifactDetectionNodeType.pendingStatus,
            ).toJson(),
          ],
          'artifactTemplates': <Map<String, dynamic>>[],
        },
      );

      final List<TimeMarker> markers = dataset.timeSeries!.markers;
      expect(
        markers.map((TimeMarker marker) => marker.label),
        contains('Existing'),
      );
      expect(
        markers.map((TimeMarker marker) => marker.label),
        contains('blink'),
      );
      expect(
        markers.map((TimeMarker marker) => marker.label),
        contains('motion'),
      );
      expect(
        markers.where((TimeMarker marker) => marker.label == 'blink').length,
        1,
      );
      expect(
        markers.where(
          (TimeMarker marker) =>
              marker.attributes['brainstory.artifactStatus'] == 'pending',
        ),
        isEmpty,
      );
    },
  );

  test(
    'spectral features node creates a CSV-ready feature table from PSD input',
    () async {
      final Dataset dataset = Dataset('features', label: 'Features');
      dataset.spectrum = FrequencySpectrumData(
        frequencies: const <double>[1, 3, 5, 7, 10, 20, 45],
        power: const <double>[1, 2, 3, 4, 5, 6, 7],
        source: 'synthetic_psd',
      );

      await SpectralFeaturesNodeType().run(dataset, <String, dynamic>{
        'powerFeatures': <String, dynamic>{
          'total_power': true,
          'delta_power': true,
          'theta_power': true,
          'alpha_power': true,
          'beta_power': true,
          'gamma_power': true,
        },
        'ratioFeatures': <String, dynamic>{
          'theta_alpha_ratio': true,
          'theta_beta_ratio': false,
          'alpha_beta_ratio': true,
          'delta_beta_ratio': false,
        },
      });

      final FeatureTableData? table = dataset.featureTable;
      expect(table, isNotNull);
      expect(table!.rows, hasLength(1));
      expect(
        table.columns,
        containsAll(<String>[
          'dataset',
          'total_power',
          'delta_power',
          'theta_power',
          'alpha_power',
          'beta_power',
          'gamma_power',
          'theta_alpha_ratio',
          'alpha_beta_ratio',
        ]),
      );
      expect(table.rows.first['dataset'], 'Features');
      expect(table.rows.first['delta_power'], '3.000000');
      expect(table.rows.first['theta_power'], '7.000000');
      expect(table.rows.first['alpha_power'], '5.000000');
      expect(table.rows.first['beta_power'], '6.000000');
      expect(table.rows.first['gamma_power'], '7.000000');
      expect(table.rows.first['theta_alpha_ratio'], '1.400000');
      expect(table.toCsv(), contains('theta_alpha_ratio'));
      expect(table.toCsv(), contains('Features'));
    },
  );

  test(
    'amplitude features node creates a CSV-ready feature table from time-domain input',
    () async {
      final Dataset dataset = Dataset('amplitude-features', label: 'Amplitude');
      dataset.timeSeries = TimeSeriesData(
        samples: const <double>[0.0, 1.0, 3.0, 2.0, 1.0],
        sampleRate: 1000.0,
        source: 'synthetic_signal',
      );

      await AmplitudeFeaturesNodeType().run(dataset, <String, dynamic>{
        'amplitudeFeatures': <String, dynamic>{
          'peak_amplitude': true,
          'peak_latency': true,
          'auc': true,
          'variance': true,
        },
      });

      final FeatureTableData? table = dataset.featureTable;
      expect(table, isNotNull);
      expect(table!.rows, hasLength(1));
      expect(
        table.columns,
        containsAll(<String>[
          'dataset',
          'peak_amplitude',
          'peak_latency_ms',
          'auc',
          'variance',
        ]),
      );
      expect(table.rows.first['dataset'], 'Amplitude');
      expect(table.rows.first['peak_amplitude'], '3.000000');
      expect(table.rows.first['peak_latency_ms'], '2.000000');
      expect(table.toCsv(), contains('peak_amplitude'));
    },
  );

  test(
    'machine learning placeholder nodes keep their category and params contract',
    () async {
      final Dataset dataset = Dataset('ml', label: 'ML');

      await KMeansNodeType().run(dataset, <String, dynamic>{
        'clusterCount': 5,
        'featureSource': 'segment_rms',
      });
      await CNNNodeType().run(dataset, <String, dynamic>{
        'architecture': 'artifact_detection',
        'outputMode': 'probabilities',
      });

      expect(KMeansNodeType().category, NodeCategory.machineLearning);
      expect(CNNNodeType().category, NodeCategory.machineLearning);
      expect(
        dataset.ram['machineLearning.kmeans.params'],
        isA<Map<String, dynamic>>(),
      );
      expect(
        dataset.ram['machineLearning.cnn.params'],
        isA<Map<String, dynamic>>(),
      );
    },
  );

  test('bridge detector defaults to two-second epochs every ten seconds', () {
    final BridgeDetectorNodeType node = BridgeDetectorNodeType();

    expect(node.defaultParams['epochSeconds'], 2.0);
    expect(node.defaultParams['intervalSeconds'], 10.0);
    expect(node.defaultParams['normalizeByDistance'], isFalse);
  });

  test('bridge detection rejects an outdated packaged Rust result', () {
    expect(
      () => NativeBridgeDetectionResult.fromJson(<String, dynamic>{
        'epochSampleCount': 10,
        'intervalSampleCount': 20,
        'epochStarts': <int>[0],
        'epochEnds': <int>[10],
        'values': <List<double>>[
          <double>[1],
        ],
        'electricalDistances': <List<double>>[
          <double>[0.1],
        ],
        'distanceNormalizedPairs': <bool>[false],
      }),
      throwsA(isA<StateError>()),
    );
  });

  test('bridge detection artifact preserves upper-triangle epoch values', () {
    const BridgeDetectionData result = BridgeDetectionData(
      channelLabels: <String>['Fz', 'Cz', 'Pz'],
      epochSampleCount: 1000,
      intervalSampleCount: 5000,
      sampleRate: 500,
      frames: <BridgeEpochFrameData>[
        BridgeEpochFrameData(
          epochIndex: 0,
          startSample: 0,
          endSampleExclusive: 1000,
          pairValues: <double>[1.0, 2.0, 3.0],
          pairElectricalDistances: <double>[0.5, 0.25, 0.125],
        ),
      ],
      distanceNormalizedPairs: <bool>[true, true, false],
      electricalDistanceScale: 20,
      distributionElectricalDistances: <double>[0.1, 0.15, 0.2],
      distributionCounts: <double>[1, 3, 1],
      distributionPeak: 0.15,
      electricalDistanceCutoff: 0.2,
      pairBelowCutoffFractions: <double>[0.75, 0.25, 0],
      bridgedPairs: <bool>[true, false, false],
      channelCoordinates: <String, ChannelCoordinate>{
        'Fz': ChannelCoordinate(label: 'Fz', x: 0, y: 0.5, z: 0.8),
        'Cz': ChannelCoordinate(label: 'Cz', x: 0, y: 0, z: 1),
      },
    );

    final BridgeDetectionData restored = BridgeDetectionData.fromJson(
      result.toJson(),
    );
    expect(restored.pairCount, 3);
    expect(restored.valueCount, 3);
    expect(restored.epochSeconds, 2);
    expect(restored.intervalSeconds, 10);
    expect(restored.frames.single.pairValues, <double>[1.0, 2.0, 3.0]);
    expect(restored.frames.single.pairElectricalDistances, <double>[
      0.5,
      0.25,
      0.125,
    ]);
    expect(restored.distanceNormalizedPairs, <bool>[true, true, false]);
    expect(restored.electricalDistanceScale, 20);
    expect(restored.distributionElectricalDistances, <double>[0.1, 0.15, 0.2]);
    expect(restored.distributionCounts, <double>[1, 3, 1]);
    expect(restored.distributionPeak, 0.15);
    expect(restored.electricalDistanceCutoff, 0.2);
    expect(restored.pairBelowCutoffFractions, <double>[0.75, 0.25, 0]);
    expect(restored.bridgedPairs, <bool>[true, false, false]);
    expect(restored.channelCoordinates.keys, containsAll(<String>['Fz', 'Cz']));
    expect(restored.channelCoordinates['Fz']?.y, 0.5);
  });

  test(
    'time marker defaults to all channels when no explicit mask is stored',
    () {
      const TimeMarker marker = TimeMarker(
        onsetMicros: 0,
        label: 'blink',
        markerType: MarkerType.artifact,
      );

      expect(marker.applicableChannels(4), <int>[1, 1, 1, 1]);
    },
  );

  test('marker change serializes add/remove/change rows', () {
    final MarkerChange change = MarkerChange(
      rows: <MarkerChangeEntry>[
        const MarkerChangeEntry(
          dataset: 'example.edf[#2]',
          changeType: MarkerChangeType.add,
          newLabel: 'blink',
          newOnsetMicros: 1250000,
          newDurationMicros: 180000,
        ),
        const MarkerChangeEntry(
          dataset: 'example.edf[#3]',
          changeType: MarkerChangeType.remove,
          oldLabel: 'artifact',
          oldOnsetMicros: 500000,
          oldDurationMicros: 40000,
        ),
        const MarkerChangeEntry(
          dataset: 'example.edf[#4]',
          changeType: MarkerChangeType.change,
          oldLabel: 'blink',
          oldOnsetMicros: 1000,
          oldDurationMicros: 2000,
          newLabel: 'saccade_vertical',
          newOnsetMicros: 1500,
          newDurationMicros: 2200,
        ),
      ],
    );

    final MarkerChange decoded = MarkerChange.fromJson(change.toJson());

    expect(decoded.rows, hasLength(3));
    expect(decoded.rows[0].changeType, MarkerChangeType.add);
    expect(decoded.rows[0].oldLabel, isNull);
    expect(decoded.rows[1].newLabel, isNull);
    expect(decoded.rows[2].newLabel, 'saccade_vertical');
  });

  test('node model starts with an empty marker change table', () {
    final NodeModel node = NodeModel(
      id: 'node-1',
      type: ImportNodeType(),
      position: Offset.zero,
      params: <String, dynamic>{},
    );

    expect(node.markerChange.isEmpty, isTrue);
    expect(node.markerChange.rows, isEmpty);
  });
}

class _RecordingNodeType extends NodeType {
  _RecordingNodeType(this.title, this.order);

  @override
  final String title;
  final List<String> order;

  @override
  Map<String, dynamic> get defaultParams => <String, dynamic>{};

  @override
  List<PortSpec> get inputs => const <PortSpec>[
    PortSpec(name: 'signal', type: PortType.signal),
  ];

  @override
  List<PortSpec> get outputs => const <PortSpec>[
    PortSpec(name: 'signal', type: PortType.signal),
  ];

  @override
  Widget buildBody(
    Map<String, dynamic> params, {
    required Map<String, Dataset> datasets,
    required void Function(void Function()) setState,
  }) => const SizedBox.shrink();

  @override
  Future<void> run(Dataset dataset, Map<String, dynamic> params) async {
    order.add(title);
  }
}

class _CancelableNodeType extends NodeType {
  @override
  String get title => 'Cancelable';

  @override
  Map<String, dynamic> get defaultParams => <String, dynamic>{};

  @override
  List<PortSpec> get inputs => const <PortSpec>[
    PortSpec(name: 'signal', type: PortType.signal),
  ];

  @override
  List<PortSpec> get outputs => const <PortSpec>[
    PortSpec(name: 'signal', type: PortType.signal),
  ];

  @override
  Widget buildBody(
    Map<String, dynamic> params, {
    required Map<String, Dataset> datasets,
    required void Function(void Function()) setState,
  }) => const SizedBox.shrink();

  @override
  Future<void> run(Dataset dataset, Map<String, dynamic> params) async {}

  @override
  Future<void> runChunked(
    Dataset dataset,
    Map<String, dynamic> params,
    NodeExecutionContext context,
  ) async {
    for (int index = 0; index < 1000; index++) {
      await context.yieldIfNeeded();
    }
  }
}

Map<String, dynamic> _testConnection(NodeModel parent, NodeModel child) =>
    <String, dynamic>{
      'fromNode': parent.id,
      'fromPort': 0,
      'toNode': child.id,
      'toPort': 0,
    };

double _singleFrequencyPower(
  List<double> samples,
  double sampleRate,
  double frequency,
) {
  final int start = samples.length ~/ 2;
  double real = 0.0;
  double imaginary = 0.0;
  for (int i = start; i < samples.length; i++) {
    final double phase = 2 * math.pi * frequency * i / sampleRate;
    real += samples[i] * math.cos(phase);
    imaginary -= samples[i] * math.sin(phase);
  }
  final int count = samples.length - start;
  return (real * real + imaginary * imaginary) / (count * count);
}
