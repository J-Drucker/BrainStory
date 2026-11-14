import 'dart:convert';
import 'dart:ffi' as ffi;
import 'dart:io';
import 'dart:typed_data';

import 'brainstory_engine_model.dart';

typedef _CoherenceNative =
    ffi.Pointer<ffi.Uint8> Function(ffi.Pointer<ffi.Uint8>);
typedef _CoherenceDart =
    ffi.Pointer<ffi.Uint8> Function(ffi.Pointer<ffi.Uint8>);

/// Headless offline analysis/comparison. Errors propagate to the caller.
Map<String, dynamic> executeCoherenceRequestNative(
  Map<String, dynamic> request,
) {
  final call = _engineLibrary.coherence;
  if (call == null || _nativeMemory.unavailable) {
    throw StateError(
      'Offline coherence requires an updated native BrainStory engine.',
    );
  }
  final bytes = utf8.encode(jsonEncode(request));
  final input = _nativeMemory.callocBytes(bytes.length + 1);
  if (input == ffi.nullptr) {
    throw StateError('Cannot allocate coherence request.');
  }
  try {
    input.asTypedList(bytes.length).setAll(0, bytes);
    final output = call(input);
    if (output == ffi.nullptr) {
      throw StateError('No coherence response.');
    }
    try {
      int length = 0;
      while (output[length] != 0) {
        length++;
      }
      final envelope =
          jsonDecode(utf8.decode(output.asTypedList(length))) as Map;
      if (envelope['ok'] != true) {
        throw StateError(envelope['error'].toString());
      }
      return Map<String, dynamic>.from(envelope['result'] as Map);
    } finally {
      _engineLibrary.freeString(output);
    }
  } finally {
    _nativeMemory.free(input.cast<ffi.Void>());
  }
}

typedef _BridgeDetectionNative =
    ffi.Pointer<ffi.Uint8> Function(
      ffi.Pointer<ffi.Double> samples,
      ffi.IntPtr channelCount,
      ffi.IntPtr sampleCount,
      ffi.Double sampleRate,
      ffi.Double epochSeconds,
      ffi.Double intervalSeconds,
      ffi.Pointer<ffi.Double> coordinates,
    );
typedef _BridgeDetectionDart =
    ffi.Pointer<ffi.Uint8> Function(
      ffi.Pointer<ffi.Double> samples,
      int channelCount,
      int sampleCount,
      double sampleRate,
      double epochSeconds,
      double intervalSeconds,
      ffi.Pointer<ffi.Double> coordinates,
    );

typedef _SegmentMeanSdNative =
    ffi.Int32 Function(
      ffi.Pointer<ffi.Double> traces,
      ffi.IntPtr traceCount,
      ffi.IntPtr sampleCount,
      ffi.Pointer<ffi.Double> meanOut,
      ffi.Pointer<ffi.Double> sdOut,
    );
typedef _SegmentMeanSdDart =
    int Function(
      ffi.Pointer<ffi.Double> traces,
      int traceCount,
      int sampleCount,
      ffi.Pointer<ffi.Double> meanOut,
      ffi.Pointer<ffi.Double> sdOut,
    );

typedef _BandpassFilterNative =
    ffi.Int32 Function(
      ffi.Pointer<ffi.Double> input,
      ffi.IntPtr sampleCount,
      ffi.Double sampleRate,
      ffi.Double lowCutHz,
      ffi.Double highCutHz,
      ffi.Double steepness,
      ffi.Double notchHz,
      ffi.Pointer<ffi.Double> output,
    );
typedef _BandpassFilterDart =
    int Function(
      ffi.Pointer<ffi.Double> input,
      int sampleCount,
      double sampleRate,
      double lowCutHz,
      double highCutHz,
      double steepness,
      double notchHz,
      ffi.Pointer<ffi.Double> output,
    );

typedef _SingleSidedSpectrumNative =
    ffi.Int32 Function(
      ffi.Pointer<ffi.Double> samples,
      ffi.IntPtr sampleCount,
      ffi.Double sampleRate,
      ffi.Double lowHz,
      ffi.Double highHz,
      ffi.Pointer<ffi.Double> frequenciesOut,
      ffi.Pointer<ffi.Double> powerOut,
      ffi.IntPtr outputCapacity,
      ffi.Pointer<ffi.IntPtr> binCountOut,
    );
typedef _SingleSidedSpectrumDart =
    int Function(
      ffi.Pointer<ffi.Double> samples,
      int sampleCount,
      double sampleRate,
      double lowHz,
      double highHz,
      ffi.Pointer<ffi.Double> frequenciesOut,
      ffi.Pointer<ffi.Double> powerOut,
      int outputCapacity,
      ffi.Pointer<ffi.IntPtr> binCountOut,
    );

