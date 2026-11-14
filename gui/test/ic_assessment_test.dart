import 'dart:math' as math;
import 'package:flutter_test/flutter_test.dart';
import 'package:brainstory_gui/ui/ic_assessment.dart';

void main() {
  test('invalid sample rates fail promptly instead of hanging', () {
    for (final rate in [double.infinity, double.nan, 0.0, -1.0]) {
      expect(() => assessIc(([1.0, 2.0], rate)), throwsArgumentError);
    }
  });
  test('activity FFT spans at least a second at non-power-of-two rates', () {
    final samples = List.generate(
      3000,
      (i) => math.sin(i * .1) * (i > 1000 && i < 1200 ? 15 : 1),
    );
    final result = assessIc((samples, 300.0));
    expect(result.windowSamples, 512);
    expect(result.full, isNotEmpty);
    expect(result.active, isNotEmpty);
    expect(result.histogram, hasLength(80));
    expect(result.gaussians, isNotEmpty);
    expect(result.skewness.isFinite, isTrue);
    expect(result.kurtosis.isFinite, isTrue);
  });
  test('short recordings do not invent a one-second FFT', () {
    final result = assessIc((List.filled(40, 0.0), 256.0));
    expect(result.full, isEmpty);
    expect(result.active, isEmpty);
    expect(result.skewness, 0);
  });
}
