import 'package:flutter_test/flutter_test.dart';
import 'package:brainstory_gui/model/dataset.dart';
import 'package:brainstory_gui/model/data_artifacts.dart';
import 'package:brainstory_gui/nodes/resample_node.dart';
import 'package:brainstory_gui/nodes/realign_node.dart';
import 'package:brainstory_gui/nodes/psd_average_node.dart';
import 'package:brainstory_gui/platform/file_save_resolve.dart';

void main() {
  String exportPath(String path, {String directory = ''}) =>
      resolveGenericExportFilePath(
        datasetPath: path,
        outputDirectory: directory,
        filenameSuffix: '_out',
        suggestedBaseName: 'Signal',
        fileExtension: 'csv',
      );

  test('export preserves POSIX, root, Windows, and output directory paths', () {
    expect(exportPath('/Users/me/data.eeg'), '/Users/me/data_out.csv');
    expect(exportPath('/data.eeg'), '/data_out.csv');
    expect(exportPath(r'C:\data\signal.eeg'), r'C:\data\signal_out.csv');
    expect(
      exportPath('', directory: '/tmp/results/'),
      '/tmp/results/Signal_out.csv',
    );
    expect(exportPath('', directory: '/'), '/Signal_out.csv');
    expect(
      exportPath('', directory: 'C:\\results\\'),
      'C:\\results\\Signal_out.csv',
    );
  });

  test(
    'resampling refuses invalid rates without relabeling unchanged data',
    () async {
      for (final rate in [0.0, -1.0, double.nan, double.infinity]) {
        final dataset = Dataset('resample')
          ..timeSeries = TimeSeriesData(
            sampleRate: 100,
            channelSamples: [
              [1, 2, 3],
            ],
          );
        final original = dataset.timeSeries;
        await expectLater(
          ResampleNodeType().run(dataset, {'newSampleRate': rate}),
          throwsArgumentError,
        );
        expect(dataset.timeSeries, same(original));
      }
    },
  );

  test('averaging spectra retains segment labels and timing', () async {
    const info = FrequencySpectrumSegmentInfo(
      label: 'rare',
      startSeconds: 2,
      stopSeconds: 3,
    );
    final dataset = Dataset('spectra')
      ..spectrum = const FrequencySpectrumData(
        frequencies: [1, 2],
        power: [1, 2],
        segmentPowers: [
          [1, 2],
          [3, 4],
        ],
        segments: [info, info],
        segmentCount: 2,
      );
    await PSDAverageNodeType().run(dataset, {});
    expect(dataset.spectrum!.power, [2, 3]);
    expect(dataset.spectrum!.segments, [info, info]);
  });

  test('realigning flat segments does not arbitrarily shift them', () async {
    final dataset = Dataset('flat')
      ..segmentedTimeSeries = const SegmentedTimeSeriesData(
        sampleRate: 100,
        segments: [
          SignalSegmentData(
            channelSamples: [
              [0, 0, 0, 0],
            ],
            startSeconds: 0,
            stopSeconds: .04,
          ),
          SignalSegmentData(
            channelSamples: [
              [0, 0, 0, 0],
            ],
            startSeconds: 1,
            stopSeconds: 1.04,
          ),
        ],
      );
    await RealignNodeType().run(dataset, {
      'upsampleRateHz': 200.0,
      'maxShiftMs': 5.0,
    });
    expect(
      dataset.segmentedTimeSeries!.segments.map((s) => s.appliedShiftMs),
      everyElement(0.0),
    );
  });
}
