/// Message passed across a pipe channel with a string type and dynamic arguments.
class IpcMessage {
  /// Identifies the command or event kind (for example, `'play'`, `'pause'`, or `'error'`).
  final String type;

  /// Immutable list of payload arguments passed with the message.
  final List<dynamic> args;

  /// Creates a [IpcMessage] and freezes [args] so listeners cannot mutate shared data.
  IpcMessage(this.type, [List<dynamic> args = const []])
    : args = List.unmodifiable(args);

  /// timestamp (in milliseconds since epoch) of when message was created
  final DateTime timestamp = DateTime.now();

  /// String representation of IPC Message
  @override
  String toString() =>
      '{IpcMessage type: $type, timestamp: $timestamp, args: $args}';
}
