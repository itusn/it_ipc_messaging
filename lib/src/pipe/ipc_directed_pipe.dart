import 'dart:async';

import 'ipc_message.dart';

/// One-way buffered pipe backed by a single-subscription [StreamController].
///
/// Messages added while no listener is attached are held in [_pending] and
/// flushed as soon as a listener subscribes via [onListen].
class _IpcDirectedPipe {
  /// Buffer for messages emitted before a consumer attaches a listener.
  final List<IpcMessage> _pending = [];

  /// Underlying single-subscription controller delivering messages in FIFO order.
  late final StreamController<IpcMessage> _controller;

  _IpcDirectedPipe() {
    _controller = StreamController<IpcMessage>(onListen: _flushPending);
  }

  /// Incoming stream consumed by the receiving endpoint.
  Stream<IpcMessage> get stream => _controller.stream;

  /// Pushes [message] immediately if a listener is active, or queues it until one attaches.
  void add(IpcMessage message) {
    if (_controller.isClosed) return;
    if (_controller.hasListener) {
      _controller.add(message);
    } else {
      _pending.add(message);
    }
  }

  /// Delivers buffered messages in order when a listener first subscribes.
  void _flushPending() {
    if (_pending.isEmpty || _controller.isClosed) return;
    final queued = List<IpcMessage>.of(_pending);
    _pending.clear();
    for (final msg in queued) {
      if (!_controller.isClosed) {
        _controller.add(msg);
      }
    }
  }

  /// Clears buffered messages and closes the underlying stream controller.
  Future<void> close() async {
    _pending.clear();
    if (!_controller.isClosed) {
      await _controller.close();
    }
  }
}

/// One end of a two-way [IpcDirectedPipeChannel], reading from [input] and writing via [send].
class IpcDirectedPipeEndpoint {
  /// Stream of messages sent by the opposite endpoint.
  final Stream<IpcMessage> input;

  /// Callback that writes an outbound [IpcMessage] into the peer's input pipe.
  final void Function(IpcMessage) emitOutput;

  /// Cleanup hook invoked when this endpoint is disposed.
  final Future<void> Function() onDispose;

  /// Guards against sending or disposing more than once.
  bool _isDisposed = false;

  IpcDirectedPipeEndpoint._({
    required this.input,
    required this.emitOutput,
    required this.onDispose,
  });

  /// Whether this endpoint has already been disposed.
  bool get isDisposed => _isDisposed;

  /// Sends a message with [type] and optional [args] to the connected peer endpoint.
  /// [type] type of message.
  /// [args] arguments.
  /// [send] calls [sendMessage] internally for consistency.
  void send(String type, [List<dynamic> args = const []]) {
    sendMessage(IpcMessage(type, args));
  }

  /// Sends an [IpcMessage] to the connected peer endpoint.
  void sendMessage(IpcMessage msg) {
    if (_isDisposed) return;
    emitOutput(msg);
  }

  /// Marks this endpoint disposed and releases its underlying pipe resource.
  Future<void> dispose() async {
    if (_isDisposed) return;
    _isDisposed = true;
    await onDispose();
  }
}

/// Bi-directional Unix-style pipe connecting [serverSide] and [clientSide].  Useful
/// when messages may be sent while the other side is not ready to receive message. An
/// internal queue ensure messages are not dropped until receiving side is ready to process them.
///
/// Messages sent via `serverSide.send(...)` arrive on `clientSide.input`, and messages sent
/// via `clientSide.send(...)` arrive on `serverSide.input`.
class IpcDirectedPipeChannel {
  /// Directed channel carrying messages from [serverSide] to [clientSide].
  final _IpcDirectedPipe _serverSideToClientSide = _IpcDirectedPipe();

  /// Directed channel carrying messages from [clientSide] to [serverSide].
  final _IpcDirectedPipe _clientSideToServerSide = _IpcDirectedPipe();

  /// Service-side (or first endpoint) of the channel.
  late final IpcDirectedPipeEndpoint serverSide;

  /// Client-side (or second endpoint) of the channel.
  late final IpcDirectedPipeEndpoint clientSide;

  /// Wires [serverSide] and [clientSide] to opposite directional pipes.
  IpcDirectedPipeChannel() {
    serverSide = IpcDirectedPipeEndpoint._(
      input: _clientSideToServerSide.stream,
      emitOutput: _serverSideToClientSide.add,
      onDispose: _clientSideToServerSide.close,
    );
    clientSide = IpcDirectedPipeEndpoint._(
      input: _serverSideToClientSide.stream,
      emitOutput: _clientSideToServerSide.add,
      onDispose: _serverSideToClientSide.close,
    );
  }

  /// Closes both directional pipes and releases buffered messages.
  Future<void> dispose() async {
    await Future.wait([
      _serverSideToClientSide.close(),
      _clientSideToServerSide.close(),
    ]);
  }
}