typedef _CallocNative =
    ffi.Pointer<ffi.Void> Function(ffi.IntPtr itemCount, ffi.IntPtr itemSize);
typedef _CallocDart =
    ffi.Pointer<ffi.Void> Function(int itemCount, int itemSize);

typedef _FreeNative = ffi.Void Function(ffi.Pointer<ffi.Void> pointer);
typedef _FreeDart = void Function(ffi.Pointer<ffi.Void> pointer);

typedef _AntCntImportNative =
    ffi.Pointer<ffi.Uint8> Function(ffi.Pointer<ffi.Uint8> path);
typedef _AntCntImportDart =
    ffi.Pointer<ffi.Uint8> Function(ffi.Pointer<ffi.Uint8> path);

typedef _FreeStringNative = ffi.Void Function(ffi.Pointer<ffi.Uint8> pointer);
typedef _FreeStringDart = void Function(ffi.Pointer<ffi.Uint8> pointer);

typedef _IcaNative =
    ffi.Pointer<ffi.Uint8> Function(
      ffi.Pointer<ffi.Double> samples,
      ffi.IntPtr channelCount,
      ffi.IntPtr sampleCount,
      ffi.IntPtr componentCount,
      ffi.Double tolerance,
      ffi.IntPtr maxIterations,
      ffi.Uint64 seed,
    );
typedef _IcaDart =
    ffi.Pointer<ffi.Uint8> Function(
      ffi.Pointer<ffi.Double> samples,
      int channelCount,
      int sampleCount,
      int componentCount,
      double tolerance,
      int maxIterations,
      int seed,
    );

typedef _GedNative =
    ffi.Pointer<ffi.Uint8> Function(
      ffi.Pointer<ffi.Double> signal,
      ffi.IntPtr signalSampleCount,
      ffi.Pointer<ffi.Double> reference,
      ffi.IntPtr referenceSampleCount,
      ffi.IntPtr channelCount,
      ffi.IntPtr componentCount,
      ffi.Double regularization,
    );
typedef _GedDart =
    ffi.Pointer<ffi.Uint8> Function(
      ffi.Pointer<ffi.Double> signal,
      int signalSampleCount,
      ffi.Pointer<ffi.Double> reference,
      int referenceSampleCount,
      int channelCount,
      int componentCount,
      double regularization,
    );

typedef _WaveletNative =
    ffi.Pointer<ffi.Uint8> Function(
      ffi.Pointer<ffi.Double> samples,
      ffi.IntPtr sampleCount,
      ffi.Double sampleRate,
      ffi.Double lowHz,
      ffi.Double highHz,
      ffi.IntPtr frequencyCount,
      ffi.IntPtr timeCount,
      ffi.Double cycles,
    );
typedef _WaveletDart =
    ffi.Pointer<ffi.Uint8> Function(
      ffi.Pointer<ffi.Double> samples,
      int sampleCount,
      double sampleRate,
      double lowHz,
      double highHz,
      int frequencyCount,
      int timeCount,
      double cycles,
    );

typedef _GaussianMixtureNative =
    ffi.Pointer<ffi.Uint8> Function(
      ffi.Pointer<ffi.Double> rows,
      ffi.IntPtr rowCount,
      ffi.IntPtr featureCount,
      ffi.IntPtr componentCount,
      ffi.Double tolerance,
      ffi.IntPtr maxIterations,
      ffi.Double regularization,
      ffi.Int32 standardize,
      ffi.Uint64 seed,
    );
typedef _GaussianMixtureDart =
    ffi.Pointer<ffi.Uint8> Function(
      ffi.Pointer<ffi.Double> rows,
      int rowCount,
      int featureCount,
      int componentCount,
      double tolerance,
      int maxIterations,
      double regularization,
      int standardize,
      int seed,
    );

typedef _ApplyIcaNative =
    ffi.Int32 Function(
      ffi.Pointer<ffi.Double> samples,
      ffi.IntPtr channelCount,
      ffi.IntPtr sampleCount,
      ffi.Pointer<ffi.Double> unmixing,
      ffi.IntPtr componentCount,
      ffi.Pointer<ffi.Double> channelMeans,
      ffi.Pointer<ffi.Double> output,
    );
typedef _ApplyIcaDart =
    int Function(
      ffi.Pointer<ffi.Double> samples,
      int channelCount,
      int sampleCount,
      ffi.Pointer<ffi.Double> unmixing,
      int componentCount,
      ffi.Pointer<ffi.Double> channelMeans,
      ffi.Pointer<ffi.Double> output,
    );

final _BrainstoryEngineLibrary _engineLibrary = _BrainstoryEngineLibrary();
final _NativeMemory _nativeMemory = _NativeMemory();

