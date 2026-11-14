import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:fl_chart/fl_chart.dart';
import '../nodes/psd_node.dart';

class IcAssessmentData {
  IcAssessmentData(
    this.full,
    this.active,
    this.histogram,
    this.gaussians,
    this.skewness,
    this.kurtosis,
    this.windowSamples,
  );
  final List<FlSpot> full, active, histogram;
  final List<List<FlSpot>> gaussians;
  final double skewness, kurtosis;
  final int windowSamples;
}

IcAssessmentData assessIc((List<double>, double) input) {
  final (samples, rate) = input;
  if (samples.isEmpty ||
      !rate.isFinite ||
      rate <= 0 ||
      samples.any((v) => !v.isFinite)) {
    throw ArgumentError(
      'Finite component samples and a positive sample rate are required.',
    );
  }
  int fftLength = 1;
  while (fftLength < rate) {
    fftLength *= 2;
  }
  final int rmsLength = math.max(1, (rate * .2).round());
  final List<double> rms = List.filled(samples.length, 0);
  double sum = 0;
  for (int i = 0; i < samples.length; i++) {
    sum += samples[i] * samples[i];
    if (i >= rmsLength) sum -= samples[i - rmsLength] * samples[i - rmsLength];
    rms[i] = math.sqrt(math.max(0, sum / math.min(i + 1, rmsLength)));
  }
  final sorted = List<double>.from(rms)..sort();
  final threshold = sorted[((sorted.length - 1) * .95).floor()];
  final padding = (rate * .25).round();
  final List<(int, int)> intervals = [];
  for (int i = 0; i < rms.length; i++) {
    if (rms[i] <= threshold) continue;
    int start = math.max(0, i - rmsLength + 1 - padding);
    int stop = math.min(samples.length, i + 1 + padding);
    if (stop - start < fftLength) {
      final center = (start + stop) ~/ 2;
      start = math.max(
        0,
        math.min(samples.length - fftLength, center - fftLength ~/ 2),
      );
      stop = math.min(samples.length, start + fftLength);
    }
    if (intervals.isNotEmpty && start <= intervals.last.$2) {
      final last = intervals.removeLast();
      intervals.add((last.$1, math.max(stop, last.$2)));
    } else {
      intervals.add((start, stop));
    }
  }
  List<FlSpot> spectrum(List<(int, int)> ranges) {
    List<double>? powers;
    List<double> frequencies = [];
    int count = 0;
    for (final (start, stop) in ranges) {
      for (
        int s = start;
        s + fftLength <= stop;
        s += math.max(1, fftLength ~/ 2)
      ) {
        final result = computeSegmentFft(
          samples.sublist(s, s + fftLength),
          sampleRate: rate,
          fLow: 0,
          fHigh: math.min(100, rate / 2),
        );
        powers ??= List.filled(result.power.length, 0);
        frequencies = result.freqs;
        for (int j = 0; j < result.power.length; j++) {
          powers[j] += result.power[j];
        }
        count++;
      }
    }
    if (powers == null || count == 0) return [];
    return List.generate(
      powers.length,
      (i) => FlSpot(
        frequencies[i],
        10 * math.log(math.max(1e-30, powers![i] / count)) / math.ln10,
      ),
    );
  }

  final mean = samples.reduce((a, b) => a + b) / samples.length;
  double m2 = 0, m3 = 0, m4 = 0;
  for (final x in samples) {
    final d = x - mean;
    m2 += d * d;
    m3 += d * d * d;
    m4 += d * d * d * d;
  }
  m2 /= samples.length;
  m3 /= samples.length;
  m4 /= samples.length;
  final sd = math.sqrt(m2);
  final min = samples.reduce(math.min), max = samples.reduce(math.max);
  final width = max > min ? (max - min) / 80 : 1.0;
  final bins = List<double>.filled(80, 0);
  for (final x in samples) {
    bins[((x - min) / width).floor().clamp(0, 79)]++;
  }
  final histogram = List.generate(
    80,
    (i) => FlSpot(min + (i + .5) * width, bins[i] / samples.length / width),
  );
  final residual = histogram.map((p) => p.y).toList();
  final List<List<FlSpot>> gaussians = [];
  // Greedily fit nonnegative Gaussian peaks to the remaining histogram mass.
  // Accept additions only when they reduce remaining squared fit error >40%.
  for (int k = 0; k < 6; k++) {
    final mass = residual.reduce((a, b) => a + b);
    if (mass <= 0) break;
    double mu = 0;
    for (int i = 0; i < 80; i++) {
      mu += histogram[i].x * residual[i] / mass;
    }
    double variance = 0;
    for (int i = 0; i < 80; i++) {
      variance += math.pow(histogram[i].x - mu, 2) * residual[i] / mass;
    }
    final sigma = math.max(width, math.sqrt(variance));
    final shape = histogram
        .map((p) => math.exp(-.5 * math.pow((p.x - mu) / sigma, 2)))
        .toList();
    double dot = 0, norm = 0, before = 0;
    for (int i = 0; i < 80; i++) {
      dot += residual[i] * shape[i];
      norm += shape[i] * shape[i];
      before += residual[i] * residual[i];
    }
    final amplitude = dot / norm;
    double after = 0;
    for (int i = 0; i < 80; i++) {
      after += math.pow(residual[i] - amplitude * shape[i], 2);
    }
    if (k > 0 && (before - after) / before <= .4) break;
    gaussians.add(
      List.generate(80, (i) => FlSpot(histogram[i].x, amplitude * shape[i])),
    );
    for (int i = 0; i < 80; i++) {
      residual[i] = math.max(0, residual[i] - amplitude * shape[i]);
    }
  }
  return IcAssessmentData(
    spectrum([(0, samples.length)]),
    spectrum(intervals),
    histogram,
    gaussians,
    sd > 0 ? m3 / math.pow(sd, 3) : 0,
    m2 > 0 ? m4 / (m2 * m2) - 3 : 0,
    fftLength,
  );
}

