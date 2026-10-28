import 'dart:math' as math;

import 'package:brainstory_gui/model/data_artifacts.dart';
import 'package:brainstory_gui/model/dataset.dart';
import 'package:brainstory_gui/nodes/psd_node.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('PSD overlap default is identical in defaults and parameter setup', () {
    final PSDNodeType node = PSDNodeType();
    final Map<String, dynamic> params = <String, dynamic>{};

    node.buildBody(
      params,
      datasets: const <String, Dataset>{},
      setState: (void Function() callback) => callback(),
    );

    expect(
      node.defaultParams['windowOverlapPercent'],
      PSDNodeType.defaultWindowOverlapPercent,
    );
    expect(
      params['windowOverlapPercent'],
      PSDNodeType.defaultWindowOverlapPercent,
    );
  });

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

  test('PSD window modes prepare samples according to their labels', () {
    const List<double> samples = <double>[1, 2, 3, 4];

    expect(preparePsdSamples(samples, windowing: 'none'), samples);
    expect(preparePsdSamples(samples, windowing: 'unweighted'), <double>[
      -1.5,
      -0.5,
      0.5,
      1.5,
    ]);

    final List<double> hamming = preparePsdSamples(
      samples,
      windowing: 'hamming',
    );
    expect(hamming, isNot(equals(samples)));
    expect(hamming[0].abs(), lessThan(hamming[1].abs()));
    const List<double> equalMagnitude = <double>[1, -1, 1, -1];
    final List<double> normalizedHamming = preparePsdSamples(
      equalMagnitude,
      windowing: 'hamming',
    );
    final double windowedEnergy = normalizedHamming.fold<double>(
      0,
      (double sum, double value) => sum + value * value,
    );
    final List<double> centered = preparePsdSamples(
      equalMagnitude,
      windowing: 'unweighted',
    );
    final double centeredEnergy = centered.fold<double>(
      0,
      (double sum, double value) => sum + value * value,
    );
    expect(windowedEnergy, closeTo(centeredEnergy, 1.0e-12));
  });

  test('PSD node applies its selected window mode', () async {
    final Dataset dataset = Dataset('window-test', label: 'Window test');
    dataset.segmentedTimeSeries = SegmentedTimeSeriesData(
      segments: <SignalSegmentData>[
        SignalSegmentData(
          label: 'window',
          startSeconds: 0,
          stopSeconds: 1,
          channelSamples: <List<double>>[
            List<double>.generate(128, (int index) => 10 + index / 128),
          ],
        ),
      ],
      sampleRate: 128,
      channelLabels: const <String>['Cz'],
      source: 'test',
    );

    await PSDNodeType().run(dataset, <String, dynamic>{
      'fLow': 1.0,
      'fHigh': 40.0,
      'windowing': 'none',
      'useParentSegments': true,
    });
    final List<double> none = List<double>.from(dataset.spectrum!.power);
    await PSDNodeType().run(dataset, <String, dynamic>{
      'fLow': 1.0,
      'fHigh': 40.0,
      'windowing': 'hamming',
      'useParentSegments': true,
    });

    expect(dataset.spectrum!.power, isNot(equals(none)));
  });
}
