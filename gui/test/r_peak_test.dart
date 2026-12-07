import 'dart:math' as math;

import 'package:brainstory_gui/model/data_artifacts.dart';
import 'package:brainstory_gui/model/dataset.dart';
import 'package:brainstory_gui/nodes/multimodal_nodes.dart';
import 'package:brainstory_gui/nodes/node_registry.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:brainstory_gui/ui/canvas_logic.dart';

void main() {
  testWidgets('Detect R Peaks appears in the actual node sidebar', (
    tester,
  ) async {
    final logic = CanvasLogic();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: logic.sidebar(width: 300, update: () {})),
      ),
    );
    await tester.scrollUntilVisible(find.text('Multimodal'), 250);
    expect(find.text('Multimodal'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('+ Detect R Peaks'), 75);
    await tester.pumpAndSettle();
    await tester.tap(find.text('+ Detect R Peaks'));
    expect(logic.nodes.single.type, isA<DetectPeaksNodeType>());
  });
  test(
    'R-peak node is visible and preserves signal and existing markers',
    () async {
      expect(
        NodeRegistry.entries.any(
          (entry) => entry.visible && entry.create() is DetectPeaksNodeType,
        ),
        isTrue,
      );
      const rate = 250.0;
      const centers = [200, 450, 720, 966, 1220, 1500, 1730];
      for (final polarity in [1, -1]) {
        final samples = List<double>.generate(1950, (i) {
          double value = .15 * math.sin(i / 110);
          for (final center in centers) {
            value +=
                polarity *
                (math.exp(-math.pow((i - center) / 4, 2) / 2) +
                    .36 * math.exp(-math.pow((i - center - 65) / 14, 2) / 2));
          }
          return value;
        });
        final dataset = Dataset('ecg')
          ..timeSeries = TimeSeriesData(
            sampleRate: rate,
            channelLabels: ['ECG1'],
            channelSamples: [samples],
            markers: [const TimeMarker(onsetMicros: 0, label: 'Start')],
          );
        await DetectPeaksNodeType().run(dataset, {});
        expect(dataset.timeSeries!.channels.single, same(samples));
        expect(dataset.timeSeries!.markers.first.label, 'Start');
        final peaks = dataset.timeSeries!.markers
            .skip(1)
            .map((marker) => marker.onsetSamples(rate))
            .toList();
        expect(peaks, hasLength(centers.length));
        for (int i = 0; i < peaks.length; i++) {
          expect(peaks[i], closeTo(centers[i], 2));
        }
      }
    },
  );

  test('flat input produces no R peaks', () {
    expect(detectRPeakSamples(List.filled(1000, 0.0), 250), isEmpty);
  });

  test(
    'template anchors stay on the same spike as polarity dominance changes',
    () {
      const centers = [100, 350, 600, 850, 1100, 1350];
      final samples = List<double>.filled(1500, 0);
      final candidates = <int>[];
      for (int i = 0; i < centers.length; i++) {
        final center = centers[i];
        final positiveDominates = i.isEven;
        for (int j = -15; j <= 20; j++) {
          samples[center + j] =
              (i == 5 ? -1 : 1) *
              ((positiveDominates ? 1.2 : .85) * math.exp(-j * j / 8) -
                  (positiveDominates ? .85 : 1.2) *
                      math.exp(-(j - 8) * (j - 8) / 8));
        }
        candidates.add(center + (positiveDominates ? 0 : 8));
      }
      final matches = alignQrsAnchors(samples, 250, candidates);
      final offset = matches.first.sample - centers.first;
      for (int i = 0; i < 5; i++) {
        expect(matches[i].accepted, isTrue);
        expect(matches[i].sample - centers[i], closeTo(offset, 1));
      }
      expect(matches.last.accepted, isFalse);
    },
  );
}
