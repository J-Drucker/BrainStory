import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../model/data_artifacts.dart';
import '../model/dataset.dart';
import '../nodes/channel_coordinates_node.dart';
import 'raw_signal_browser.dart';
import 'topomap_view.dart';
import 'viewer_chrome.dart';
import 'ic_assessment.dart';

String _scaleFactorText(double value) {
  return '${value.toStringAsFixed(value < 1 ? 2 : 0)}x';
}

Color icaSensorTraceColor(int index) {
  return rawSignalChannelPalette[index % rawSignalChannelPalette.length];
}

Color icaComponentTraceColor(int index) {
  final int value = icaSensorTraceColor(index).toARGB32();
  return Color(
    0xFF000000 |
        ((255 - ((value >> 16) & 0xFF)) << 16) |
        ((255 - ((value >> 8) & 0xFF)) << 8) |
        (255 - (value & 0xFF)),
  );
}

enum ComponentSpaceViewerMode { ica, ged }

class IcaViewer extends StatefulWidget {
  const IcaViewer({
    super.key,
    required this.dataset,
    this.onCreateNode,
    this.initialExcludedComponents = const <int>{},
    this.mode = ComponentSpaceViewerMode.ica,
    this.segmentedView,
  });

  final Dataset dataset;
  final Future<void> Function(Set<int> excludedComponents)? onCreateNode;
  final Set<int> initialExcludedComponents;
  final ComponentSpaceViewerMode mode;
  final Widget? segmentedView;

  @override
  State<IcaViewer> createState() => _IcaViewerState();
}

class _IcaViewerState extends State<IcaViewer> {
  static const List<double> _windowOptions = <double>[1, 2, 5, 10, 20, 30];
  static const List<double> _amplitudeOptions = <double>[
    0.25,
    0.5,
    1,
    2,
    4,
    8,
    16,
  ];
  static const List<double> _spacingOptions = <double>[
    0.5,
    0.75,
    1,
    1.25,
    1.5,
    2,
  ];
  final Set<int> _excluded = <int>{};
  bool _previewing = false;
  List<List<double>>? _sensorPreview;
  bool _preparingPreview = false;
  bool _assessing = false;
  bool _saving = false;
  bool _scaleToposSeparately = true;
  bool _showGedTopographies = false;
  bool _showGedSegments = false;
  double _windowSeconds = 10;
  double _verticalScale = 1;
  double _spacing = 1;
  late final ScrollController _horizontalController;
  late final ScrollController _verticalController;

  @override
  void initState() {
    super.initState();
    _excluded.addAll(widget.initialExcludedComponents);
    _horizontalController = ScrollController(keepScrollOffset: false);
    _verticalController = ScrollController(keepScrollOffset: false);
  }