NativeBridgeDetectionResult? computeBridgeDetectionNativeFlat(
  Float64List flatSamples, {
  required int channelCount,
  required int sampleCount,
  required double sampleRate,
  required double epochSeconds,
  required double intervalSeconds,
  required Float64List flatCoordinates,
}) {
  if (channelCount < 2 ||
      sampleCount == 0 ||
      flatSamples.length != channelCount * sampleCount ||
      flatCoordinates.length != channelCount * 3) {
    throw ArgumentError('Bridge detection input dimensions do not match.');
  }
  final _BridgeDetectionDart? detect = _engineLibrary.bridgeDetection;
  if (detect == null || _nativeMemory.unavailable) return null;
  final ffi.Pointer<ffi.Double> samplesPtr = _nativeMemory.callocDouble(
    flatSamples.length,
  );
  final ffi.Pointer<ffi.Double> coordinatesPtr = _nativeMemory.callocDouble(
    flatCoordinates.length,
  );
  try {
    samplesPtr.asTypedList(flatSamples.length).setAll(0, flatSamples);
    coordinatesPtr
        .asTypedList(flatCoordinates.length)
        .setAll(0, flatCoordinates);
    final ffi.Pointer<ffi.Uint8> resultPointer = detect(
      samplesPtr,
      channelCount,
      sampleCount,
      sampleRate,
      epochSeconds,
      intervalSeconds,
      coordinatesPtr,
    );
    if (resultPointer == ffi.nullptr) return null;
    try {
      final Map<String, dynamic> response = Map<String, dynamic>.from(
        jsonDecode(_decodeNativeString(resultPointer)) as Map,
      );
      if (response['ok'] != true) {
        throw StateError(
          response['error']?.toString() ?? 'Native bridge detection failed.',
        );
      }
      return NativeBridgeDetectionResult.fromJson(
        Map<String, dynamic>.from(response['result'] as Map),
      );
    } finally {
      _engineLibrary.freeString(resultPointer);
    }
  } finally {
    _nativeMemory.free(samplesPtr.cast<ffi.Void>());
    _nativeMemory.free(coordinatesPtr.cast<ffi.Void>());
  }
}

NativeGaussianMixtureResult? computeGaussianMixtureNative(
  List<List<double>> rows, {
  required int componentCount,
  required double tolerance,
  required int maxIterations,
  required double regularization,
  required bool standardize,
  required int seed,
}) {
  if (rows.isEmpty || rows.first.isEmpty) {
    throw ArgumentError('Gaussian mixture requires a non-empty feature table.');
  }
  final int featureCount = rows.first.length;
  if (rows.any((List<double> row) => row.length != featureCount)) {
    throw ArgumentError('Gaussian mixture rows must have equal lengths.');
  }
  final _GaussianMixtureDart? fit = _engineLibrary.gaussianMixture;
  if (fit == null || _nativeMemory.unavailable) return null;
  final int valueCount = rows.length * featureCount;
  final ffi.Pointer<ffi.Double> rowsPtr = _nativeMemory.callocDouble(
    valueCount,
  );
  try {
    int offset = 0;
    for (final List<double> row in rows) {
      rowsPtr
          .asTypedList(valueCount)
          .setRange(offset, offset + featureCount, row);
      offset += featureCount;
    }
    final ffi.Pointer<ffi.Uint8> resultPointer = fit(
      rowsPtr,
      rows.length,
      featureCount,
      componentCount,
      tolerance,
      maxIterations,
      regularization,
      standardize ? 1 : 0,
      seed,
    );
    if (resultPointer == ffi.nullptr) return null;
    try {
      final Map<String, dynamic> response = Map<String, dynamic>.from(
        jsonDecode(_decodeNativeString(resultPointer)) as Map,
      );
      if (response['ok'] != true) {
        throw StateError(
          response['error']?.toString() ?? 'Gaussian mixture failed.',
        );
      }
      return NativeGaussianMixtureResult.fromJson(
        Map<String, dynamic>.from(response['result'] as Map),
      );
    } finally {
      _engineLibrary.freeString(resultPointer);
    }
  } finally {
    _nativeMemory.free(rowsPtr.cast<ffi.Void>());
  }
}

NativeWaveletResult? computeWaveletNative(
  List<double> samples, {
  required double sampleRate,
  required double lowHz,
  required double highHz,
  required int frequencyCount,
  required int timeCount,
  required double cycles,
}) {
  final _WaveletDart? wavelet = _engineLibrary.wavelet;
  if (wavelet == null || _nativeMemory.unavailable || samples.isEmpty) {
    return null;
  }
  final ffi.Pointer<ffi.Double> samplesPtr = _nativeMemory.callocDouble(
    samples.length,
  );
  try {
    samplesPtr.asTypedList(samples.length).setAll(0, samples);
    final ffi.Pointer<ffi.Uint8> resultPointer = wavelet(
      samplesPtr,
      samples.length,
      sampleRate,
      lowHz,
      highHz,
      frequencyCount,
      timeCount,
      cycles,
    );
    if (resultPointer == ffi.nullptr) return null;
    try {
      final Map<String, dynamic> response = Map<String, dynamic>.from(
        jsonDecode(_decodeNativeString(resultPointer)) as Map,
      );
      if (response['ok'] != true) {
        throw StateError(response['error']?.toString() ?? 'Wavelet failed.');
      }
      return NativeWaveletResult.fromJson(
        Map<String, dynamic>.from(response['result'] as Map),
      );
    } finally {
      _engineLibrary.freeString(resultPointer);
    }
  } finally {
    _nativeMemory.free(samplesPtr.cast<ffi.Void>());
  }
}

