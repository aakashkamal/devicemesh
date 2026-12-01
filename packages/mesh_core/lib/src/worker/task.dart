import 'dart:typed_data';

/// Input of a task handler.
class TaskInput {
  /// Creates an input.
  const TaskInput({
    required this.chunkId,
    required this.jobId,
    required this.index,
    required this.kind,
    this.params = const {},
    this.data,
  });

  /// Chunk id.
  final String chunkId;

  /// Job id.
  final String jobId;

  /// Chunk index.
  final int index;

  /// Task kind.
  final String kind;

  /// Parameters.
  final Map<String, dynamic> params;

  /// Optional input bytes.
  final Uint8List? data;
}

/// Output of a task handler.
class TaskOutput {
  /// Creates an output.
  const TaskOutput(this.output, {this.data});

  /// JSON-able output.
  final Map<String, dynamic> output;

  /// Optional output bytes.
  final Uint8List? data;
}

/// Handler for one task kind.
typedef TaskHandler = Future<TaskOutput> Function(TaskInput input);
