import 'package:brainstory_gui/model/data_artifacts.dart';
import 'package:brainstory_gui/model/dataset.dart';
import 'package:brainstory_gui/model/dataset_artifact_snapshot.dart';
import 'package:brainstory_gui/nodes/interactive_artifact_detection_node.dart';
import 'package:brainstory_gui/nodes/edit_channels_node.dart';
import 'package:brainstory_gui/nodes/channel_coordinates_node.dart';
import 'package:brainstory_gui/nodes/eye_blinks_node.dart';
import 'package:brainstory_gui/ui/raw_signal_browser.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  TimeSeriesData signal() {
    final List<double> values = List<double>.filled(512, 0);
    for (final int start in <int>[100, 300]) {
      const List<double> shape = <double>[0, 1, 4, 7, 4, 1, 0];
      for (int i = 0; i < shape.length; i++) {
        values[start + i] = shape[i];
      }
    }
    return TimeSeriesData(
      channelSamples: <List<double>>[values, List<double>.filled(512, 0)],
      sampleRate: 100,
      channelLabels: const <String>['Fp1', 'Pz'],
      channelCoordinates: const <String, ChannelCoordinate>{
        'Fp1': ChannelCoordinate(label: 'Fp1', x: -30, y: 80, z: 20),
      },
    );
  }

  test(
    'subset changes matching while full channel topography remains available',
    () {
      ArtifactDetectionComputation compute(List<String> labels) =>
          InteractiveArtifactDetectionNodeType.recomputeDetectionsForDataset(
            datasetId: 'a',
            timeSeries: signal(),
            exemplars: const <ArtifactExemplarData>[
              ArtifactExemplarData(
                id: 'e',
                datasetId: 'a',
                label: 'blink',
                onsetMicros: 1000000,
                durationMicros: 70000,
              ),
            ],
            existingCandidates: const <ArtifactCandidateData>[],
            detectionChannelLabels: labels,
          );
      final ArtifactDetectionComputation frontal = compute(<String>['Fp1']);
      expect(frontal.candidates, isNotEmpty);
      expect(frontal.templates.first.previewChannels, hasLength(2));
      expect(frontal.templates.first.peakTopomapValues, hasLength(2));
      expect(compute(<String>['Pz']).candidates, isEmpty);
      expect(compute(<String>[]).candidates, isEmpty);
    },
  );
  test(
    'custom coordinates survive edits, detection, blink node and disk roundtrip',
    () async {
      final Dataset dataset = Dataset('a')
        ..timeSeries =
            await ChannelCoordinatesNodeType.attachMissingStandardCoordinates(
              signal(),
            );
      expect(dataset.timeSeries!.channelCoordinates['Fp1']!.x, -30);
      expect(dataset.timeSeries!.channelCoordinates, contains('Pz'));
      await EditChannelsNodeType().run(dataset, <String, dynamic>{
        'channelEditsByDataset': <String, dynamic>{
          'a': <String, dynamic>{
            'edits': <String, dynamic>{
              '0': <String, dynamic>{'rename': 'Frontal', 'sourceLabel': 'Fp1'},
            },
          },
        },
      });
      await InteractiveArtifactDetectionNodeType().run(
        dataset,
        <String, dynamic>{},
      );
      await EyeBlinksNodeType().run(dataset, <String, dynamic>{});
      final Dataset daughter = Dataset('a');
      DatasetArtifactSnapshot.fromJson(
        DatasetArtifactSnapshot.fromDataset(dataset).toJson(),
      ).applyToDataset(daughter);
      expect(daughter.timeSeries!.channelCoordinates['Frontal']!.x, -30);
      expect(daughter.timeSeries!.channelCoordinates, contains('Pz'));
    },
  );
  testWidgets(
    'channel-name click removes and restores without opening the editor',
    (WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(1600, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      ViewerDraftSaveRequest? request;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: RawSignalBrowser(
              dataset: Dataset('a')..timeSeries = signal(),
              params: <String, dynamic>{
                'interaction_mode': 'edit',
                'interactiveArtifactDetection': true,
              },
              onPersistDrafts: (ViewerDraftSaveRequest value) async {
                request = value;
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Fp1').first);
      await tester.pumpAndSettle();
      expect(find.byType(ChannelEditPanel), findsNothing);
      await tester.tap(find.text('Save as new node').first);
      await tester.pumpAndSettle();
      expect(
        (request!.channelEditConfig!['edits'] as Map)['0']['remove'],
        isTrue,
      );
      await tester.tap(find.text('Fp1').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save as new node').first);
      await tester.pumpAndSettle();
      expect(
        (request!.channelEditConfig!['edits'] as Map)['0']['remove'],
        isFalse,
      );
      await tester.tap(find.text('Detection channels').first);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilterChip, 'Pz'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Done').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save as new node').first);
      await tester.pumpAndSettle();
      expect(
        InteractiveArtifactDetectionNodeType.detectionChannelLabels(
          request!.interactiveArtifactParams!,
          'a',
        ),
        <String>['Fp1'],
      );
    },
  );
}