NativeIcaResult? computeIcaNative(
  List<List<double>> channels, {
  required int componentCount,
  required double tolerance,
  required int maxIterations,
  required int seed,
}) {
  if (channels.isEmpty || channels.first.isEmpty) {
    throw ArgumentError('ICA requires non-empty channel data.');
  }
  final int sampleCount = channels.first.length;
  if (channels.any((List<double> channel) => channel.length != sampleCount)) {
    throw ArgumentError('ICA channels must have equal sample counts.');
  }
  final Float64List flatSamples = Float64List(channels.length * sampleCount);
  int offset = 0;
  for (final List<double> channel in channels) {
    flatSamples.setRange(offset, offset + sampleCount, channel);
    offset += sampleCount;
  }
  return computeIcaNativeFlat(
    flatSamples,
    channelCount: channels.length,
    sampleCount: sampleCount,
    componentCount: componentCount,
    tolerance: tolerance,
    maxIterations: maxIterations,
    seed: seed,
  );
}

NativeGedResult? computeGedNative(
  List<List<double>> signal,
  List<List<double>> reference, {
  required int componentCount,
  required double regularization,
}) {
  if (signal.length < 2 || reference.length != signal.length) {
    throw ArgumentError(
      'GED requires matching data with at least two channels.',
    );
  }
  final int signalSampleCount = signal.first.length;
  final int referenceSampleCount = reference.first.length;
  if (signalSampleCount == 0 ||
      referenceSampleCount == 0 ||
      signal.any(
        (List<double> channel) => channel.length != signalSampleCount,
      ) ||
      reference.any(
        (List<double> channel) => channel.length != referenceSampleCount,
      )) {
    throw ArgumentError(
      'GED channels must be nonempty and equal within each group.',
    );
  }
  final _GedDart? ged = _engineLibrary.ged;
  if (ged == null || _nativeMemory.unavailable) return null;
  final int signalValueCount = signal.length * signalSampleCount;
  final int referenceValueCount = reference.length * referenceSampleCount;
  final ffi.Pointer<ffi.Double> signalPtr = _nativeMemory.callocDouble(
    signalValueCount,
  );
  final ffi.Pointer<ffi.Double> referencePtr = _nativeMemory.callocDouble(
    referenceValueCount,
  );
  try {
    int offset = 0;
    for (final List<double> channel in signal) {
      signalPtr
          .asTypedList(signalValueCount)
          .setRange(offset, offset + signalSampleCount, channel);
      offset += signalSampleCount;
    }
    offset = 0;
    for (final List<double> channel in reference) {
      referencePtr
          .asTypedList(referenceValueCount)
          .setRange(offset, offset + referenceSampleCount, channel);
      offset += referenceSampleCount;
    }
    final ffi.Pointer<ffi.Uint8> resultPointer = ged(
      signalPtr,
      signalSampleCount,
      referencePtr,
      referenceSampleCount,
      signal.length,
      componentCount,
      regularization,
    );
    if (resultPointer == ffi.nullptr) {
      throw StateError('The native GED engine returned no result.');
    }
    try {
      final Map<String, dynamic> response = Map<String, dynamic>.from(
        jsonDecode(_decodeNativeString(resultPointer)) as Map,
      );
      if (response['ok'] != true) {
        throw StateError(
          response['error']?.toString() ?? 'The native GED engine failed.',
        );
      }
      return NativeGedResult.fromJson(
        Map<String, dynamic>.from(response['result'] as Map),
      );
    } finally {
      _engineLibrary.freeString(resultPointer);
    }
  } finally {
    _nativeMemory.free(signalPtr.cast<ffi.Void>());
    _nativeMemory.free(referencePtr.cast<ffi.Void>());
  }
}

