import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../model/node.dart';
import 'canvas_logic.dart';
import 'dataset_panel.dart';
import 'visualization_panel.dart';

class _UndoIntent extends Intent {
  const _UndoIntent();
}

enum _KeyboardPane {
  nodeSelector,
  canvas,
  projectActions,
  datasetStatus,
  visualization,
}

class CanvasView extends StatefulWidget {
  const CanvasView({super.key, required this.logic});

  final CanvasLogic logic;

  @override
  State<CanvasView> createState() => _CanvasViewState();
}

class _CanvasViewState extends State<CanvasView> {
  static const bool _showEmbeddedVisualizationPreview = false;

  late final FocusNode _keyboardFocusNode;
  late final ScrollController _verticalScrollController;
  late final ScrollController _horizontalScrollController;
  final GlobalKey _canvasKey = GlobalKey();
  Offset? _selectionStart;
  Offset? _selectionCurrent;
  Offset? _connectionCursor;
  _KeyboardPane _keyboardPane = _KeyboardPane.canvas;
  Timer? _recentJobsCollapseTimer;
  bool _recentJobsCollapsed = true;
  bool _datasetPanelCollapsed = false;

  CanvasLogic get logic => widget.logic;

  @override
  void initState() {
    super.initState();
    _keyboardFocusNode = FocusNode();
    _verticalScrollController = ScrollController();
    _horizontalScrollController = ScrollController();
    logic.runActivity.addListener(_handleRunActivityChange);
  }

