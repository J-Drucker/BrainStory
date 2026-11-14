import 'engine_background.dart';

/// Offline Rust analysis without a node, configuration panel, or viewer.
/// Omitted config values use the documented paper-like engine defaults.
Future<Map<String, dynamic>> computeOfflineCoherence({
  required List<List<double>> channels,
  required List<String> channelLabels,
  required double sampleRate,
  List<List<double>>? coordinates,
  Map<String, dynamic> config = const <String, dynamic>{},
}) => _execute(<String, dynamic>{
  'operation': 'analyze',
  'recording': <String, dynamic>{
    'channels': channels,
    'channelLabels': channelLabels,
    'sampleRate': sampleRate,
    if (coordinates != null) 'coordinates': coordinates,
  },
  'config': config,
});

/// Compare selected coherent modes, requiring matching ordered montages.
Future<Map<String, dynamic>> compareOfflineCoherence(
  Map<String, dynamic> left,
  Map<String, dynamic> right, {
  bool allowDifferentFrequencies = false,
}) => _execute(<String, dynamic>{
  'operation': 'compare',
  'left': left,
  'right': right,
  'allowDifferentFrequencies': allowDifferentFrequencies,
});

Future<Map<String, dynamic>> _execute(Map<String, dynamic> request) async {
  final result = await executeBrowserEngine(<String, dynamic>{
    'operation': 'offlineCoherence',
    'request': request,
  });
  if (result == null) {
    throw UnsupportedError(
      'Offline coherence currently requires the desktop engine.',
    );
  }
  return Map<String, dynamic>.from(result as Map);
}
