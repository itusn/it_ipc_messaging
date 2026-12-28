import 'dart:async';

import 'ipc_message.dart';

/// One end of a bi-directional pipe, exposing separate input and output streams.
/// Useful in one-to-many and many-to-many message exchange scenarios.
class IpcPipeEndpoint {
  /// input stream
  final Stream<IpcMessage> input;

  final StreamController<IpcMessage> _outputController =
      StreamController<IpcMessage>.broadcast();

  bool _isDisposed = false;

  IpcPipeEndpoint._({required this.input});

  /// Outbound messages emitted by this endpoint.
  Stream<IpcMessage> get output => _outputController.stream;

  /// is endpoint disposed
  bool get isDisposed => _isDisposed;

  /// Sends a typed message with optional arguments into the pipe.
  /// [type] type of message.
  /// [args] arguments.
  /// [send] calls [sendMessage] internally for consistency.
  void send(String type, [List<dynamic> args = const []]) {
    sendMessage(IpcMessage(type, args));
  }

  /// Sends an [IpcMessage] type message
  void sendMessage(IpcMessage msg) {
    if (_isDisposed || _outputController.isClosed) {
      return;
    }
    _outputController.add(msg);
  }

  /// Closes this endpoint's outbound stream.
  Future<void> dispose() async {
    if (_isDisposed) return;
    _isDisposed = true;
    if (!_outputController.isClosed) {
      await _outputController.close();
    }
  }
}

/// Connects two [IpcPipeEndpoint]s so each side's output feeds the other's input.
/// Messages sent via `serverSide.send(...)` arrive on `clientSide.input`, and messages sent
/// via `clientSide.send(...)` arrive on `serverSide.input`.
class IpcPipeChannel {
  /// Service-side (or first endpoint) of the channel.
  late final IpcPipeEndpoint serverSide;

  /// Client-side (or second endpoint) of the channel.
  late final IpcPipeEndpoint clientSide;

  /// Constructor for IPC Pipe Channel
  IpcPipeChannel() {
    final controllerServerSidetoClientSide =
        StreamController<IpcMessage>.broadcast();
    final controllerClientSidetoServerSide =
        StreamController<IpcMessage>.broadcast();

    serverSide = IpcPipeEndpoint._(
      input: controllerClientSidetoServerSide.stream,
    );
    clientSide = IpcPipeEndpoint._(
      input: controllerServerSidetoClientSide.stream,
    );

    // Forward serverSide outbound -> clientSide inbound
    serverSide.output.listen(
      (msg) {
        if (!controllerServerSidetoClientSide.isClosed) {
          controllerServerSidetoClientSide.add(msg);
        }
      },
      onDone: () {
        if (!controllerServerSidetoClientSide.isClosed) {
          controllerServerSidetoClientSide.close();
        }
      },
    );

    // Forward clientSide outbound -> serverSide inbound
    clientSide.output.listen(
      (msg) {
        if (!controllerClientSidetoServerSide.isClosed) {
          controllerClientSidetoServerSide.add(msg);
        }
      },
      onDone: () {
        if (!controllerClientSidetoServerSide.isClosed) {
          controllerClientSidetoServerSide.close();
        }
      },
    );
  }

  /// Dispose of channel
  Future<void> dispose() async {
    await Future.wait([serverSide.dispose(), clientSide.dispose()]);
  }
}
