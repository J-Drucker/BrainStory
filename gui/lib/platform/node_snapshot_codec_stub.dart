import 'dart:convert';
import '../model/dataset_artifact_snapshot.dart';

Future<DatasetArtifactSnapshot> decodeNodeSnapshotJson(String payload) async =>
    DatasetArtifactSnapshot.fromJson(
      Map<String, dynamic>.from(jsonDecode(payload) as Map),
    );

Future<String> encodeNodeSnapshotJson(Map<String, dynamic> snapshot) async {
  return jsonEncode(snapshot);
}
