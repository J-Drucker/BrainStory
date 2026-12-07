import 'dart:math' as math;

import 'package:brainstory_gui/model/data_artifacts.dart';
import 'package:brainstory_gui/model/dataset.dart';
import 'package:brainstory_gui/nodes/multimodal_nodes.dart';
import 'package:brainstory_gui/nodes/node_registry.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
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
}