NativeIcaResult? computeIcaNativeFlat(
  Float64List flatSamples, {
  required int channelCount,
  required int sampleCount,
  required int componentCount,
  required double tolerance,
  required int maxIterations,
  required int seed,
}) {
  final int valueCount = channelCount * sampleCount;
  if (channelCount == 0 ||
      sampleCount == 0 ||
      flatSamples.length != valueCount) {
    throw ArgumentError('ICA flattened input dimensions do not match.');
  }
  final _IcaDart? ica = _engineLibrary.fastIcaFit;
  if (ica == null || _nativeMemory.unavailable) {
    return null;
  }

  final ffi.Pointer<ffi.Double> samplesPtr = _nativeMemory.callocDouble(
    valueCount,
  );
  try {
    samplesPtr.asTypedList(valueCount).setAll(0, flatSamples);
    final ffi.Pointer<ffi.Uint8> resultPointer = ica(
      samplesPtr,
      channelCount,
      sampleCount,
      componentCount,
      tolerance,
      maxIterations,
      seed,
    );
    if (resultPointer == ffi.nullptr) {
      throw StateError('The native ICA engine returned no result.');
    }
    try {
      final Map<String, dynamic> response = Map<String, dynamic>.from(
        jsonDecode(_decodeNativeString(resultPointer)) as Map,
      );
      if (response['ok'] != true) {
        throw StateError(
          response['error']?.toString() ?? 'The native ICA engine failed.',
        );
      }
      return NativeIcaResult.fromJson(
        Map<String, dynamic>.from(response['result'] as Map),
      );
    } finally {
      _engineLibrary.freeString(resultPointer);
    }
  } finally {
    _nativeMemory.free(samplesPtr.cast<ffi.Void>());
  }
}

List<List<double>>? applyIcaNative(
  List<List<double>> channels, {
  required List<List<double>> unmixingMatrix,
  required List<double> channelMeans,
}) {
  if (channels.isEmpty || channels.first.isEmpty || unmixingMatrix.isEmpty) {
    throw ArgumentError('ICA projection requires non-empty data and a model.');
  }
  final int channelCount = channels.length;
  final int sampleCount = channels.first.length;
  final int componentCount = unmixingMatrix.length;
  if (channels.any((List<double> channel) => channel.length != sampleCount) ||
      unmixingMatrix.any(
        (List<double> weights) => weights.length != channelCount,
      ) ||
      channelMeans.length != channelCount) {
    throw ArgumentError('ICA projection dimensions do not match.');
  }
  final Float64List flatSamples = Float64List(channelCount * sampleCount);
  int offset = 0;
  for (final List<double> channel in channels) {
    flatSamples.setRange(offset, offset + sampleCount, channel);
    offset += sampleCount;
  }
  final Float64List flatUnmixing = Float64List(componentCount * channelCount);
  offset = 0;
  for (final List<double> weights in unmixingMatrix) {
    flatUnmixing.setRange(offset, offset + channelCount, weights);
    offset += channelCount;
  }
  return applyIcaNativeFlat(
    flatSamples,
    channelCount: channelCount,
    sampleCount: sampleCount,
    flatUnmixing: flatUnmixing,
    componentCount: componentCount,
    channelMeans: Float64List.fromList(channelMeans),
  );
}

List<List<double>>? applyIcaNativeFlat(
  Float64List flatSamples, {
  required int channelCount,
  required int sampleCount,
  required Float64List flatUnmixing,
  required int componentCount,
  required Float64List channelMeans,
}) {
  if (channelCount == 0 ||
      sampleCount == 0 ||
      componentCount == 0 ||
      flatSamples.length != channelCount * sampleCount ||
      flatUnmixing.length != componentCount * channelCount ||
      channelMeans.length != channelCount) {
    throw ArgumentError('ICA flattened projection dimensions do not match.');
  }
  final _ApplyIcaDart? apply = _engineLibrary.applyIca;
  if (apply == null || _nativeMemory.unavailable) {
    return null;
  }

  final ffi.Pointer<ffi.Double> samplesPtr = _nativeMemory.callocDouble(
    channelCount * sampleCount,
  );
  final ffi.Pointer<ffi.Double> unmixingPtr = _nativeMemory.callocDouble(
    componentCount * channelCount,
  );
  final ffi.Pointer<ffi.Double> meansPtr = _nativeMemory.callocDouble(
    channelCount,
  );
  final ffi.Pointer<ffi.Double> outputPtr = _nativeMemory.callocDouble(
    componentCount * sampleCount,
  );
  try {
    samplesPtr.asTypedList(channelCount * sampleCount).setAll(0, flatSamples);
    unmixingPtr
        .asTypedList(componentCount * channelCount)
        .setAll(0, flatUnmixing);
    meansPtr.asTypedList(channelCount).setAll(0, channelMeans);
    final int status = apply(
      samplesPtr,
      channelCount,
      sampleCount,
      unmixingPtr,
      componentCount,
      meansPtr,
      outputPtr,
    );
    if (status != 0) {
      throw StateError('The native ICA projection failed.');
    }
    final List<double> nativeOutput = outputPtr.asTypedList(
      componentCount * sampleCount,
    );
    return List<List<double>>.generate(componentCount, (int component) {
      final int offset = component * sampleCount;
      return nativeOutput.sublist(offset, offset + sampleCount);
    }, growable: false);
  } finally {
    _nativeMemory.free(samplesPtr.cast<ffi.Void>());
    _nativeMemory.free(unmixingPtr.cast<ffi.Void>());
    _nativeMemory.free(meansPtr.cast<ffi.Void>());
    _nativeMemory.free(outputPtr.cast<ffi.Void>());
  }
}

