import 'dart:convert';
import 'dart:io';

import 'package:brainstory_gui/platform/node_snapshot_codec.dart';
import 'package:brainstory_gui/platform/node_snapshot_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:brainstory_gui/model/dataset.dart';
import 'package:brainstory_gui/model/dataset_state.dart';
import 'package:brainstory_gui/nodes/import_node.dart';
import 'package:brainstory_gui/ui/canvas_logic.dart';

void main() {
  testWidgets('persistence shows why saving is blocked inside the dialog', (
    tester,
  ) async {
    final logic = CanvasLogic();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () =>
                  logic.showMemoryManagerDialog(context, update: () {}),
              child: const Text('Open persistence'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open persistence'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save all RAM to disk and purge RAM'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text(
          'Save this project as a BST before saving artifacts to disk.',
        ),
      ),
      findsOneWidget,
    );
    expect(find.text('Save project'), findsOneWidget);
  });

  testWidgets('stale nodes never offer old disk output instead of running', (
    tester,
  ) async {
    final logic = CanvasLogic();
    final dataset = Dataset('stale-cache-dataset');
    logic.datasets[dataset.id] = dataset;
    logic.addNode(ImportNodeType());
    final node = logic.nodes.single;
    node.datasetStates[dataset.id] = DatasetState.stale;
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (value) {
            context = value;
            return const SizedBox();
          },
        ),
      ),
    );
    await tester.runAsync(() async {
      await saveNodeSnapshotJson(
        nodeId: node.id,
        datasetId: dataset.id,
        jsonPayload: '{"datasetLabel":"old output"}',
      );
      try {
        final loaded = await logic.promptLoadFromDiskInsteadOfRun(
          context: context,
          node: node,
          datasetIds: {dataset.id},
          update: () {},
        );
        expect(loaded, isFalse);
        expect(node.datasetStates[dataset.id], DatasetState.stale);
      } finally {
        await deleteNodeSnapshotFromDisk(
          nodeId: node.id,
          datasetId: dataset.id,
        );
      }
    });
    expect(find.text('Load from disk instead?'), findsNothing);
  });
  test(
    'artifact-only snapshots encode and decode without continuous data',
    () async {
      final payload = <String, dynamic>{
        'datasetLabel': 'spectra only',
        'spectrum': <String, dynamic>{
          'frequencies': [1.0, 2.0],
          'power': [3.0, 4.0],
          'segmentPowers': List.generate(10000, (_) => [3.0, 4.0]),
          'segments': <dynamic>[],
        },
      };
      final decoded = await decodeNodeSnapshotJson(
        await encodeNodeSnapshotJson(payload),
      );
      expect(decoded.timeSeries, isNull);
      expect(decoded.datasetLabel, 'spectra only');
      expect(decoded.spectrum!.segmentPowers, hasLength(10000));
      expect(decoded.spectrum!.power, [3.0, 4.0]);
    },
  );

  test('malformed snapshot decoding reports an error', () async {
    await expectLater(decodeNodeSnapshotJson('{broken'), throwsFormatException);
  });
  test(
    'large time-series snapshots encode in a compatible JSON shape',
    () async {
      final List<List<double>> channels = <List<double>>[
        List<double>.generate(10000, (int index) => index * 0.25),
        List<double>.generate(10000, (int index) => -index * 0.5),
      ];
      final Map<String, dynamic> snapshot = <String, dynamic>{
        'datasetLabel': 'large ICA',
        'timeSeries': <String, dynamic>{
          'samples': const <double>[],
          'channelSamples': channels,
          'sampleRate': 256.0,
          'channelLabels': <String>['IC 1', 'IC 2'],
          'markers': const <dynamic>[],
          'factors': const <dynamic>[],
          'source': 'ICA',
        },
      };

      final String encoded = await encodeNodeSnapshotJson(snapshot);
      final Map<String, dynamic> decoded = Map<String, dynamic>.from(
        jsonDecode(encoded) as Map,
      );
      final Map<String, dynamic> timeSeries = Map<String, dynamic>.from(
        decoded['timeSeries'] as Map,
      );
      final List<dynamic> restored =
          timeSeries['channelSamples'] as List<dynamic>;

      expect(restored, hasLength(2));
      expect((restored[0] as List<dynamic>)[9999], 2499.75);
      expect((restored[1] as List<dynamic>)[9999], -4999.5);
      expect(timeSeries['sampleRate'], 256.0);
      expect(
        (snapshot['timeSeries'] as Map<String, dynamic>)['channelSamples'],
        same(channels),
      );
    },
  );

  test(
    'disk snapshots are compressed and round trip through the store',
    () async {
      final String nonce = DateTime.now().microsecondsSinceEpoch.toString();
      final String nodeId = 'snapshot-codec-test-$nonce';
      const String datasetId = 'dataset';
      final String payload = jsonEncode(<String, dynamic>{
        'values': List<double>.filled(20000, 12.5),
      });
      String? path;
      try {
        path = await saveNodeSnapshotJson(
          nodeId: nodeId,
          datasetId: datasetId,
          jsonPayload: payload,
        );
        expect(path, endsWith('.json.gz'));
        expect(
          await File(path).length(),
          lessThan(utf8.encode(payload).length),
        );
        expect(
          await loadNodeSnapshotJson(nodeId: nodeId, datasetId: datasetId),
          payload,
        );
        const String replacement = '{"values":[42]}';
        expect(
          await saveNodeSnapshotJson(
            nodeId: nodeId,
            datasetId: datasetId,
            jsonPayload: replacement,
          ),
          path,
        );
        expect(
          await loadNodeSnapshotJson(nodeId: nodeId, datasetId: datasetId),
          replacement,
        );
        expect(
          await File(path).parent
              .list()
              .where(
                (entry) =>
                    entry is Directory && entry.path.contains('.snapshot-'),
              )
              .toList(),
          isEmpty,
        );
      } finally {
        await deleteNodeSnapshotFromDisk(nodeId: nodeId, datasetId: datasetId);
      }
    },
  );
}