  @override
  void dispose() {
    logic.runActivity.removeListener(_handleRunActivityChange);
    _recentJobsCollapseTimer?.cancel();
    _keyboardFocusNode.dispose();
    _verticalScrollController.dispose();
    _horizontalScrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final bool compactRail = constraints.maxWidth < 1200;
        final double expandedSideRailWidth = compactRail ? 300 : 360;
        final double sideRailWidth = _datasetPanelCollapsed
            ? 48
            : expandedSideRailWidth;
        final double leftRailWidth =
            ((constraints.maxWidth - sideRailWidth) * 0.28).clamp(260.0, 340.0);
        final double canvasViewportWidth =
            (constraints.maxWidth - sideRailWidth - leftRailWidth).clamp(
              200.0,
              double.infinity,
            );
        final Size canvasSize = logic.canvasSizeForViewport(
          Size(canvasViewportWidth, constraints.maxHeight),
        );

        return AnimatedBuilder(
          animation: Listenable.merge(<Listenable>[
            logic.runActivity,
            logic.recentRunJobs,
            logic.queuedRunJobs,
            logic.processingResponsiveness,
            logic.visualizerPriorityActive,
          ]),
          builder: (BuildContext context, Widget? child) {
            final RunActivity? runActivity = logic.runActivity.value;
            return Stack(
              children: <Widget>[
                Shortcuts(
                  shortcuts: const <ShortcutActivator, Intent>{
                    SingleActivator(LogicalKeyboardKey.delete):
                        ActivateIntent(),
                    SingleActivator(LogicalKeyboardKey.keyZ, control: true):
                        _UndoIntent(),
                  },
                  child: Actions(
                    actions: <Type, Action<Intent>>{
                      ActivateIntent: CallbackAction<ActivateIntent>(
                        onInvoke: (ActivateIntent intent) {
                          if (logic.selectedMutationBlocked) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'That edit touches a node or wire used by the active job.',
                                ),
                              ),
                            );
                            return null;
                          }
                          setState(() {
                            if (logic.selectedConnectionIndex != null) {
                              logic.deleteSelectedConnection();
                            } else {
                              logic.deleteSelected();
                            }
                          });
                          return null;
                        },
                      ),
                      _UndoIntent: CallbackAction<_UndoIntent>(
                        onInvoke: (_UndoIntent intent) {
                          if (logic.runActivity.value != null) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'Undo is paused until the active job finishes.',
                                ),
                              ),
                            );
                            return null;
                          }
                          String? label;
                          setState(() {
                            label = logic.undoLast();
                          });
                          if (label != null && context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text('Undid $label.')),
                            );
                          }
                          return null;
                        },
                      ),
                    },
                    child: Focus(
                      focusNode: _keyboardFocusNode,
                      autofocus: true,
                      onKeyEvent: _handleKeyboardEvent,
                      child: Row(
                        children: <Widget>[
                          logic.sidebar(
                            width: leftRailWidth,
                            update: () => setState(() {}),
                          ),
                          Expanded(
                            child: ClipRect(
                              child: Scrollbar(
                                controller: _verticalScrollController,
                                thumbVisibility: true,
                                child: SingleChildScrollView(
                                  controller: _verticalScrollController,
                                  primary: false,
                                  scrollDirection: Axis.vertical,
                                  child: Scrollbar(
                                    controller: _horizontalScrollController,
                                    thumbVisibility: true,
                                    notificationPredicate:
                                        (ScrollNotification notification) {
                                          return notification.metrics.axis ==
                                              Axis.horizontal;
                                        },
                                    child: SingleChildScrollView(
                                      controller: _horizontalScrollController,
                                      primary: false,
                                      scrollDirection: Axis.horizontal,
                                      child: MouseRegion(
                                        onHover: (PointerHoverEvent event) {
                                          if (!logic.hasConnectionDraft) return;
                                          setState(() {
                                            _connectionCursor =
                                                _globalToRawCanvasOffset(
                                                  event.position,
                                                );
                                          });
                                        },
                                        child: GestureDetector(
                                          onTapDown: (TapDownDetails details) {
                                            _keyboardFocusNode.requestFocus();
                                            final Offset canvasOffset =
                                                _globalToRawCanvasOffset(
                                                  details.globalPosition,
                                                );
                                            setState(() {
                                              _connectionCursor = canvasOffset;
                                              if (logic.hasConnectionDraft) {
                                                logic.clearConnectionDraft();
                                                return;
                                              }
                                              if (HardwareKeyboard
                                                      .instance
                                                      .isControlPressed &&
                                                  logic.deleteConnectionAt(
                                                    canvasOffset,
                                                  )) {
                                                return;
                                              }
                                              if (!logic.selectConnectionAt(
                                                canvasOffset,
                                              )) {
                                                logic.selectedConnectionIndex =
                                                    null;
                                                logic.selectedNodeIds.clear();
                                                logic.selectedNodeId = null;
                                              }
                                            });
                                          },
                                          onTap: () {
                                            if (!logic.hasConnectionDraft) {
                                              return;
                                            }
                                            setState(() {
                                              logic.clearConnectionDraft();
                                            });
                                          },
                                          onPanStart:
                                              (DragStartDetails details) {
                                                _keyboardFocusNode
                                                    .requestFocus();
                                                final Offset canvasOffset =
                                                    _globalToRawCanvasOffset(
                                                      details.globalPosition,
                                                    );
                                                setState(() {
                                                  _selectionStart =
                                                      canvasOffset;
                                                  _selectionCurrent =
                                                      canvasOffset;
                                                  logic.selectedConnectionIndex =
                                                      null;
                                                  logic.clearConnectionDraft();
                                                });
                                              },
                                          onPanUpdate:
                                              (DragUpdateDetails details) {
                                                final Offset canvasOffset =
                                                    _globalToRawCanvasOffset(
                                                      details.globalPosition,
                                                    );
                                                setState(() {
                                                  _selectionCurrent =
                                                      canvasOffset;
                                                });
                                              },
                                          onPanEnd: (DragEndDetails details) {
                                            final Offset? start =
                                                _selectionStart;
                                            final Offset? current =
                                                _selectionCurrent;
                                            setState(() {
                                              _selectionStart = null;
                                              _selectionCurrent = null;
                                              if (start != null &&
                                                  current != null) {
                                                logic.selectNodesInRect(
                                                  Rect.fromPoints(
                                                    start,
                                                    current,
                                                  ).inflate(2),
                                                );
                                              }
                                            });
                                          },
                                          onPanCancel: () {
                                            setState(() {
                                              _selectionStart = null;
                                              _selectionCurrent = null;
                                            });
                                          },
                                          onSecondaryTapDown:
                                              (TapDownDetails details) {
                                                setState(() {
                                                  if (logic
                                                      .hasConnectionDraft) {
                                                    logic
                                                        .clearConnectionDraft();
                                                    return;
                                                  }
                                                  if (!logic.selectConnectionAt(
                                                    _globalToRawCanvasOffset(
                                                      details.globalPosition,
                                                    ),
                                                  )) {
                                                    logic.selectedConnectionIndex =
                                                        null;
                                                  }
                                                });
                                              },
                                          child: SizedBox(
                                            key: _canvasKey,
                                            width: canvasSize.width,
                                            height: canvasSize.height,
                                            child: Stack(
                                              children: <Widget>[
                                                ...logic.nodeGroupWidgets(
                                                  update: () => setState(() {}),
                                                ),
                                                ...logic.connectionWidgets(),
                                                if (logic.hasConnectionDraft &&
                                                    _connectionCursor != null)
                                                  logic.connectionDraftWidget(
                                                    _connectionCursor!,
                                                  )!,
                                                ...logic.nodeWidgets(
                                                  context: context,
                                                  update: () => setState(() {}),
                                                  translateDropOffset:
                                                      _globalToCanvasOffset,
                                                  openVisualizationWindow:
                                                      _openVisualizationWindow,
                                                ),
                                                if (_selectionStart != null &&
                                                    _selectionCurrent != null)
                                                  Positioned.fromRect(
                                                    rect: Rect.fromPoints(
                                                      _selectionStart!,
                                                      _selectionCurrent!,
                                                    ),
                                                    child: IgnorePointer(
                                                      child: DecoratedBox(
                                                        decoration: BoxDecoration(
                                                          color:
                                                              const Color(
                                                                0xFF6DD3FF,
                                                              ).withValues(
                                                                alpha: 0.10,
                                                              ),
                                                          border: Border.all(
                                                            color:
                                                                const Color(
                                                                  0xFF6DD3FF,
                                                                ).withValues(
                                                                  alpha: 0.88,
                                                                ),
                                                            width: 1.5,
                                                          ),
                                                          borderRadius:
                                                              BorderRadius.circular(
                                                                4,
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
                              ),
                            ),
                          ),
                          SizedBox(
                            width: sideRailWidth,
                            child: _datasetPanelCollapsed
                                ? ColoredBox(
                                    color: Colors.grey.shade900,
                                    child: Align(
                                      alignment: Alignment.topCenter,
                                      child: Padding(
                                        padding: const EdgeInsets.only(top: 8),
                                        child: IconButton(
                                          tooltip: 'Show datasets',
                                          padding: EdgeInsets.zero,
                                          constraints: const BoxConstraints(
                                            minWidth: 40,
                                            minHeight: 40,
                                          ),
                                          onPressed: () {
                                            setState(() {
                                              _datasetPanelCollapsed = false;
                                            });
                                          },
                                          icon: const Icon(Icons.chevron_left),
                                        ),
                                      ),
                                    ),
                                  )
                                : Column(
                                    children: <Widget>[
                                      Expanded(
                                        child: DatasetPanel(
                                          logic: logic,
                                          onChanged: () => setState(() {}),
                                          onCollapse: () {
                                            setState(() {
                                              _datasetPanelCollapsed = true;
                                            });
                                          },
                                        ),
                                      ),
                                      if (_showEmbeddedVisualizationPreview)
                                        Expanded(
                                          flex: 2,
                                          child: VisualizationPanel(
                                            logic: logic,
                                            onChanged: () => setState(() {}),
                                          ),
                                        ),
                                      ConstrainedBox(
                                        constraints: BoxConstraints(
                                          maxHeight:
                                              constraints.maxHeight * 0.42,
                                        ),
                                        child: SingleChildScrollView(
                                          child: logic.projectActions(
                                            publish: () async {
                                              await logic.showPublishDialog(
                                                context,
                                              );
                                            },
                                            memory: () async {
                                              await logic
                                                  .showMemoryManagerDialog(
                                                    context,
                                                    update: () =>
                                                        setState(() {}),
                                                  );
                                            },
                                            runAll: () {
                                              unawaited(
                                                logic.runAllFromUi(
                                                  context: context,
                                                  update: () => setState(() {}),
                                                ),
                                              );
                                            },
                                            load: () async {
                                              await logic.loadBrainStory(
                                                context,
                                              );
                                              if (mounted) {
                                                setState(() {});
                                              }
                                            },
                                            export: () async {
                                              await logic.exportBrainStory(
                                                context,
                                              );
                                            },
                                            clear: () {
                                              if (logic.hasActiveRun) {
                                                ScaffoldMessenger.of(
                                                  context,
                                                ).showSnackBar(
                                                  const SnackBar(
                                                    content: Text(
                                                      'New project is paused until the active job finishes.',
                                                    ),
                                                  ),
                                                );
                                                return;
                                              }
                                              setState(() => logic.clearAll());
                                            },
                                            update: () => setState(() {}),
                                          ),
                                        ),
                                      ),
                                      _RecentJobsPanel(
                                        runActivity: runActivity,
                                        jobs: logic.recentRunJobs.value,
                                        queuedJobs: logic.queuedRunJobs.value,
                                        processingResponsiveness: logic
                                            .processingResponsiveness
                                            .value,
                                        visualizerPriorityActive: logic
                                            .visualizerPriorityActive
                                            .value,
                                        collapsed: _recentJobsCollapsed,
                                        onToggleCollapsed:
                                            _toggleRecentJobsCollapsed,
                                        onCancelRun: logic.cancelCurrentRun,
                                        cancelRequested:
                                            logic.runCancellationRequested,
                                      ),
                                    ],
                                  ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Offset _globalToCanvasOffset(Offset globalOffset) {
    final RenderBox? renderBox =
        _canvasKey.currentContext?.findRenderObject() as RenderBox?;
    if (renderBox == null) {
      return globalOffset;
    }
    final Offset localOffset = renderBox.globalToLocal(globalOffset);
    final bool altSnapOverride = HardwareKeyboard.instance.isAltPressed;
    if (altSnapOverride) {
      return localOffset;
    }
    return logic.snapToGrid(localOffset);
  }

  void _handleRunActivityChange() {
    final bool running = logic.runActivity.value != null;
    if (running) {
      _recentJobsCollapseTimer?.cancel();
      if (_recentJobsCollapsed && mounted) {
        setState(() {
          _recentJobsCollapsed = false;
        });
      }
      return;
    }
    _scheduleRecentJobsCollapse();
  }

  void _scheduleRecentJobsCollapse() {
    _recentJobsCollapseTimer?.cancel();
    if (logic.recentRunJobs.value.isEmpty) {
      return;
    }
    _recentJobsCollapseTimer = Timer(const Duration(seconds: 10), () {
      if (!mounted || logic.runActivity.value != null) {
        return;
      }
      setState(() {
        _recentJobsCollapsed = true;
      });
    });
  }

  void _toggleRecentJobsCollapsed() {
    setState(() {
      _recentJobsCollapsed = !_recentJobsCollapsed;
    });
    if (_recentJobsCollapsed) {
      _scheduleRecentJobsCollapse();
    } else {
      _recentJobsCollapseTimer?.cancel();
    }
  }

  Offset _globalToRawCanvasOffset(Offset globalOffset) {
    final RenderBox? renderBox =
        _canvasKey.currentContext?.findRenderObject() as RenderBox?;
    if (renderBox == null) {
      return globalOffset;
    }
    return renderBox.globalToLocal(globalOffset);
  }

  KeyEventResult _handleKeyboardEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) {
      return KeyEventResult.ignored;
    }

    final LogicalKeyboardKey key = event.logicalKey;
    if (key == LogicalKeyboardKey.escape && logic.hasConnectionDraft) {
      setState(logic.clearConnectionDraft);
      return KeyEventResult.handled;
    }
    if ((key == LogicalKeyboardKey.altLeft ||
            key == LogicalKeyboardKey.altRight) &&
        _keyboardPane == _KeyboardPane.canvas) {
      _showFocusedNodeContextMenu();
      return KeyEventResult.handled;
    }
    if (HardwareKeyboard.instance.isAltPressed) {
      final _KeyboardPane? pane = _keyboardPaneForAltShortcut(key);
      if (pane != null) {
        setState(() {
          _keyboardPane = pane;
        });
        return KeyEventResult.handled;
      }
    }

    if (key == LogicalKeyboardKey.tab) {
      setState(() {
        _cycleKeyboardPane(reverse: HardwareKeyboard.instance.isShiftPressed);
      });
      return KeyEventResult.handled;
    }

    if (_keyboardPane != _KeyboardPane.canvas) {
      return KeyEventResult.ignored;
    }

    if (HardwareKeyboard.instance.isControlPressed &&
        key == LogicalKeyboardKey.enter) {
      _openFocusedNodeParameters();
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.enter) {
      _activateFocusedNode();
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.arrowUp ||
        key == LogicalKeyboardKey.arrowDown ||
        key == LogicalKeyboardKey.arrowLeft ||
        key == LogicalKeyboardKey.arrowRight) {
      _moveKeyboardNodeFocus(key);
      return KeyEventResult.handled;
    }

    return KeyEventResult.ignored;
  }

  _KeyboardPane? _keyboardPaneForAltShortcut(LogicalKeyboardKey key) {
    switch (key) {
      case LogicalKeyboardKey.digit1:
      case LogicalKeyboardKey.numpad1:
        return _KeyboardPane.nodeSelector;
      case LogicalKeyboardKey.digit2:
      case LogicalKeyboardKey.numpad2:
        return _KeyboardPane.canvas;
      case LogicalKeyboardKey.digit3:
      case LogicalKeyboardKey.numpad3:
        return _KeyboardPane.projectActions;
      case LogicalKeyboardKey.digit4:
      case LogicalKeyboardKey.numpad4:
        return _KeyboardPane.datasetStatus;
      case LogicalKeyboardKey.digit5:
      case LogicalKeyboardKey.numpad5:
        return _KeyboardPane.visualization;
      default:
        return null;
    }
  }

  void _cycleKeyboardPane({required bool reverse}) {
    final List<_KeyboardPane> panes = _KeyboardPane.values;
    final int currentIndex = panes.indexOf(_keyboardPane);
    final int offset = reverse ? -1 : 1;
    int nextIndex = currentIndex + offset;
    if (nextIndex < 0) {
      nextIndex = panes.length - 1;
    } else if (nextIndex >= panes.length) {
      nextIndex = 0;
    }
    _keyboardPane = panes[nextIndex];
  }

  void _moveKeyboardNodeFocus(LogicalKeyboardKey key) {
    if (logic.nodes.isEmpty) {
      return;
    }
    final NodeModel current =
        logic.keyboardFocusedNode ??
        _nodeById(logic.selectedNodeId) ??
        logic.nodes.first;
    final NodeModel next =
        _nearestNodeInDirection(current, key) ??
        _wrappedNodeInDirection(current, key);
    setState(() {
      logic.setKeyboardFocusedNode(next);
    });
    _scrollNodeIntoView(next);
  }

  void _activateFocusedNode() {
    if (logic.nodes.isEmpty) {
      return;
    }
    final NodeModel node =
        logic.keyboardFocusedNode ??
        _nodeById(logic.selectedNodeId) ??
        logic.nodes.first;
    final bool selectedSingleNode =
        logic.selectedNodeId == node.id && logic.selectedNodeIds.length <= 1;
    if (selectedSingleNode && logic.hasVisualizationOutput(node)) {
      _openVisualizationWindow(node);
      return;
    }
    setState(() {
      logic.activateNodeFromKeyboard(node);
    });
  }

  void _openFocusedNodeParameters() {
    if (logic.nodes.isEmpty) {
      return;
    }
    final NodeModel node =
        logic.keyboardFocusedNode ??
        _nodeById(logic.selectedNodeId) ??
        logic.nodes.first;
    setState(() {
      logic.setKeyboardFocusedNode(node);
    });
    logic.openNodeEditorFromKeyboard(
      context: context,
      node: node,
      update: () => setState(() {}),
    );
  }

  void _showFocusedNodeContextMenu() {
    final NodeModel? node =
        logic.keyboardFocusedNode ??
        _nodeById(logic.selectedNodeId) ??
        (logic.nodes.isEmpty ? null : logic.nodes.first);
    if (node == null) {
      return;
    }
    final RenderBox? renderBox =
        _canvasKey.currentContext?.findRenderObject() as RenderBox?;
    if (renderBox == null) {
      return;
    }
    final Offset globalPosition = renderBox.localToGlobal(
      node.position + const Offset(80, 36),
    );
    setState(() {
      logic.setKeyboardFocusedNode(node);
      logic.selectedNodeId = node.id;
      logic.selectedNodeIds
        ..clear()
        ..add(node.id);
    });
    unawaited(
      logic.showNodeContextMenu(
        context: context,
        node: node,
        globalPosition: globalPosition,
        update: () => setState(() {}),
        openVisualizationWindow: _openVisualizationWindow,
      ),
    );
  }

  NodeModel? _nearestNodeInDirection(
    NodeModel current,
    LogicalKeyboardKey key,
  ) {
    final Offset currentCenter = _nodeCenter(current);
    NodeModel? best;
    double? bestScore;
    for (final NodeModel candidate in logic.nodes) {
      if (candidate.id == current.id) {
        continue;
      }
      final Offset delta = _nodeCenter(candidate) - currentCenter;
      final double primaryDistance;
      final double perpendicularDistance;
      if (key == LogicalKeyboardKey.arrowRight) {
        if (delta.dx <= 0) continue;
        primaryDistance = delta.dx;
        perpendicularDistance = delta.dy.abs();
      } else if (key == LogicalKeyboardKey.arrowLeft) {
        if (delta.dx >= 0) continue;
        primaryDistance = -delta.dx;
        perpendicularDistance = delta.dy.abs();
      } else if (key == LogicalKeyboardKey.arrowDown) {
        if (delta.dy <= 0) continue;
        primaryDistance = delta.dy;
        perpendicularDistance = delta.dx.abs();
      } else {
        if (delta.dy >= 0) continue;
        primaryDistance = -delta.dy;
        perpendicularDistance = delta.dx.abs();
      }
      final double score = primaryDistance + (perpendicularDistance * 0.65);
      if (bestScore == null || score < bestScore) {
        best = candidate;
        bestScore = score;
      }
    }
    return best;
  }

  NodeModel _wrappedNodeInDirection(NodeModel current, LogicalKeyboardKey key) {
    final List<NodeModel> ordered = List<NodeModel>.from(logic.nodes);
    if (key == LogicalKeyboardKey.arrowRight ||
        key == LogicalKeyboardKey.arrowLeft) {
      ordered.sort((NodeModel a, NodeModel b) {
        final int xCompare = a.position.dx.compareTo(b.position.dx);
        return xCompare == 0
            ? a.position.dy.compareTo(b.position.dy)
            : xCompare;
      });
    } else {
      ordered.sort((NodeModel a, NodeModel b) {
        final int yCompare = a.position.dy.compareTo(b.position.dy);
        return yCompare == 0
            ? a.position.dx.compareTo(b.position.dx)
            : yCompare;
      });
    }
    final int currentIndex = ordered.indexWhere(
      (NodeModel node) => node.id == current.id,
    );
    if (currentIndex < 0) {
      return ordered.first;
    }
    final int offset =
        key == LogicalKeyboardKey.arrowLeft || key == LogicalKeyboardKey.arrowUp
        ? -1
        : 1;
    return ordered[(currentIndex + offset) % ordered.length];
  }

  Offset _nodeCenter(NodeModel node) {
    return node.position + const Offset(80, 36);
  }

  NodeModel? _nodeById(String? id) {
    if (id == null) {
      return null;
    }
    for (final NodeModel node in logic.nodes) {
      if (node.id == id) {
        return node;
      }
    }
    return null;
  }

  void _scrollNodeIntoView(NodeModel node) {
    const double nodeWidth = 160;
    const double nodeHeight = 72;
    const double margin = 48;
    if (_horizontalScrollController.hasClients) {
      final double current = _horizontalScrollController.offset;
      final double viewport =
          _horizontalScrollController.position.viewportDimension;
      double target = current;
      if (node.position.dx < current + margin) {
        target = (node.position.dx - margin)
            .clamp(0, _horizontalScrollController.position.maxScrollExtent)
            .toDouble();
      } else if (node.position.dx + nodeWidth > current + viewport - margin) {
        target = (node.position.dx + nodeWidth + margin - viewport)
            .clamp(0, _horizontalScrollController.position.maxScrollExtent)
            .toDouble();
      }
      if (target != current) {
        _horizontalScrollController.jumpTo(target);
      }
    }
    if (_verticalScrollController.hasClients) {
      final double current = _verticalScrollController.offset;
      final double viewport =
          _verticalScrollController.position.viewportDimension;
      double target = current;
      if (node.position.dy < current + margin) {
        target = (node.position.dy - margin)
            .clamp(0, _verticalScrollController.position.maxScrollExtent)
            .toDouble();
      } else if (node.position.dy + nodeHeight > current + viewport - margin) {
        target = (node.position.dy + nodeHeight + margin - viewport)
            .clamp(0, _verticalScrollController.position.maxScrollExtent)
            .toDouble();
      }
      if (target != current) {
        _verticalScrollController.jumpTo(target);
      }
    }
  }

  void _openVisualizationWindow(NodeModel node) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (BuildContext context) =>
            VisualizationFullscreenPage(logic: logic, nodeId: node.id),
      ),
    );
  }
}

class _RecentJobsPanel extends StatefulWidget {
  const _RecentJobsPanel({
    required this.runActivity,
    required this.jobs,
    required this.queuedJobs,
    required this.processingResponsiveness,
    required this.visualizerPriorityActive,
    required this.collapsed,
    required this.onToggleCollapsed,
    required this.onCancelRun,
    required this.cancelRequested,
  });

  final RunActivity? runActivity;
  final List<RunJobEntry> jobs;
  final List<RunJobEntry> queuedJobs;
  final ProcessingResponsiveness processingResponsiveness;
  final bool visualizerPriorityActive;
  final bool collapsed;
  final VoidCallback onToggleCollapsed;
  final VoidCallback onCancelRun;
  final bool cancelRequested;

  @override
  State<_RecentJobsPanel> createState() => _RecentJobsPanelState();
}

class _RecentJobsPanelState extends State<_RecentJobsPanel> {
  String? _copiedKey;

  RunActivity? get runActivity => widget.runActivity;
  List<RunJobEntry> get jobs => widget.jobs;
  List<RunJobEntry> get queuedJobs => widget.queuedJobs;
  ProcessingResponsiveness get processingResponsiveness =>
      widget.processingResponsiveness;
  bool get visualizerPriorityActive => widget.visualizerPriorityActive;

  @override
  Widget build(BuildContext context) {
    if (runActivity == null &&
        !visualizerPriorityActive &&
        queuedJobs.isEmpty &&
        jobs.isEmpty) {
      return const SizedBox.shrink();
    }

    if (widget.collapsed && runActivity == null && !visualizerPriorityActive) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
        child: SizedBox(
          width: double.infinity,
          child: FilledButton.tonalIcon(
            onPressed: widget.onToggleCollapsed,
            icon: const Icon(Icons.history, size: 18),
            label: Text('Recent jobs (${jobs.length})'),
            style: FilledButton.styleFrom(
              backgroundColor: Colors.black.withValues(alpha: 0.72),
              foregroundColor: Colors.white,
            ),
          ),
        ),
      );
    }

    final double panelHeight = (MediaQuery.sizeOf(context).height * 0.30).clamp(
      180.0,
      300.0,
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      child: ConstrainedBox(
        constraints: BoxConstraints.tightFor(height: panelHeight),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.84),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
            boxShadow: const <BoxShadow>[
              BoxShadow(
                color: Color(0x66000000),
                blurRadius: 18,
                offset: Offset(0, 8),
              ),
            ],
          ),
          child: Column(
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 8, 6, 4),
                child: Row(
                  children: <Widget>[
                    const Expanded(
                      child: Text(
                        'Recent jobs',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (runActivity != null)
                      IconButton(
                        onPressed: widget.cancelRequested
                            ? null
                            : widget.onCancelRun,
                        icon: Icon(
                          widget.cancelRequested
                              ? Icons.hourglass_top
                              : Icons.stop_circle_outlined,
                          size: 18,
                        ),
                        tooltip: widget.cancelRequested
                            ? 'Cancel requested'
                            : 'Cancel analysis',
                        visualDensity: VisualDensity.compact,
                      ),
                    IconButton(
                      onPressed: () => _copyText(
                        context,
                        key: 'all',
                        _recentJobsClipboardText(),
                        message: 'Copied recent jobs.',
                      ),
                      icon: Icon(
                        _copiedKey == 'all' ? Icons.check : Icons.copy,
                        size: 18,
                      ),
                      color: Colors.white70,
                      tooltip: 'Copy recent jobs',
                      visualDensity: VisualDensity.compact,
                    ),
                    IconButton(
                      onPressed: widget.onToggleCollapsed,
                      icon: const Icon(Icons.expand_more),
                      color: Colors.white70,
                      tooltip: 'Collapse',
                      visualDensity: VisualDensity.compact,
                    ),
                  ],
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      if (runActivity != null) ...<Widget>[
                        _RecentJobCard(
                          title: runActivity!.label,
                          detail: runActivity!.detail,
                          statusLabel: _activityStatusLabel(runActivity!),
                          color: _activityStatusColor(runActivity!),
                          onCopy: () => _copyText(
                            context,
                            key: 'activity',
                            _activityClipboardText(runActivity!),
                          ),
                          copied: _copiedKey == 'activity',
                        ),
                        const SizedBox(height: 8),
                      ],
                      if (visualizerPriorityActive) ...<Widget>[
                        _RecentJobCard(
                          title: 'Visualizer priority',
                          detail:
                              'Visualizer work is running monolithically; queued processing is paused.',
                          statusLabel: 'Priority',
                          color: const Color(0xFFFFD166),
                          onCopy: () => _copyText(
                            context,
                            key: 'visualizer-priority',
                            'Priority: Visualizer priority\nVisualizer work is running monolithically; queued processing is paused.',
                          ),
                          copied: _copiedKey == 'visualizer-priority',
                        ),
                        const SizedBox(height: 8),
                      ],
                      if (runActivity != null) ...<Widget>[
                        _RecentJobCard(
                          title: 'Execution chunking',
                          detail:
                              '${processingResponsiveness.label}: ${processingResponsiveness.description}',
                          statusLabel: processingResponsiveness.label,
                          color: const Color(0xFF6DD3FF),
                          onCopy: () => _copyText(
                            context,
                            key: 'execution-chunking',
                            'Execution chunking: ${processingResponsiveness.label}\n${processingResponsiveness.description}',
                          ),
                          copied: _copiedKey == 'execution-chunking',
                        ),
                        const SizedBox(height: 8),
                      ],
                      if (queuedJobs.isNotEmpty) ...<Widget>[
                        ...queuedJobs.map(
                          (RunJobEntry job) => Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: _RecentJobCard(
                              title: job.label,
                              detail: job.detail,
                              statusLabel: 'Queued',
                              color: const Color(0xFFC0CAD4),
                              onCopy: () => _copyText(
                                context,
                                key: 'queued-${job.label}-${job.detail}',
                                _jobClipboardText(job, statusLabel: 'Queued'),
                              ),
                              copied:
                                  _copiedKey ==
                                  'queued-${job.label}-${job.detail}',
                            ),
                          ),
                        ),
                      ],
                      if (jobs.isEmpty && queuedJobs.isEmpty)
                        const Text(
                          'No completed jobs yet.',
                          style: TextStyle(color: Colors.white60),
                        )
                      else
                        ...jobs.map(
                          (RunJobEntry job) => Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: _RecentJobCard(
                              title: job.label,
                              detail: _jobDetail(job),
                              statusLabel: job.state == RunJobState.done
                                  ? 'Done'
                                  : job.state == RunJobState.canceled
                                  ? 'Canceled'
                                  : 'Failed',
                              color: job.state == RunJobState.done
                                  ? const Color(0xFF43C26B)
                                  : job.state == RunJobState.canceled
                                  ? const Color(0xFFFFD166)
                                  : const Color(0xFFFF8A65),
                              onCopy: () => _copyText(
                                context,
                                key:
                                    'recent-${job.label}-${job.detail}-${job.finishedAt?.microsecondsSinceEpoch}',
                                _jobClipboardText(
                                  job,
                                  statusLabel: job.state == RunJobState.done
                                      ? 'Done'
                                      : job.state == RunJobState.canceled
                                      ? 'Canceled'
                                      : 'Failed',
                                  detail: _jobDetail(job),
                                ),
                              ),
                              copied:
                                  _copiedKey ==
                                  'recent-${job.label}-${job.detail}-${job.finishedAt?.microsecondsSinceEpoch}',
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _jobDetail(RunJobEntry job) {
    final String base = job.detail.trim();
    final int seconds = job.elapsed.inSeconds;
    final String durationLabel = seconds <= 0 ? '<1s' : '${seconds}s';
    return base.isEmpty
        ? 'Finished in $durationLabel.'
        : '$base • $durationLabel';
  }

  String _recentJobsClipboardText() {
    final List<String> lines = <String>['BrainStory recent jobs'];
    if (runActivity != null) {
      lines.add(_activityClipboardText(runActivity!));
    }
    if (visualizerPriorityActive) {
      lines.add(
        'Priority: Visualizer priority\nVisualizer work is running monolithically; queued processing is paused.',
      );
    }
    if (runActivity != null) {
      lines.add(
        'Execution chunking: ${processingResponsiveness.label}\n${processingResponsiveness.description}',
      );
    }
    for (final RunJobEntry job in queuedJobs) {
      lines.add(_jobClipboardText(job, statusLabel: 'Queued'));
    }
    for (final RunJobEntry job in jobs) {
      lines.add(
        _jobClipboardText(
          job,
          statusLabel: job.state == RunJobState.done
              ? 'Done'
              : job.state == RunJobState.canceled
              ? 'Canceled'
              : 'Failed',
          detail: _jobDetail(job),
        ),
      );
    }
    if (lines.length == 1) {
      lines.add('No recent jobs.');
    }
    return lines.join('\n\n');
  }

  String _activityClipboardText(RunActivity activity) {
    final String detail = activity.detail.trim();
    final String label = _activityStatusLabel(activity);
    return detail.isEmpty
        ? '$label: ${activity.label}'
        : '$label: ${activity.label}\n$detail';
  }

  String _jobClipboardText(
    RunJobEntry job, {
    required String statusLabel,
    String? detail,
  }) {
    final String resolvedDetail = (detail ?? job.detail).trim();
    return resolvedDetail.isEmpty
        ? '$statusLabel: ${job.label}'
        : '$statusLabel: ${job.label}\n$resolvedDetail';
  }

  Future<void> _copyText(
    BuildContext context,
    String text, {
    required String key,
    String message = 'Copied job details.',
  }) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) {
      setState(() {
        _copiedKey = key;
      });
      Future<void>.delayed(const Duration(seconds: 2), () {
        if (mounted && _copiedKey == key) {
          setState(() {
            _copiedKey = null;
          });
        }
      });
    }
    if (context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    }
  }

  String _activityStatusLabel(RunActivity activity) {
    return switch (activity.phase) {
      RunActivityPhase.initializing => 'Preparing',
      RunActivityPhase.running => 'Running',
      RunActivityPhase.finalizing => 'Committing',
    };
  }

  Color _activityStatusColor(RunActivity activity) {
    return switch (activity.phase) {
      RunActivityPhase.initializing => const Color(0xFFFFD166),
      RunActivityPhase.running => const Color(0xFF7FE36A),
      RunActivityPhase.finalizing => const Color(0xFF6DD3FF),
    };
  }
}

class _RecentJobCard extends StatelessWidget {
  const _RecentJobCard({
    required this.title,
    required this.detail,
    required this.statusLabel,
    required this.color,
    this.onCopy,
    this.copied = false,
  });

  final String title;
  final String detail;
  final String statusLabel;
  final Color color;
  final VoidCallback? onCopy;
  final bool copied;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: color.withValues(alpha: 0.65)),
                  ),
                  child: Text(
                    statusLabel,
                    style: TextStyle(
                      color: color,
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: SelectableText(
                    title,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (onCopy != null)
                  IconButton(
                    onPressed: onCopy,
                    icon: Icon(copied ? Icons.check : Icons.copy, size: 16),
                    color: Colors.white60,
                    tooltip: copied ? 'Copied' : 'Copy job details',
                    visualDensity: VisualDensity.compact,
                    constraints: const BoxConstraints(
                      minWidth: 32,
                      minHeight: 32,
                    ),
                    padding: EdgeInsets.zero,
                  ),
              ],
            ),
            if (detail.trim().isNotEmpty) ...<Widget>[
              const SizedBox(height: 6),
              SelectableText(
                detail,
                style: const TextStyle(
                  color: Colors.white70,
                  fontSize: 12,
                  height: 1.25,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
