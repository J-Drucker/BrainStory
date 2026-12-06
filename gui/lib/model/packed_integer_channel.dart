import 'dart:collection';
import 'dart:convert';
import 'dart:typed_data';

/// Read-only calibrated samples backed by fixed-width unsigned code offsets.
class PackedIntegerChannel extends ListBase<double> {
  PackedIntegerChannel._(
    this.length,
    this.bits,
    this.minimum,
    this.origin,
    this.scale,
    this.baseline,
    this._bytes,
  );

  factory PackedIntegerChannel.pack(
    List<int> codes, {
    required int fileBits,
    required int fileMinimum,
    required bool auto,
    int origin = 0,
    double scale = 1,
    double baseline = 0,
  }) {
    int low = codes.isEmpty ? fileMinimum : codes.first;
    int high = low;
    for (final code in codes) {
      if (code < low) low = code;
      if (code > high) high = code;
    }
    final minimum = auto ? low : fileMinimum;
    final bits = auto ? (high - low).bitLength : fileBits;
    final bytes = Uint8List((codes.length * bits + 7) ~/ 8);
    if (bits != 0) {
      for (int i = 0; i < codes.length; i++) {
        int value = codes[i] - minimum;
        int bit = i * bits;
        int remaining = bits;
        while (remaining > 0) {
          final shift = bit % 8;
          final take = remaining < 8 - shift ? remaining : 8 - shift;
          bytes[bit ~/ 8] |= (value & ((1 << take) - 1)) << shift;
          value >>= take;
          bit += take;
          remaining -= take;
        }
      }
    }
    return PackedIntegerChannel._(
      codes.length,
      bits,
      minimum,
      origin,
      scale,
      baseline,
      bytes,
    );
  }

  @override
  final int length;
  final int bits, minimum, origin;
  final double scale, baseline;
  final Uint8List _bytes;

  @override
  set length(int value) => throw UnsupportedError('Read-only sample storage');

  @override
  void operator []=(int index, double value) =>
      throw UnsupportedError('Read-only sample storage');

  @override
  double operator [](int index) {
    RangeError.checkValidIndex(index, this);
    int bit = index * bits;
    int remaining = bits;
    int value = 0;
    while (remaining > 0) {
      final shift = bit % 8;
      final take = remaining < 8 - shift ? remaining : 8 - shift;
      value |=
          ((_bytes[bit ~/ 8] >> shift) & ((1 << take) - 1)) <<
          (bits - remaining);
      bit += take;
      remaining -= take;
    }
    return baseline + ((minimum + value - origin) * scale);
  }

  Map<String, dynamic> toPackedJson() => {
    'count': length,
    'bits': bits,
    'minimum': minimum,
    'origin': origin,
    'scale': scale,
    'baseline': baseline,
    'bytes': base64Encode(_bytes),
  };

  factory PackedIntegerChannel.fromPackedJson(Map row) {
    final count = row['count'] as int;
    final bits = row['bits'] as int;
    final bytes = base64Decode(row['bytes'] as String);
    if (count < 0 ||
        bits < 0 ||
        bits > 24 ||
        bytes.length != (count * bits + 7) ~/ 8) {
      throw const FormatException('Invalid packed integer channel');
    }
    return PackedIntegerChannel._(
      count,
      bits,
      row['minimum'] as int,
      row['origin'] as int,
      (row['scale'] as num).toDouble(),
      (row['baseline'] as num).toDouble(),
      bytes,
    );
  }
}