String _decodeNativeString(ffi.Pointer<ffi.Uint8> pointer) {
  final List<int> bytes = <int>[];
  for (int index = 0; pointer[index] != 0; index++) {
    bytes.add(pointer[index]);
  }
  return utf8.decode(bytes);
}

NativeSpectrumResult? computeSingleSidedSpectrumNative(
  List<double> samples, {
  required double sampleRate,
  required double lowHz,
  required double highHz,
}) {
  if (samples.isEmpty) {
    return const NativeSpectrumResult(
      frequencies: <double>[],
      power: <double>[],
    );
  }
  final _SingleSidedSpectrumDart? spectrumFunction =
      _engineLibrary.singleSidedSpectrum;
  if (spectrumFunction == null || _nativeMemory.unavailable) {
    return null;
  }

  final int capacity = (samples.length ~/ 2) + 1;
  final ffi.Pointer<ffi.Double> samplesPtr = _nativeMemory.callocDouble(
    samples.length,
  );
  final ffi.Pointer<ffi.Double> frequenciesPtr = _nativeMemory.callocDouble(
    capacity,
  );
  final ffi.Pointer<ffi.Double> powerPtr = _nativeMemory.callocDouble(capacity);
  final ffi.Pointer<ffi.IntPtr> binCountPtr = _nativeMemory.callocIntPtr();
  try {
    for (int index = 0; index < samples.length; index++) {
      samplesPtr[index] = samples[index];
    }
    final int status = spectrumFunction(
      samplesPtr,
      samples.length,
      sampleRate,
      lowHz,
      highHz,
      frequenciesPtr,
      powerPtr,
      capacity,
      binCountPtr,
    );
    final int binCount = binCountPtr.value;
    if (status != 0 || binCount < 0 || binCount > capacity) {
      return null;
    }
    return NativeSpectrumResult(
      frequencies: List<double>.generate(
        binCount,
        (int index) => frequenciesPtr[index],
        growable: false,
      ),
      power: List<double>.generate(
        binCount,
        (int index) => powerPtr[index],
        growable: false,
      ),
    );
  } finally {
    _nativeMemory.free(samplesPtr.cast<ffi.Void>());
    _nativeMemory.free(frequenciesPtr.cast<ffi.Void>());
    _nativeMemory.free(powerPtr.cast<ffi.Void>());
    _nativeMemory.free(binCountPtr.cast<ffi.Void>());
  }
}

List<double>? applyBandpassFilterNative(
  List<double> input, {
  required double sampleRate,
  required double lowCutHz,
  required double highCutHz,
  required double steepness,
  double? notchHz,
}) {
  if (input.isEmpty) {
    return <double>[];
  }
  final _BandpassFilterDart? filter = _engineLibrary.bandpassFilter;
  if (filter == null || _nativeMemory.unavailable) {
    return null;
  }

  final ffi.Pointer<ffi.Double> inputPtr = _nativeMemory.callocDouble(
    input.length,
  );
  final ffi.Pointer<ffi.Double> outputPtr = _nativeMemory.callocDouble(
    input.length,
  );
  try {
    for (int index = 0; index < input.length; index++) {
      inputPtr[index] = input[index];
    }
    final int status = filter(
      inputPtr,
      input.length,
      sampleRate,
      lowCutHz,
      highCutHz,
      steepness,
      notchHz ?? double.nan,
      outputPtr,
    );
    if (status != 0) {
      return null;
    }
    return List<double>.generate(
      input.length,
      (int index) => outputPtr[index],
      growable: false,
    );
  } finally {
    _nativeMemory.free(inputPtr.cast<ffi.Void>());
    _nativeMemory.free(outputPtr.cast<ffi.Void>());
  }
}

String? readAntCntPayloadNative(String path) {
  final _AntCntImportDart? importer = _engineLibrary.antCntImport;
  if (importer == null || _nativeMemory.unavailable) {
    return null;
  }
  final List<int> encodedPath = utf8.encode(path);
  final ffi.Pointer<ffi.Uint8> pathPointer = _nativeMemory.callocBytes(
    encodedPath.length + 1,
  );
  try {
    pathPointer.asTypedList(encodedPath.length).setAll(0, encodedPath);
    final ffi.Pointer<ffi.Uint8> result = importer(pathPointer);
    if (result == ffi.nullptr) {
      return null;
    }
    try {
      final List<int> bytes = <int>[];
      for (int index = 0; result[index] != 0; index++) {
        bytes.add(result[index]);
      }
      return utf8.decode(bytes);
    } finally {
      _engineLibrary.freeString(result);
    }
  } finally {
    _nativeMemory.free(pathPointer.cast<ffi.Void>());
  }
}

