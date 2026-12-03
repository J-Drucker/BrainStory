import 'package:brainstory_gui/model/data_artifacts.dart';
import 'package:brainstory_gui/model/dataset.dart';
import 'package:brainstory_gui/nodes/segmentation_node.dart';
import 'package:brainstory_gui/nodes/import_node.dart';
import 'package:brainstory_gui/model/node.dart';
import 'package:brainstory_gui/model/dataset_state.dart';
import 'package:brainstory_gui/ui/canvas_logic.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  Dataset recording() => Dataset('nested')
    ..timeSeries = TimeSeriesData(
      channelSamples: <List<double>>[
        List<double>.generate(100, (int i) => i.toDouble()),
      ],
      sampleRate: 10,
      channelLabels: const <String>['Pz'],
      markers: const <TimeMarker>[
        TimeMarker(
          onsetMicros: 1000000,
          durationMicros: 3000000,
          label: 'A',
          markerType: MarkerType.window,
        ),
        TimeMarker(
          onsetMicros: 6000000,
          durationMicros: 3000000,
          label: 'A',
          markerType: MarkerType.window,
        ),
        TimeMarker(onsetMicros: 2000000, label: 'target'),
        TimeMarker(onsetMicros: 5000000, label: 'target'),
        TimeMarker(onsetMicros: 7000000, label: 'target'),
        TimeMarker(onsetMicros: 8900000, label: 'target'),
      ],
    );

  Future<void> blocks(Dataset dataset, {bool concatenate = false}) =>
      SegmentationNodeType().run(dataset, <String, dynamic>{
        'mode': 'blocks',
        'includedMarkers': <String, dynamic>{'window|A': true},
        'blockConcatenate': concatenate,
      });

  test(
    'daughter events stay inside parent blocks and preserve anchors',
    () async {
      final Dataset dataset = recording();
      await blocks(dataset);
      await SegmentationNodeType().run(dataset, <String, dynamic>{
        '_hasSegmentInput': true,
        'mode': 'events',
        'includedMarkers': <String, dynamic>{'event|target': true},
        'eventWindowStartMs': -200,
        'eventWindowStopMs': 500,
        'eventApplyBaseline': false,
      });
      final List<SignalSegmentData> children =
          dataset.segmentedTimeSeries!.segments;
      expect(
        children.map((SignalSegmentData s) => s.anchorTimeSeconds),
        <double>[2, 7],
      );
      expect(children.map((SignalSegmentData s) => s.startSeconds), <double>[
        1.8,
        6.8,
      ]);
      expect(children.first.primaryChannel, <double>[
        18,
        19,
        20,
        21,
        22,
        23,
        24,
      ]);
      expect(children.first.sourceSampleSpans, <List<int>>[
        <int>[18, 25],
      ]);
    },
  );

  test(
    'daughter windows restart per parent and retain processed parent samples',
    () async {
      final Dataset dataset = recording();
      await blocks(dataset);
      final SegmentedTimeSeriesData parents = dataset.segmentedTimeSeries!;
      dataset.segmentedTimeSeries = parents.copyWith(
        segments: parents.segments
            .map(
              (SignalSegmentData s) => s.copyWith(
                channelSamples: parents
                    .channelSamplesForSegment(s)
                    .map(
                      (List<double> c) => c.map((double v) => v - 10).toList(),
                    )
                    .toList(),
                clearSourceWindow: true,
              ),
            )
            .toList(),
      );
      await SegmentationNodeType().run(dataset, <String, dynamic>{
        '_hasSegmentInput': true,
        'mode': 'equal_windows',
        'equalWindowWidthMs': 2000,
      });
      final List<SignalSegmentData> children =
          dataset.segmentedTimeSeries!.segments;
      expect(children, hasLength(2));
      expect(children.map((SignalSegmentData s) => s.startSeconds), <double>[
        1,
        6,
      ]);
      expect(children.map((SignalSegmentData s) => s.label), <String>[
        'A',
        'A',
      ]);
      expect(children.first.primaryChannel.first, 0);
      expect(children.first.primaryChannel.last, 19);
    },
  );

  test(
    'concatenated parent retains original event timing after serialization',
    () async {
      final Dataset dataset = recording();
      await blocks(dataset, concatenate: true);
      dataset.segmentedTimeSeries = SegmentedTimeSeriesData.fromJson(
        dataset.segmentedTimeSeries!.toJson(),
      );
      await SegmentationNodeType().run(dataset, <String, dynamic>{
        '_hasSegmentInput': true,
        'mode': 'events',
        'includedMarkers': <String, dynamic>{'event|target': true},
        'eventWindowStartMs': -200,
        'eventWindowStopMs': 500,
      });
      final List<SignalSegmentData> children =
          dataset.segmentedTimeSeries!.segments;
      expect(
        children.map((SignalSegmentData s) => s.anchorTimeSeconds),
        <double>[2, 7],
      );
      expect(children.last.startSeconds, 6.8);
      expect(children.last.primaryChannel[2], closeTo(1.5, 1e-10));
    },
  );

  test(
    'empty parent segments produce no windows; overlap stays within parents',
    () async {
      final Dataset dataset = recording();
      await blocks(dataset);
      await SegmentationNodeType().run(dataset, <String, dynamic>{
        '_hasSegmentInput': true,
        'mode': 'equal_windows',
        'equalWindowWidthMs': 2000,
        'equalWindowOverlapPercent': 50,
      });
      expect(dataset.segmentedTimeSeries!.segmentCount, 4);
      dataset.segmentedTimeSeries = dataset.segmentedTimeSeries!.copyWith(
        segments: <SignalSegmentData>[],
      );
      await SegmentationNodeType().run(dataset, <String, dynamic>{
        '_hasSegmentInput': true,
        'mode': 'equal_windows',
      });
      expect(dataset.segmentedTimeSeries!.segments, isEmpty);
    },
  );

  test('daughter blocks and inversion are bounded by each parent', () async {
    for (final bool invert in <bool>[false, true]) {
      final Dataset dataset = recording();
      dataset.timeSeries = dataset.timeSeries!.copyWith(
        markers: <TimeMarker>[
          ...dataset.timeSeries!.markers,
          const TimeMarker(
            onsetMicros: 3000000,
            durationMicros: 4000000,
            label: 'inner',
            markerType: MarkerType.window,
          ),
        ],
      );
      await blocks(dataset);
      await SegmentationNodeType().run(dataset, <String, dynamic>{
        '_hasSegmentInput': true,
        'mode': 'blocks',
        'blockInvert': invert,
        'includedMarkers': <String, dynamic>{'window|inner': true},
      });
      final List<SignalSegmentData> children =
          dataset.segmentedTimeSeries!.segments;
      expect(
        children.map((SignalSegmentData s) => s.startSeconds),
        invert ? <double>[1, 7] : <double>[3, 6],
      );
      expect(
        children.map((SignalSegmentData s) => s.stopSeconds),
        invert ? <double>[3, 9] : <double>[4, 7],
      );
    }
  });

  test(
    'connected daughter runs and reruns against parent segments without a window generator',
    () async {
      final CanvasLogic logic = CanvasLogic();
      final Dataset dataset = recording();
      logic.datasets[dataset.id] = dataset;
      logic.addNode(ImportNodeType());
      logic.addNode(SegmentationNodeType());
      logic.addNode(SegmentationNodeType());
      final NodeModel input = logic.nodes[0];
      final NodeModel parent = logic.nodes[1];
      final NodeModel daughter = logic.nodes[2];
      input.datasetStates[dataset.id] = DatasetState.done;
      parent.params.addAll(<String, dynamic>{
        'mode': 'blocks',
        'includedMarkers': <String, dynamic>{'window|A': true},
      });
      daughter.params.addAll(<String, dynamic>{
        'mode': 'equal_windows',
        'equalWindowWidthMs': 2000,
      });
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
          'toPort': 2,
        },
      ]);
      await logic.runFromStart(daughter.id, datasetIds: <String>{dataset.id});
      expect(dataset.segmentedTimeSeries!.segmentCount, 2);
      expect(logic.nodes, hasLength(3));
      daughter.params['equalWindowWidthMs'] = 1000;
      daughter.datasetStates[dataset.id] = DatasetState.stale;
      await logic.runFromStart(daughter.id, datasetIds: <String>{dataset.id});
      expect(dataset.segmentedTimeSeries!.segmentCount, 6);
      expect(
        dataset.segmentedTimeSeries!.segments.map(
          (SignalSegmentData s) => s.startSeconds,
        ),
        <double>[1, 2, 3, 6, 7, 8],
      );
    },
  );
}
