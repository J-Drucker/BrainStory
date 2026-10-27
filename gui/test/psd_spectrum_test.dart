import 'dart:math' as math;

import 'package:brainstory_gui/model/data_artifacts.dart';
import 'package:brainstory_gui/nodes/psd_node.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('PSD is invariant to a constant signal offset', () {
    const double sampleRate = 256.0;
    final List<double> centered = List<double>.generate(
      256,
      (int index) => math.sin(2 * math.pi * 12.0 * index / sampleRate),
    );
    final List<double> offset = centered
        .map((double sample) => sample + 10000.0)
        .toList(growable: false);

    final SpectrumResult centeredSpectrum = computeSpectrum(
      centered,
      sampleRate: sampleRate,
      fLow: 1.0,
      fHigh: 40.0,
      averageSegments: true,
    );
    final SpectrumResult offsetSpectrum = computeSpectrum(
      offset,
      sampleRate: sampleRate,
      fLow: 1.0,
      fHigh: 40.0,
      averageSegments: true,
    );

    expect(offsetSpectrum.freqs, centeredSpectrum.freqs);
    for (int index = 0; index < centeredSpectrum.power.length; index++) {
      expect(
        offsetSpectrum.power[index],
        closeTo(centeredSpectrum.power[index], 1.0e-8),
      );
    }
  });

  test('segmented PSD performs one FFT across each complete segment', () {
    const double sampleRate = 256.0;
    final SegmentedTimeSeriesData segmented = SegmentedTimeSeriesData(
      segments: <SignalSegmentData>[
        SignalSegmentData(
          label: 'window',
          startSeconds: 0,
          stopSeconds: 2,
          channelSamples: <List<double>>[
            List<double>.generate(
              512,
              (int index) => math.sin(2 * math.pi * 12.0 * index / sampleRate),
            ),
          ],
        ),
      ],
      sampleRate: sampleRate,
      channelLabels: const <String>['Cz'],
      source: 'test',
    );

    final SpectrumResult spectrum = computeSegmentedSpectrum(
      segmented,
      fLow: 1,
      fHigh: 40,
    );

    expect(spectrum.segmentCount, 1);
    expect(spectrum.segmentPowers, hasLength(1));
    expect(spectrum.freqs[1] - spectrum.freqs[0], closeTo(0.5, 1.0e-12));
  });
}