AggregateSeriesStats? computeAggregateSeriesStats(List<List<double>> traces) {
  if (traces.isEmpty) {
    return null;
  }
  final int sampleCount = traces.first.length;
  if (sampleCount == 0 ||
      traces.any((List<double> trace) => trace.length != sampleCount)) {
    return null;
  }

  final _SegmentMeanSdDart? segmentMeanSd = _engineLibrary.segmentMeanSd;
  if (segmentMeanSd == null || _nativeMemory.unavailable) {
    return null;
  }

  final int traceCount = traces.length;
  final ffi.Pointer<ffi.Double> tracePtr = _nativeMemory.callocDouble(
    traceCount * sampleCount,
  );
  final ffi.Pointer<ffi.Double> meanPtr = _nativeMemory.callocDouble(
    sampleCount,
  );
  final ffi.Pointer<ffi.Double> sdPtr = _nativeMemory.callocDouble(sampleCount);

  try {
    int flatIndex = 0;
    for (final List<double> trace in traces) {
      for (final double value in trace) {
        tracePtr[flatIndex] = value;
        flatIndex++;
      }
    }

    final int status = segmentMeanSd(
      tracePtr,
      traceCount,
      sampleCount,
      meanPtr,
      sdPtr,
    );
    if (status != 0) {
      return null;
    }

    return AggregateSeriesStats(
      mean: List<double>.generate(
        sampleCount,
        (int index) => meanPtr[index],
        growable: false,
      ),
      standardDeviation: List<double>.generate(
        sampleCount,
        (int index) => sdPtr[index],
        growable: false,
      ),
    );
  } finally {
    _nativeMemory.free(tracePtr.cast<ffi.Void>());
    _nativeMemory.free(meanPtr.cast<ffi.Void>());
    _nativeMemory.free(sdPtr.cast<ffi.Void>());
  }
}

class _BrainstoryEngineLibrary {
  _BrainstoryEngineLibrary() : _library = _tryLoadLibrary();

  final ffi.DynamicLibrary? _library;

  _BridgeDetectionDart? get bridgeDetection {
    final ffi.DynamicLibrary? library = _library;
    if (library == null) return null;
    try {
      return library
          .lookupFunction<_BridgeDetectionNative, _BridgeDetectionDart>(
            'brainstory_bridge_detection',
          );
    } catch (_) {
      return null;
    }
  }

  _GaussianMixtureDart? get gaussianMixture {
    final ffi.DynamicLibrary? library = _library;
    if (library == null) return null;
    try {
      return library
          .lookupFunction<_GaussianMixtureNative, _GaussianMixtureDart>(
            'brainstory_gaussian_mixture',
          );
    } catch (_) {
      return null;
    }
  }

  _WaveletDart? get wavelet {
    final ffi.DynamicLibrary? library = _library;
    if (library == null) return null;
    try {
      return library.lookupFunction<_WaveletNative, _WaveletDart>(
        'brainstory_morlet_wavelet',
      );
    } catch (_) {
      return null;
    }
  }

  _IcaDart? get fastIcaFit {
    final ffi.DynamicLibrary? library = _library;
    if (library == null) {
      return null;
    }
    try {
      return library.lookupFunction<_IcaNative, _IcaDart>(
        'brainstory_fast_ica_fit',
      );
    } catch (_) {
      try {
        return library.lookupFunction<_IcaNative, _IcaDart>(
          'brainstory_fast_ica',
        );
      } catch (_) {
        return null;
      }
    }
  }

  _GedDart? get ged {
    final ffi.DynamicLibrary? library = _library;
    if (library == null) return null;
    try {
      return library.lookupFunction<_GedNative, _GedDart>('brainstory_ged');
    } catch (_) {
      return null;
    }
  }

  _CoherenceDart? get coherence {
    final library = _library;
    if (library == null) return null;
    try {
      return library.lookupFunction<_CoherenceNative, _CoherenceDart>(
        'brainstory_coherence',
      );
    } catch (_) {
      return null;
    }
  }

  _ApplyIcaDart? get applyIca {
    final ffi.DynamicLibrary? library = _library;
    if (library == null) {
      return null;
    }
    try {
      return library.lookupFunction<_ApplyIcaNative, _ApplyIcaDart>(
        'brainstory_apply_ica',
      );
    } catch (_) {
      return null;
    }
  }

  _SingleSidedSpectrumDart? get singleSidedSpectrum {
    final ffi.DynamicLibrary? library = _library;
    if (library == null) {
      return null;
    }
    try {
      return library
          .lookupFunction<_SingleSidedSpectrumNative, _SingleSidedSpectrumDart>(
            'brainstory_single_sided_spectrum',
          );
    } catch (_) {
      return null;
    }
  }

