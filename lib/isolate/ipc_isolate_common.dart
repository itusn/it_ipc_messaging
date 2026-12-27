import '../pipe/ipc_message.dart';
import 'ipc_isolate_registry.dart';

// ----------------------------------------------------------------------------
/// Internal task ID counter
int _ipcIsolateInternalTaskIdCounter = 1000;

// ----------------------------------------------------------------------------
/// [IpcIsolateWorkerMethod] function definition for Isolate Task Worker
typedef IpcIsolateWorkerMethod = dynamic Function(IpcIsolateWorker worker);

// ----------------------------------------------------------------------------
/// [IpcMessageHandler] function definition for handling messages between parent and isolate worker
/// If message handler returns false, subsequent message handlers are not called.
typedef IpcMessageHandler = dynamic Function(IpcMessage msg);

// ----------------------------------------------------------------------------
/// [IpcIsolateProgressCallback] provides updates to parent caller on progress of spawned isolate task
/// [percentage] - (Optional) percentage of isolate task completed
/// [activity] - (Optional) current activity being performed
/// [detail] - (Optional) additional information regarding the activity
/// [data] - (Optional) data the background isolate task wants to send to the parent caller
typedef IpcIsolateProgressCallback = void Function(double? percentage, String? activity, String? detail, dynamic data);

// ----------------------------------------------------------------------------
/// [IpcVoidCallback] a basic callback function definition
typedef IpcVoidCallback = dynamic Function();

// ----------------------------------------------------------------------------
/// Basic task information (ie. name, method, arguments) derived from [IpcTaskDetail].
/// The id is dynamically generated in [IpcTaskDetail]
class IpcTaskInfo {
  /// [IpcTaskInfo] constructor that provides basic information about the task
  IpcTaskInfo({required this.id, this.name, this.method, required this.args }) {
    // if workerTask address is not provided, lookup registry
    method ??= ipcIsolateTaskRegistry.getMethod(name);
  }

  /// id of task
  final int id;
  /// (Optional) name of task
  final String? name;
  /// Method of task (if not set, it is obtained from registry)
  // late IpcIsolateWorkerMethod? method;
  late dynamic method;
  /// Arguments/Parameters
  final List<dynamic> args;

  /// Check whether the task has a valid method
  bool get isValid => (method != null);
}

// ----------------------------------------------------------------------------
/// Detail information for the tasks, including callbacks for on start, on progress, on message, and on finish events.
/// A task ID is dynamically generated and assigned to the task detail.
class IpcTaskDetail {
  IpcTaskDetail({
    this.name,
    this.method,
    this.args = const [],
    this.onStart,
    this.onProgress,
    this.onMessage,
    this.onFinish,
  }) {
    method ??= ipcIsolateTaskRegistry.getMethod(name);
  }

  /// Internal Task Identifier
  final int id = ++_ipcIsolateInternalTaskIdCounter;

  /// Name or alias of task
  final String? name;

  /// Global method/function pointer of task
  // late IpcIsolateWorkerMethod? method;
  late dynamic method;

  /// Arguments for task
  final List<dynamic> args;

  final IpcVoidCallback? onStart;
  final IpcVoidCallback? onFinish;

  /// On progress update callback
  final IpcIsolateProgressCallback? onProgress;

  /// On message received callback
  final dynamic Function(IpcMessage msg)? onMessage;

  /// Check if method is
  bool get isMethodValid => (method != null);

}

abstract interface class IpcIsolateWorker {
  IpcTaskInfo get task;

  void checkCancellation();
  bool get isCancelled;

  void sendCancelled();
  void sendError(dynamic e);

  void sendProgress(double percentage, String activity, [String? detail, dynamic userdata]);
  void sendMessage(IpcMessage msg);

  void sendResult(IpcIsolateResult result);

  bool get queueMessages;
  set queueMessages(bool flag);

  Future<bool> registerMessageHandler(IpcMessageHandler handler);
  void unregisterMessageHandler(IpcMessageHandler handler);
  void clearMessageHandlers();
}

/// [IpcIsolateResult] contains the result code, status message and resulting data from the spawned isolate task
class IpcIsolateResult {
  /// [IpcIsolateResult] constructor
  /// [rc] - (int) result code.  Typically 0 means success, and any non-zero value means a some user-defined error code
  /// [status] - (String) human-readable status message (ie. OK, Failed, etc...)
  /// [data] - (dynamic) user-defined result from isolate task completion
  IpcIsolateResult({this.rc, this.status, this.data});

  int? rc;
  String? status;
  final DateTime timestamp = DateTime.now();
  dynamic data;

  // if the result does not contain data (or is void)
  // this may occur, if a task completed w/o returning any result, error or cancellation information
  bool get isNonResult => (rc == null && status == null && data == null);
}

class IpcException implements Exception {
  final String message;
  IpcException([
    this.message = 'Requested IPC operation failed.',
  ]);
  @override
  String toString() => message;
}


/// An exception indicating the worker isolate cancelled it's operations
class IpcIsolateCancelledException implements Exception {
  final String message;
  IpcIsolateCancelledException([
    this.message = 'Isolate background processing cancelled',
  ]);
  @override
  String toString() => message;
}