class IcAssessment extends StatefulWidget {
  const IcAssessment({
    super.key,
    required this.channels,
    required this.labels,
    required this.rate,
    this.topographyBuilder,
  });
  final List<List<double>> channels;
  final List<String> labels;
  final double rate;
  final Widget Function(int)? topographyBuilder;
  @override
  State<IcAssessment> createState() => _IcAssessmentState();
}

class _IcAssessmentState extends State<IcAssessment> {
  int index = 0;
  late Future<IcAssessmentData> result;
  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    result = compute(assessIc, (widget.channels[index], widget.rate));
  }

  @override
  void didUpdateWidget(covariant IcAssessment old) {
    super.didUpdateWidget(old);
    if (old.channels != widget.channels || old.rate != widget.rate) {
      index = 0;
      _load();
    }
  }

  Widget chart(
    String title,
    List<List<FlSpot>> lines, {
    bool histogram = false,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
      const SizedBox(height: 12),
      Expanded(
        child: lines.every((l) => l.isEmpty)
            ? const Center(
                child: Text('Insufficient activity for a full FFT window'),
              )
            : LineChart(
                LineChartData(
                  gridData: const FlGridData(show: false),
                  borderData: FlBorderData(show: false),
                  titlesData: const FlTitlesData(
                    topTitles: AxisTitles(
                      sideTitles: SideTitles(showTitles: false),
                    ),
                    rightTitles: AxisTitles(
                      sideTitles: SideTitles(showTitles: false),
                    ),
                  ),
                  lineBarsData: List.generate(
                    lines.length,
                    (i) => LineChartBarData(
                      spots: lines[i],
                      isCurved: false,
                      color: i == 0
                          ? Colors.amberAccent
                          : Colors.primaries[(i * 3) % Colors.primaries.length],
                      barWidth: 1.5,
                      dotData: const FlDotData(show: false),
                      belowBarData: BarAreaData(
                        show: histogram && i > 0,
                        color: Colors
                            .primaries[(i * 3) % Colors.primaries.length]
                            .withValues(alpha: .22),
                      ),
                    ),
                  ),
                ),
              ),
      ),
    ],
  );
  @override
  Widget build(BuildContext context) => Column(
    children: [
      Row(
        children: [
          const Text('Component: '),
          DropdownButton<int>(
            value: index,
            items: List.generate(
              widget.channels.length,
              (i) => DropdownMenuItem(
                value: i,
                child: Text(
                  i < widget.labels.length ? widget.labels[i] : 'IC ${i + 1}',
                ),
              ),
            ),
            onChanged: (i) {
              if (i != null) {
                setState(() {
                  index = i;
                  _load();
                });
              }
            },
          ),
        ],
      ),
      if (widget.topographyBuilder != null)
        SizedBox(height: 150, child: widget.topographyBuilder!(index)),
      Expanded(
        child: FutureBuilder<IcAssessmentData>(
          future: result,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return Center(
                child: Text('Assessment failed: ${snapshot.error}'),
              );
            }
            final d = snapshot.data;
            if (d == null) {
              return const Center(child: CircularProgressIndicator());
            }
            return Column(
              children: [
                Text(
                  'Skewness ${d.skewness.toStringAsFixed(2)}    Excess kurtosis ${d.kurtosis.toStringAsFixed(2)}',
                ),
                const SizedBox(height: 12),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, c) {
                      final plots = [
                        chart('All data · Hz / dB', [d.full]),
                        chart('High activity · Hz / dB', [d.active]),
                        chart('Amplitude distribution · density', [
                          d.histogram,
                          ...d.gaussians,
                        ], histogram: true),
                      ];
                      return c.maxWidth > 900
                          ? Row(
                              children: [
                                for (final p in plots)
                                  Expanded(
                                    child: Padding(
                                      padding: const EdgeInsets.all(12),
                                      child: p,
                                    ),
                                  ),
                              ],
                            )
                          : Column(
                              children: [
                                for (final p in plots)
                                  Expanded(
                                    child: Padding(
                                      padding: const EdgeInsets.all(12),
                                      child: p,
                                    ),
                                  ),
                              ],
                            );
                    },
                  ),
                ),
              ],
            );
          },
        ),
      ),
    ],
  );
}