  @override
  void dispose() {
    _horizontalController.dispose();
    _verticalController.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant IcaViewer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.dataset.timeSeries, widget.dataset.timeSeries) ||
        !identical(
          oldWidget.dataset.matrixTransformation,
          widget.dataset.matrixTransformation,
        )) {
      _previewing = false;
      _sensorPreview = null;
    }
    if (oldWidget.dataset.id != widget.dataset.id) {
      _excluded
        ..clear()
        ..addAll(widget.initialExcludedComponents);
      _previewing = false;
      _sensorPreview = null;
      _showGedTopographies = false;
      _showGedSegments = false;
      _verticalScale = 1;
      _spacing = 1;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_horizontalController.hasClients) {
          _horizontalController.jumpTo(0);
        }
        if (_verticalController.hasClients) {
          _verticalController.jumpTo(0);
        }
      });
    }
  }

  MatrixTransformationData? get _transform =>
      widget.dataset.matrixTransformation;
  TimeSeriesData? get _activations => widget.dataset.timeSeries;
  bool get _isGed => widget.mode == ComponentSpaceViewerMode.ged;

  Future<void> _prepareSensorPreview() async {
    if (_preparingPreview) return;
    final transform = _transform;
    final activations = _activations;
    if (transform == null || activations == null) return;
    _preparingPreview = true;
    final progress = ValueNotifier<double>(0);
    bool cancelled = false;
    final route = DialogRoute<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => PopScope(
        canPop: false,
        child: AlertDialog(
          title: const Text('Preparing sensor preview'),
          content: ValueListenableBuilder<double>(
            valueListenable: progress,
            builder: (_, value, _) => Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                LinearProgressIndicator(value: value),
                const SizedBox(height: 12),
                Text('${(value * 100).round()}%'),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => cancelled = true,
              child: const Text('Cancel'),
            ),
          ],
        ),
      ),
    );
    final navigator = Navigator.of(context, rootNavigator: true);
    final closed = navigator.push(route);
    final exclusions = Set<int>.from(_excluded);
    final datasetId = widget.dataset.id;
    bool obsolete() =>
        cancelled ||
        !mounted ||
        widget.dataset.id != datasetId ||
        !identical(_transform, transform) ||
        !identical(_activations, activations);
    try {
      await Future<void>.delayed(const Duration(milliseconds: 16));
      final matrix = transform.mixingMatrix;
      if (matrix.isEmpty ||
          matrix.length != transform.channelMeans.length ||
          matrix.any((row) => row.length != activations.channelCount)) {
        throw StateError(
          'ICA reconstruction metadata does not match the components.',
        );
      }
      final output = <List<double>>[];
      final samples = activations.sampleCount;
      for (int channel = 0; channel < matrix.length; channel++) {
        final values = List<double>.filled(
          samples,
          transform.channelMeans[channel],
        );
        output.add(values);
        // Bound each work slice to keep Cancel and window redraws responsive.
        final chunkSize = math.max(
          1,
          32768 ~/ math.max(1, activations.channelCount),
        );
        for (int start = 0; start < samples; start += chunkSize) {
          if (obsolete()) return;
          final stop = math.min(samples, start + chunkSize);
          for (
            int component = 0;
            component < activations.channelCount;
            component++
          ) {
            if (exclusions.contains(component)) continue;
            final source = activations.channels[component];
            for (int sample = start; sample < stop; sample++) {
              values[sample] += matrix[channel][component] * source[sample];
            }
          }
          progress.value =
              (channel + stop / math.max(1, samples)) / matrix.length;
          await Future<void>.delayed(Duration.zero);
        }
      }
      if (!obsolete()) {
        setState(() {
          _sensorPreview = output;
          _previewing = true;
          _assessing = false;
        });
      }
    } catch (error) {
      if (mounted && !cancelled) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Sensor preview failed: $error')),
        );
      }
    } finally {
      if (route.isActive) navigator.removeRoute(route);
      await closed;
      progress.dispose();
      _preparingPreview = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final MatrixTransformationData? transform = _transform;
    final TimeSeriesData? activations = _activations;
    if (transform == null ||
        activations == null ||
        activations.channels.isEmpty ||
        (_isGed
            ? transform.componentMaps.isEmpty
            : transform.mixingMatrix.isEmpty)) {
      return Center(
        child: Text(
          _isGed
              ? 'GED component activations or topographies are missing.'
              : 'ICA activations or reconstruction metadata are missing.',
        ),
      );
    }
    final int componentCount = math.min(
      transform.componentCount,
      activations.channelCount,
    );
    if (componentCount == 0) {
      return Center(
        child: Text(
          _isGed
              ? 'No GED components are available.'
              : 'No ICA components are available.',
        ),
      );
    }
    final bool trustworthy = _isGed || transform.converged == true;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (!_isGed && !trustworthy)
          Container(
            key: const ValueKey<String>('ica-nonconvergence-warning'),
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: Colors.redAccent.withValues(alpha: 0.14),
              border: Border.all(
                color: Colors.redAccent.withValues(alpha: 0.7),
              ),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              'ICA did not converge after ${transform.iterationCount} iterations. Review is available, but an Apply ICA node cannot be created.',
              style: const TextStyle(
                color: Colors.redAccent,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        _buildControls(transform, componentCount, trustworthy),
        const SizedBox(height: 10),
        Expanded(
          child: !_isGed && _assessing
              ? IcAssessment(
                  channels: activations.channels,
                  labels: transform.componentLabels,
                  rate: activations.sampleRate,
                  topographyBuilder: (int index) {
                    final points = _componentTopomapPoints(transform, index);
                    if (points.length < 3) {
                      return const Center(
                        child: Text('Coordinates unavailable'),
                      );
                    }
                    return InterpolatedTopomap(
                      points: points,
                      bounds: _symmetricBounds(points),
                      scale: TopomapColorScale(
                        colors: <Color>[
                          Color(0xFF26B9F0),
                          Color(0xFF929499),
                          Color(0xFFF45B48),
                        ],
                      ),
                      showLabels: false,
                    );
                  },
                )
              : _isGed
              ? (_showGedSegments && widget.segmentedView != null
                    ? widget.segmentedView!
                    : _showGedTopographies
                    ? _buildComponentGrid(transform, componentCount)
                    : _buildTraceArea(transform, activations))
              : LayoutBuilder(
                  builder: (BuildContext context, BoxConstraints constraints) {
                    if (constraints.maxWidth >= 1050) {
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          Expanded(
                            flex: 3,
                            child: _buildTraceArea(transform, activations),
                          ),
                          const SizedBox(width: 12),
                          SizedBox(
                            width: math.min(480, constraints.maxWidth * 0.38),
                            child: _buildComponentGrid(
                              transform,
                              componentCount,
                            ),
                          ),
                        ],
                      );
                    }
                    return Column(
                      children: <Widget>[
                        Expanded(
                          flex: 3,
                          child: _buildTraceArea(transform, activations),
                        ),
                        const SizedBox(height: 12),
                        Expanded(
                          flex: 2,
                          child: _buildComponentGrid(transform, componentCount),
                        ),
                      ],
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildControls(
    MatrixTransformationData transform,
    int componentCount,
    bool trustworthy,
  ) {
    return Wrap(
      spacing: 10,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: <Widget>[
        Text(
          '$componentCount ${_isGed ? 'component' : 'IC'}${componentCount == 1 ? '' : 's'}  •  ${transform.originalSampleRate.toStringAsFixed(1)} Hz',
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w600,
            fontSize: 13,
          ),
        ),
        const ViewerControlStripDivider(),
        ViewerChoiceGroup(
          label: 'View:',
          options: _isGed
              ? <ViewerChoiceOption>[
                  ViewerChoiceOption(
                    key: const ValueKey<String>('ged-component-traces'),
                    label: 'components',
                    selected: !_showGedTopographies && !_showGedSegments,
                    onPressed: () => setState(() {
                      _showGedTopographies = false;
                      _showGedSegments = false;
                    }),
                  ),
                  if (widget.segmentedView != null)
                    ViewerChoiceOption(
                      key: const ValueKey<String>('ged-segments'),
                      label: 'segments',
                      selected: _showGedSegments,
                      onPressed: () => setState(() {
                        _showGedSegments = true;
                        _showGedTopographies = false;
                      }),
                    ),
                  ViewerChoiceOption(
                    key: const ValueKey<String>('ged-topographies'),
                    label: 'topographies',
                    selected: _showGedTopographies,
                    onPressed: () => setState(() {
                      _showGedTopographies = true;
                      _showGedSegments = false;
                    }),
                  ),
                ]
              : <ViewerChoiceOption>[
                  ViewerChoiceOption(
                    label: 'components',
                    selected: !_previewing && !_assessing,
                    onPressed: () => setState(() {
                      _previewing = false;
                      _assessing = false;
                    }),
                  ),
                  ViewerChoiceOption(
                    label: 'assessment',
                    selected: _assessing,
                    onPressed: () => setState(() => _assessing = true),
                  ),
                  ViewerChoiceOption(
                    key: const ValueKey<String>('ica-preview'),
                    label: 'sensor preview',
                    selected: _previewing,
                    onPressed: _prepareSensorPreview,
                  ),
                ],
        ),
        const ViewerControlStripDivider(),
        if (!_isGed)
          FilledButton.icon(
            key: const ValueKey<String>('ica-create-node'),
            onPressed:
                !trustworthy ||
                    widget.onCreateNode == null ||
                    _excluded.isEmpty ||
                    _saving
                ? null
                : _createNode,
            icon: _saving
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.check),
            label: const Text('Create Apply ICA node'),
          ),
        if (!_isGed)
          OutlinedButton.icon(
            key: const ValueKey<String>('ica-reset'),
            onPressed: () => setState(() {
              _excluded.clear();
              _previewing = false;
              _verticalScale = 1;
              _spacing = 1;
              if (_horizontalController.hasClients) {
                _horizontalController.jumpTo(0);
              }
            }),
            icon: const Icon(Icons.restart_alt),
            label: const Text('Reset'),
          ),
        if (!_isGed)
          TextButton(
            onPressed: () => setState(() {
              _previewing = false;
              _excluded
                ..clear()
                ..addAll(
                  List<int>.generate(componentCount, (int index) => index),
                );
            }),
            child: const Text('Select all'),
          ),
        if (!_isGed)
          TextButton(
            onPressed: () => setState(() {
              _previewing = false;
              _excluded.clear();
            }),
            child: const Text('Clear'),
          ),
        if (!_isGed) const SizedBox(width: 6),
        if (!_isGed)
          Text(
            '${_excluded.length} excluded',
            style: const TextStyle(
              color: Colors.white70,
              fontWeight: FontWeight.w600,
            ),
          ),
        const ViewerControlStripDivider(),
        if (!_isGed || (!_showGedTopographies && !_showGedSegments))
          ViewerScaleCluster(
            timeSeconds: _windowSeconds,
            timeOptionsSeconds: _windowOptions,
            onTimeSelected: (double value) =>
                setState(() => _windowSeconds = value),
            rangeLabel: 'Amplitude',
            rangeValue: _verticalScale,
            rangeOptions: _amplitudeOptions,
            rangeValueText: _scaleFactorText,
            rangeItemText: _scaleFactorText,
            onRangeSelected: (double value) =>
                setState(() => _verticalScale = value),
            spacingFactor: _spacing,
            spacingOptions: _spacingOptions,
            onSpacingSelected: (double value) =>
                setState(() => _spacing = value),
          ),
        if (_isGed && _showGedTopographies) const ViewerControlStripDivider(),
        if (_isGed && _showGedTopographies || !_isGed)
          Tooltip(
            message:
                'On gives each mean-centered log topography its own symmetric color range.',
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Checkbox(
                  key: const ValueKey<String>('ica-separate-topo-scales'),
                  value: _scaleToposSeparately,
                  onChanged: (bool? value) =>
                      setState(() => _scaleToposSeparately = value ?? false),
                ),
                const Text('Scale each topo separately'),
              ],
            ),
          ),
        Text(
          _isGed
              ? '${transform.algorithm}  |  rank ${transform.numericalRank}  |  ${transform.fitSampleCount} contrast samples'
              : '${transform.algorithm}  |  ${transform.iterationCount} iterations  |  tol ${transform.tolerance}',
          style: const TextStyle(color: Colors.white54, fontSize: 12),
        ),
      ],
    );
  }

  Widget _buildTraceArea(
    MatrixTransformationData transform,
    TimeSeriesData activations,
  ) {
    final int sampleCount = activations.sampleCount;
    List<List<double>> traces = activations.channels;
    List<String> labels = transform.componentLabels;
    if (_previewing) {
      try {
        traces = _sensorPreview!;
        labels = transform.originalChannelLabels;
      } on Object {
        return const Center(
          child: Text('Sensor-space preview is unavailable.'),
        );
      }
    }
    if (labels.length != traces.length) {
      labels = List<String>.generate(
        traces.length,
        (int index) => _previewing ? 'Channel ${index + 1}' : 'IC ${index + 1}',
      );
    }
    return ViewerTraceSurface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Expanded(
            child: LayoutBuilder(
              builder: (BuildContext context, BoxConstraints constraints) {
                final double labelWidth = labels
                    .map((String label) => 24.0 + (label.length * 7.0))
                    .fold<double>(58, math.max)
                    .clamp(58, 180);
                const double labelGap = 8;
                final double viewportWidth = math.max(
                  1,
                  constraints.maxWidth - labelWidth - labelGap,
                );
                final double duration = sampleCount / activations.sampleRate;
                final double canvasWidth = math.max(
                  viewportWidth,
                  viewportWidth * duration / _windowSeconds,
                );
                final double canvasHeight = math.max(
                  constraints.maxHeight,
                  traces.length * 52.0 * _spacing,
                );
                final List<Color> colors = List<Color>.generate(
                  traces.length,
                  _previewing ? icaSensorTraceColor : icaComponentTraceColor,
                );
                return Column(
                  children: <Widget>[
                    Expanded(
                      child: Listener(
                        key: const ValueKey<String>('ica-trace-viewport'),
                        onPointerSignal: _handleTracePointerSignal,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onHorizontalDragUpdate: (DragUpdateDetails details) =>
                              _scrollHorizontal(-details.delta.dx),
                          onDoubleTap: () {
                            if (_horizontalController.hasClients) {
                              _horizontalController.jumpTo(0);
                            }
                          },
                          child: Scrollbar(
                            controller: _verticalController,
                            thumbVisibility:
                                canvasHeight > constraints.maxHeight,
                            child: SingleChildScrollView(
                              controller: _verticalController,
                              child: SizedBox(
                                height: canvasHeight,
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    SizedBox(
                                      key: const ValueKey<String>(
                                        'ica-frozen-labels',
                                      ),
                                      width: labelWidth,
                                      height: canvasHeight,
                                      child: _IcaLabelColumn(
                                        labels: labels,
                                        colors: colors,
                                        excluded: _previewing
                                            ? const <int>{}
                                            : _excluded,
                                      ),
                                    ),
                                    const SizedBox(width: labelGap),
                                    Expanded(
                                      child: Scrollbar(
                                        controller: _horizontalController,
                                        thumbVisibility:
                                            canvasWidth > viewportWidth,
                                        notificationPredicate:
                                            (ScrollNotification notice) =>
                                                notice.metrics.axis ==
                                                Axis.horizontal,
                                        child: SingleChildScrollView(
                                          controller: _horizontalController,
                                          scrollDirection: Axis.horizontal,
                                          child: SizedBox(
                                            width: canvasWidth,
                                            height: canvasHeight,
                                            child: CustomPaint(
                                              key: ValueKey<String>(
                                                _previewing
                                                    ? 'ica-preview-traces'
                                                    : 'ica-component-traces',
                                              ),
                                              painter: _StackedTracePainter(
                                                traces: traces,
                                                colors: colors,
                                                excluded: _previewing
                                                    ? const <int>{}
                                                    : _excluded,
                                                verticalScale: _verticalScale,
                                              ),
                                              child: const SizedBox.expand(),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: <Widget>[
                        SizedBox(width: labelWidth + labelGap),
                        Expanded(
                          child: ViewerTimeAxisBar(
                            key: const ValueKey<String>('ica-time-axis'),
                            controller: _horizontalController,
                            pixelsPerSecond: canvasWidth / duration,
                            viewportWidth: viewportWidth,
                            durationSeconds: duration,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: <Widget>[
                        SizedBox(width: labelWidth + labelGap),
                        Expanded(
                          child: ViewerTimelineBar(
                            key: const ValueKey<String>('ica-timeline-slider'),
                            controller: _horizontalController,
                            totalWidth: canvasWidth,
                            viewportWidth: viewportWidth,
                            durationSeconds: duration,
                            accentColor: _previewing
                                ? Colors.cyanAccent
                                : Colors.orangeAccent,
                          ),
                        ),
                      ],
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildComponentGrid(
    MatrixTransformationData transform,
    int componentCount,
  ) {
    final TopomapValueBounds sharedBounds = _sharedTopomapBounds(
      transform,
      componentCount,
      robust: _isGed,
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.025),
        border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
        borderRadius: BorderRadius.circular(6),
      ),
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          final int columns = constraints.maxWidth >= 420 ? 2 : 1;
          return GridView.builder(
            padding: const EdgeInsets.all(8),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns,
              crossAxisSpacing: 8,
              mainAxisSpacing: 8,
              childAspectRatio: columns == 1 ? 1.65 : 0.86,
            ),
            itemCount: componentCount,
            itemBuilder: (BuildContext context, int index) {
              return _buildComponentTile(transform, index, sharedBounds);
            },
          );
        },
      ),
    );
  }

  Widget _buildComponentTile(
    MatrixTransformationData transform,
    int componentIndex,
    TopomapValueBounds sharedBounds,
  ) {
    final String label = componentIndex < transform.componentLabels.length
        ? transform.componentLabels[componentIndex]
        : '${_isGed ? 'GED' : 'IC'} ${componentIndex + 1}';
    final double? energy = componentIndex < transform.componentEnergies.length
        ? transform.componentEnergies[componentIndex]
        : null;
    final List<TopomapPointValue> points = _componentTopomapPoints(
      transform,
      componentIndex,
    );
    final bool selected = _excluded.contains(componentIndex);
    return InkWell(
      key: ValueKey<String>('ica-component-$componentIndex'),
      child: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: selected
              ? Colors.redAccent.withValues(alpha: 0.12)
              : Colors.white.withValues(alpha: 0.035),
          border: Border.all(
            color: selected
                ? Colors.redAccent
                : Colors.white.withValues(alpha: 0.12),
          ),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                if (!_isGed)
                  Checkbox(
                    key: ValueKey<String>(
                      'ica-component-checkbox-$componentIndex',
                    ),
                    value: selected,
                    onChanged: (bool? value) => setState(() {
                      _previewing = false;
                      value == true
                          ? _excluded.add(componentIndex)
                          : _excluded.remove(componentIndex);
                    }),
                  ),
                Expanded(
                  child: InkWell(
                    key: ValueKey<String>(
                      'ica-component-label-$componentIndex',
                    ),
                    onTap: _isGed
                        ? null
                        : () => _toggleComponent(componentIndex),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text(
                        label,
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: selected
                              ? Colors.white54
                              : icaComponentTraceColor(componentIndex),
                        ),
                      ),
                    ),
                  ),
                ),
                if (energy != null)
                  Text(
                    _isGed
                        ? 'λ ${energy.toStringAsPrecision(4)}'
                        : '${(energy * 100).toStringAsFixed(1)}%',
                    style: const TextStyle(color: Colors.white60, fontSize: 11),
                  ),
              ],
            ),
            Expanded(
              child: InkWell(
                key: ValueKey<String>('ica-component-topo-$componentIndex'),
                onTap: _isGed ? null : () => _toggleComponent(componentIndex),
                child: points.length >= 3
                    ? InterpolatedTopomap(
                        points: points,
                        bounds: _scaleToposSeparately
                            ? (_isGed
                                  ? gedTopographyBounds(points)
                                  : _symmetricBounds(points))
                            : sharedBounds,
                        scale: TopomapColorScale(
                          colors: const <Color>[
                            Color(0xFF26B9F0),
                            Color(0xFF929499),
                            Color(0xFFF45B48),
                          ],
                        ),
                        showLabels: false,
                        sampleDensity: 0.65,
                      )
                    : const Center(
                        child: Text(
                          'Coordinates unavailable',
                          key: ValueKey<String>('ica-missing-coordinates'),
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Colors.white54, fontSize: 11),
                        ),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _createNode() async {
    setState(() => _saving = true);
    try {
      await widget.onCreateNode?.call(Set<int>.from(_excluded));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _toggleComponent(int componentIndex) {
    setState(() {
      _previewing = false;
      _excluded.contains(componentIndex)
          ? _excluded.remove(componentIndex)
          : _excluded.add(componentIndex);
    });
  }

  void _scrollHorizontal(double delta) {
    if (!_horizontalController.hasClients) return;
    _horizontalController.jumpTo(
      (_horizontalController.offset + delta).clamp(
        0.0,
        _horizontalController.position.maxScrollExtent,
      ),
    );
  }

  void _handleTracePointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    final bool control = HardwareKeyboard.instance.isControlPressed;
    final bool shift = HardwareKeyboard.instance.isShiftPressed;
    if (control && shift && event.scrollDelta.dy != 0) {
      _stepWindowSeconds(event.scrollDelta.dy < 0 ? -1 : 1);
    } else if (control && event.scrollDelta.dy != 0) {
      _stepAmplitude(event.scrollDelta.dy < 0 ? 1 : -1);
    } else {
      final double delta =
          event.scrollDelta.dx.abs() > event.scrollDelta.dy.abs()
          ? event.scrollDelta.dx
          : event.scrollDelta.dy;
      _scrollHorizontal(delta);
    }
  }

  void _stepWindowSeconds(int direction) {
    int nearest = 0;
    double distance = double.infinity;
    for (int index = 0; index < _windowOptions.length; index++) {
      final double candidate = (_windowOptions[index] - _windowSeconds).abs();
      if (candidate < distance) {
        distance = candidate;
        nearest = index;
      }
    }
    setState(() {
      _windowSeconds =
          _windowOptions[(nearest + direction).clamp(
            0,
            _windowOptions.length - 1,
          )];
    });
  }

  void _stepAmplitude(int direction) {
    final int current = _amplitudeOptions.indexOf(_verticalScale);
    setState(() {
      _verticalScale =
          _amplitudeOptions[(current + direction).clamp(
            0,
            _amplitudeOptions.length - 1,
          )];
    });
  }
}

TopomapValueBounds _sharedTopomapBounds(
  MatrixTransformationData transform,
  int componentCount, {
  bool robust = false,
}) {
  final List<TopomapPointValue> allPoints = <TopomapPointValue>[];
  if (robust) {
    for (int component = 0; component < componentCount; component++) {
      allPoints.addAll(_componentTopomapPoints(transform, component));
    }
    return gedTopographyBounds(allPoints);
  }
  double maximum = 0;
  for (int component = 0; component < componentCount; component++) {
    for (final TopomapPointValue point in _componentTopomapPoints(
      transform,
      component,
    )) {
      maximum = math.max(maximum, point.value.abs());
    }
  }
  if (maximum == 0) maximum = 1;
  return TopomapValueBounds(min: -maximum, max: maximum);
}

/// Uses winsorized color limits so isolated large sensor weights do not make
/// the rest of a GED component map appear nearly neutral.
TopomapValueBounds gedTopographyBounds(List<TopomapPointValue> points) {
  final List<double> values =
      points
          .map((TopomapPointValue point) => point.value)
          .where((double value) => value.isFinite)
          .toList(growable: false)
        ..sort();
  if (values.isEmpty) {
    return const TopomapValueBounds(min: -1, max: 1);
  }
  final double lower = _percentile(values, 0.10);
  final double upper = _percentile(values, 0.90);
  double maximum = math.max(lower.abs(), upper.abs());
  if (maximum <= 1.0e-12) {
    maximum = values.fold<double>(
      0,
      (double current, double value) => math.max(current, value.abs()),
    );
  }
  if (maximum <= 1.0e-12) maximum = 1;
  return TopomapValueBounds(min: -maximum, max: maximum);
}

double _percentile(List<double> sortedValues, double quantile) {
  if (sortedValues.length == 1) return sortedValues.single;
  final double position = quantile * (sortedValues.length - 1);
  final int lowerIndex = position.floor();
  final int upperIndex = position.ceil();
  if (lowerIndex == upperIndex) return sortedValues[lowerIndex];
  final double fraction = position - lowerIndex;
  return sortedValues[lowerIndex] * (1 - fraction) +
      sortedValues[upperIndex] * fraction;
}

List<TopomapPointValue> _componentTopomapPoints(
  MatrixTransformationData transform,
  int componentIndex,
) {
  final bool usesStoredComponentMaps =
      componentIndex < transform.componentMaps.length &&
      transform.componentMaps[componentIndex].isNotEmpty;
  final List<int> channelIndices = <int>[];
  final List<double> rawValues = <double>[];
  for (
    int channel = 0;
    channel < transform.originalChannelLabels.length;
    channel++
  ) {
    final double? value = usesStoredComponentMaps
        ? (channel < transform.componentMaps[componentIndex].length
              ? transform.componentMaps[componentIndex][channel]
              : null)
        : (channel < transform.mixingMatrix.length &&
                  componentIndex < transform.mixingMatrix[channel].length
              ? transform.mixingMatrix[channel][componentIndex]
              : null);
    if (value == null) continue;
    if (!value.isFinite) continue;
    channelIndices.add(channel);
    rawValues.add(value);
  }
  final List<double> displayValues = usesStoredComponentMaps
      ? _meanCenteredValues(rawValues)
      : meanCenteredIcaTopographyLogValues(rawValues);
  final List<TopomapPointValue> points = <TopomapPointValue>[];
  for (int valueIndex = 0; valueIndex < channelIndices.length; valueIndex++) {
    final int channel = channelIndices[valueIndex];
    final String label = transform.originalChannelLabels[channel];
    final ChannelCoordinate? coordinate =
        ChannelCoordinatesNodeType.coordinateForChannelLabel(
          transform.originalChannelCoordinates,
          label,
        );
    if (coordinate == null) continue;
    points.add(
      TopomapPointValue(
        label: label,
        coordinate: coordinate,
        value: displayValues[valueIndex],
      ),
    );
  }
  return points;
}

List<double> _meanCenteredValues(List<double> values) {
  if (values.isEmpty) return const <double>[];
  final double mean =
      values.reduce((double left, double right) => left + right) /
      values.length;
  return values.map((double value) => value - mean).toList(growable: false);
}

/// Maps each loading x to sign(x) * ln(1 + 100|x|/max|x|) / ln(101)
/// after subtracting the component's mean channel loading.
List<double> meanCenteredIcaTopographyLogValues(List<double> values) {
  if (values.isEmpty) return const <double>[];
  final double mean =
      values.reduce((double a, double b) => a + b) / values.length;
  final List<double> centered = values
      .map((double value) => value - mean)
      .toList(growable: false);
  final double maximum = centered.fold<double>(
    0,
    (double current, double value) => math.max(current, value.abs()),
  );
  if (maximum <= 1.0e-12) {
    return List<double>.filled(values.length, 0.0, growable: false);
  }
  const double compression = 100;
  final double denominator = math.log(1 + compression);
  return centered
      .map((double value) {
        final double magnitude =
            math.log(1 + (compression * (value.abs() / maximum))) / denominator;
        return value.isNegative ? -magnitude : magnitude;
      })
      .toList(growable: false);
}

TopomapValueBounds _symmetricBounds(List<TopomapPointValue> points) {
  double maximum = 0;
  for (final TopomapPointValue point in points) {
    maximum = math.max(maximum, point.value.abs());
  }
  if (maximum == 0) maximum = 1;
  return TopomapValueBounds(min: -maximum, max: maximum);
}

class _StackedTracePainter extends CustomPainter {
  const _StackedTracePainter({
    required this.traces,
    required this.colors,
    required this.excluded,
    required this.verticalScale,
  });

  final List<List<double>> traces;
  final List<Color>? colors;
  final Set<int> excluded;
  final double verticalScale;

  @override
  void paint(Canvas canvas, Size size) {
    if (traces.isEmpty || size.width <= 0 || size.height <= 0) return;
    final double plotWidth = math.max(1, size.width);
    final double rowHeight = size.height / traces.length;
    final Paint gridPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.08)
      ..strokeWidth = 1;
    final Paint tracePaint = Paint()
      ..strokeWidth = 1
      ..style = PaintingStyle.stroke;
    for (int row = 0; row < traces.length; row++) {
      final double centerY = (row + 0.5) * rowHeight;
      canvas.drawLine(
        Offset(0, centerY),
        Offset(size.width, centerY),
        gridPaint,
      );
      final List<double> values = traces[row];
      if (values.length < 2) continue;
      tracePaint.color = excluded.contains(row)
          ? Colors.white.withValues(alpha: 0.16)
          : colors?[row] ?? const Color(0xFF63D4EF);
      double maximum = 0;
      for (final double value in values) {
        if (value.isFinite) maximum = math.max(maximum, value.abs());
      }
      if (maximum == 0) maximum = 1;
      final int columns = math.max(2, plotWidth.floor());
      final Path path = Path();
      for (int column = 0; column < columns; column++) {
        final int sample = ((column / (columns - 1)) * (values.length - 1))
            .round();
        final double x = (column / (columns - 1)) * plotWidth;
        final double y =
            centerY -
            (values[sample] / maximum * verticalScale).clamp(-1.0, 1.0) *
                rowHeight *
                0.38;
        column == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
      }
      canvas.drawPath(path, tracePaint);
    }
  }

  @override
  bool shouldRepaint(covariant _StackedTracePainter oldDelegate) {
    return oldDelegate.traces != traces ||
        oldDelegate.colors != colors ||
        oldDelegate.excluded != excluded ||
        oldDelegate.verticalScale != verticalScale;
  }
}

class _IcaLabelColumn extends StatelessWidget {
  const _IcaLabelColumn({
    required this.labels,
    required this.colors,
    required this.excluded,
  });

  final List<String> labels;
  final List<Color>? colors;
  final Set<int> excluded;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: List<Widget>.generate(labels.length, (int index) {
        return Expanded(
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text(
              labels[index],
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: excluded.contains(index)
                    ? Colors.white24
                    : colors?[index] ?? Colors.white70,
                fontSize: 10,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        );
      }),
    );
  }
}