  _BandpassFilterDart? get bandpassFilter {
    final ffi.DynamicLibrary? library = _library;
    if (library == null) {
      return null;
    }
    return library.lookupFunction<_BandpassFilterNative, _BandpassFilterDart>(
      'brainstory_bandpass_filter',
    );
  }

  _SegmentMeanSdDart? get segmentMeanSd {
    final ffi.DynamicLibrary? library = _library;
    if (library == null) {
      return null;
    }
    return library.lookupFunction<_SegmentMeanSdNative, _SegmentMeanSdDart>(
      'brainstory_segment_mean_sd',
    );
  }

  _AntCntImportDart? get antCntImport {
    final ffi.DynamicLibrary? library = _library;
    if (library == null) {
      return null;
    }
    try {
      return library.lookupFunction<_AntCntImportNative, _AntCntImportDart>(
        'brainstory_ant_cnt_import',
      );
    } catch (_) {
      return null;
    }
  }

  void freeString(ffi.Pointer<ffi.Uint8> pointer) {
    final ffi.DynamicLibrary? library = _library;
    if (library == null) {
      return;
    }
    try {
      final _FreeStringDart free = library
          .lookupFunction<_FreeStringNative, _FreeStringDart>(
            'brainstory_engine_free_string',
          );
      free(pointer);
    } catch (_) {
      // The engine returns an allocated error string only when the matching
      // free function is available in the same library.
    }
  }

  static ffi.DynamicLibrary? _tryLoadLibrary() {
    final String libraryName = Platform.isWindows
        ? 'brainstory_engine.dll'
        : Platform.isMacOS
        ? 'libbrainstory_engine.dylib'
        : 'libbrainstory_engine.so';
    final Directory executableDirectory = File(
      Platform.resolvedExecutable,
    ).parent;
    final String bundledLibraryPath = Platform.isMacOS
        ? _join(
            _join(executableDirectory.parent.path, 'Frameworks'),
            libraryName,
          )
        : Platform.isLinux
        ? _join(_join(executableDirectory.path, 'lib'), libraryName)
        : _join(executableDirectory.path, libraryName);
    final Set<String> candidates = <String>{
      _join(Directory.current.path, '../engine/target/release/$libraryName'),
      _join(Directory.current.path, '../engine/target/debug/$libraryName'),
      _join(Directory.current.path, 'engine/target/release/$libraryName'),
      _join(Directory.current.path, 'engine/target/debug/$libraryName'),
      bundledLibraryPath,
      _join(executableDirectory.path, libraryName),
      _join(Directory.current.path, libraryName),
      libraryName,
    };

    for (final String candidate in candidates) {
      try {
        if (candidate == libraryName || File(candidate).existsSync()) {
          return ffi.DynamicLibrary.open(candidate);
        }
      } catch (_) {
        // Fall through to the next candidate path and use the Dart fallback
        // if the engine library is unavailable.
      }
    }
    return null;
  }

  static String _join(String base, String leaf) {
    final String normalizedBase = base.endsWith('\\') || base.endsWith('/')
        ? base.substring(0, base.length - 1)
        : base;
    return '$normalizedBase${Platform.pathSeparator}$leaf';
  }
}

class _NativeMemory {
  _NativeMemory() : _library = _tryLoadLibrary();

  final ffi.DynamicLibrary? _library;

  bool get unavailable => _library == null;

  ffi.Pointer<ffi.Double> callocDouble(int count) {
    final _CallocDart callocFn = _calloc;
    return callocFn(count, ffi.sizeOf<ffi.Double>()).cast<ffi.Double>();
  }

  ffi.Pointer<ffi.Uint8> callocBytes(int count) {
    return _calloc(count, ffi.sizeOf<ffi.Uint8>()).cast<ffi.Uint8>();
  }

  ffi.Pointer<ffi.IntPtr> callocIntPtr() {
    return _calloc(1, ffi.sizeOf<ffi.IntPtr>()).cast<ffi.IntPtr>();
  }

  void free(ffi.Pointer<ffi.Void> pointer) {
    _free(pointer);
  }

  _CallocDart get _calloc =>
      _library!.lookupFunction<_CallocNative, _CallocDart>('calloc');

  _FreeDart get _free =>
      _library!.lookupFunction<_FreeNative, _FreeDart>('free');

  static ffi.DynamicLibrary? _tryLoadLibrary() {
    if (!Platform.isWindows) {
      return ffi.DynamicLibrary.process();
    }
    for (final String libraryName in <String>['ucrtbase.dll', 'msvcrt.dll']) {
      try {
        return ffi.DynamicLibrary.open(libraryName);
      } catch (_) {
        // Try the next CRT name.
      }
    }
    return null;
  }
}
