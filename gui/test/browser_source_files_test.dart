import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:brainstory_gui/platform/browser_source_files.dart';
import 'package:brainstory_gui/platform/file_readers_web.dart';

void main() {
  tearDown(browserSourceFiles.clear);

  test(
    'relative companion paths resolve before ambiguous basename fallback',
    () {
      final root = registerBrowserSourceFiles({
        'one/data.eeg': Uint8List.fromList([1]),
        'two/data.eeg': Uint8List.fromList([2]),
      });
      expect(findBrowserSourceFile('$root/one/../two/data.eeg'), [2]);
      expect(findBrowserSourceFile('$root/one/./data.eeg'), [1]);
    },
  );

  test('browser companion files are read from their selected group', () async {
    final String root = registerBrowserSourceFiles(<String, Uint8List>{
      'recording.eeg': Uint8List.fromList(<int>[1, 2, 3]),
      'recording.vmrk': Uint8List.fromList('markers'.codeUnits),
    });
    expect(await readBytesFromPath('$root/recording.eeg'), <int>[1, 2, 3]);
    expect(await readBytesFromPath('$root/header/path/RECORDING.EEG'), <int>[
      1,
      2,
      3,
    ]);
    expect(await readTextFromPath('$root/recording.vmrk'), 'markers');
    await expectLater(
      readBytesFromPath('$root/missing.eeg'),
      throwsFormatException,
    );
  });
}
