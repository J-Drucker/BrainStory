import 'dart:typed_data';

import 'package:brainstory_gui/model/data_artifacts.dart';
import 'package:brainstory_gui/model/packed_integer_channel.dart';
import 'package:brainstory_gui/nodes/import_node.dart';
import 'package:brainstory_gui/platform/node_snapshot_codec.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'BrainVision packs channels independently and preserves snapshot samples',
    () async {
      const header = ParsedBrainVisionHeader(
        channelCount: 2,
        sampleRate: 100,
        channelLabels: ['A', 'B'],
        dataFileName: '',
        markerFileName: '',
        binaryFormat: 'INT_16',
        dataOrientation: 'MULTIPLEXED',
      );
      final data = ByteData(16);
      const codes = [-100, 31, -95, 31, -96, 31, -93, 31];
      for (int i = 0; i < codes.length; i++) {
        data.setInt16(i * 2, codes[i], Endian.little);
      }
      final expected = [
        [-100.0, -95.0, -96.0, -93.0],
        [31.0, 31.0, 31.0, 31.0],
      ];
      expect(ImportNodeType().defaultParams['bitDepth'], 'match');
      for (final auto in [false, true]) {
        final imported = parseBrainVisionEegBytes(
          data.buffer.asUint8List(),
          metadata: header,
          sourceDescription: 'test',
          markers: [],
          autoPackIntegerChannels: auto,
        );
        final series = TimeSeriesData(
          channelSamples: imported.channelSamples,
          sampleRate: header.sampleRate,
        );
        expect(series.channels, expected);
        expect(
          series.channels.cast<PackedIntegerChannel>().map((row) => row.bits),
          auto ? [3, 0] : [16, 16],
        );
        final decoded = await decodeNodeSnapshotJson(
          await encodeNodeSnapshotJson({'timeSeries': series.toJson()}),
        );
        expect(decoded.timeSeries!.channels, expected);
        expect(decoded.timeSeries!.channels.first, isA<PackedIntegerChannel>());
        expect(series.toJson(packed: false)['channelSamples'], expected);
      }
    },
  );

  test('EDF packed values agree exactly with the calibrated reader', () async {
    const path =
        '../tests/Zhao_Alex_2024-09-24_16-47-37_highpass_Segment_0.edf';
    final original = await loadDatasetSignal(path, fallbackSampleRate: 256);
    final packed = await loadDatasetSignal(
      path,
      fallbackSampleRate: 256,
      autoPackIntegerChannels: true,
    );
    expect(packed.channelSamples, original.channelSamples);
    expect(packed.samples, isA<PackedIntegerChannel>());
  });
}
