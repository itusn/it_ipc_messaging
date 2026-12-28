import 'dart:async';
import 'dart:collection';
import 'dart:core';
import 'dart:isolate';

import 'package:flutter/foundation.dart';

import '../pipe/ipc_message.dart';
import 'ipc_isolate_registry.dart';
import 'ipc_isolate_common.dart';

// ----------------------------------------------------------------------------
/// The currently active isolate worker interface.
///
/// This may be used by traditional child isolate methods that do NOT use [IpcIsolateWorkerMethod]
/// method definition, but rather use the traditional definition of:
///     void Function(List args)
/// If no child task is running, the value of [ipcActiveIsolateWorker] is set to null.
IpcIsolateWorker? ipcActiveIsolateWorker;

/// Main entry point of Isolate Worker.  The method is invoked internally
/// by IpcIsolateExecutor.  Do NOT reference this in your code.
void ipcIsolateWorkerRouter(List<dynamic> args) async {
  _IpcIsolateWorker isolateWorkerInstance = _IpcIsolateWorker(args);
  await isolateWorkerInstance.run();
}

// ----------------------------------------------------------------------------
/// Main class handling incoming tasks from parent caller
class _IpcIsolateWorker {
  /// flag indicating whether this isolate worker may be used to process
  /// multiple tasks
  bool _keepAlive = false;

  /// Current running task
  _IpcIsolateWorkerWrapper? _currentTask;

  /// Map of tasks
  final Map<int, _IpcIsolateWorkerWrapper> _taskMap = {};

  /// queue tracking pending tasks
  final List<_IpcIsolateWorkerWrapper> _taskList = [];

  /// Initialization of Isolate Worker
  _IpcIsolateWorker(List<dynamic> args) {
    // get send port
    _isolateMainPort = args[0] as SendPort;
    // get keep alive flag
    _keepAlive = args[1] as bool;
    // check if we have a task as well
    IpcTaskInfo? newTask = args[2] as IpcTaskInfo?;
    if (newTask != null) {
      // queue up task
      _addTaskWorkerRequest(
        _IpcIsolateWorkerWrapper(task: newTask, worker: this),
      );
    }

    _isolateReceivePort = ReceivePort();
    _isolateReceivePort.listen((message) async {
      if (message == null) return;
      final data = message as List;
      String messageType = data[0] as String;
      switch (messageType) {
        case "task":
          {
            _addTaskWorkerRequest(
              _IpcIsolateWorkerWrapper(
                task: data[1] as IpcTaskInfo,
                worker: this,
              ),
            );
            // notify wait on task completer that a task has been queued up
            _waitOnNextTaskCompleter?.complete();
            break;
          }
        case "cancel":
          {
            int id = data[1] as int;
            _taskMap[id]?._isCancelled = true;
            break;
          }
        case "message":
          {
            int id = data[1] as int;
            IpcMessage? msg = data[2] as IpcMessage?;
            if (msg != null) {
              await _taskMap[id]?.processMessageFromCaller(msg);
              // await _processMessage(msg);
            }
            break;
          }
        case "terminate":
          {
            // request process to terminate (after completing current task)
            _keepAlive = false;
            _waitOnNextTaskCompleter?.complete(null);
          }
      }
    });

    // Give the main isolate a port for cancellation requests.
    _isolateMainPort.send(['commPort', _isolateReceivePort.sendPort]);
  }

  // add task worker request to queue and map
  void _addTaskWorkerRequest(_IpcIsolateWorkerWrapper workerTask) {
    _taskList.add(workerTask);
    _taskMap[workerTask.task.id] = workerTask;
  }

  // remove task worker request from queue and map
  void _removeTaskWorkerRequest(_IpcIsolateWorkerWrapper? workerTask) {
    if (workerTask == null) return;
    _taskList.remove(workerTask);
    _taskMap.remove(workerTask.task.id);
  }

  // ----------------------------------------------------------------------------
  // Isolate Related Code (Background)
  // ----------------------------------------------------------------------------
  late SendPort _isolateMainPort;
  late ReceivePort _isolateReceivePort;
  // late bool _isolateCancelled = false;

  /// Run checks for pending tasks in queue and executes them as they become available
  Future<void> run() async {
    try {
      while (await _waitForTask()) {
        // if there are no tasks to wait for, exit loop, and terminate isolate
        if (_currentTask == null) break;
        ipcActiveIsolateWorker = _currentTask;

        // process current task
        try {
          // send start task
          sendTaskStarted(_currentTask!.task.id);
          // check if the task has a valid function
          if (_currentTask!.task.isValid) {
            // call task worker's method / entry point
            if (_currentTask!.task.method
                is dynamic Function(IpcIsolateWorker)) {
              await _currentTask!.task.method!.call(_currentTask!);
            } else if (_currentTask!.task.method
                is dynamic Function(List<dynamic>)) {
              // NOTE: method must use [ipcActiveIsolateWorker] to access worker methods (ie. sending messages, result, progress etc.)
              await _currentTask!.task.method!.call(_currentTask!.task.args);
            } else {
              // Don't know how to handle this method
              if (kDebugMode) {
                print(
                  "Unable to run method w/ unknown definition: ${_currentTask!.task.method}",
                );
              }
            }
          } else {
            // invalid task, report result w/ invalid task name
            sendResult(
              _currentTask!.task.id,
              IpcIsolateResult(
                rc: null,
                status:
                    "Task '${_currentTask?.task.name}' not registered w/ ipcIsolateTaskRegistry!",
                data: null,
              ),
            );
          }
        } on IpcIsolateCancelledException {
          sendCancelled(_currentTask!.task.id);
        } catch (e) {
          sendError(_currentTask!.task.id, e);
        }
        // send task ended message
        try {
          // send end task
          sendTaskEnded(_currentTask!.task.id);
        } catch (_) {
          // ignore error
        }

        // remove _currentTask from queue & map
        _removeTaskWorkerRequest(_currentTask);
        _currentTask = null;
        ipcActiveIsolateWorker = null;

        // if isolate is not kept-alive, exit loop
        if (!_keepAlive) break;
      }
    } finally {
      _isolateReceivePort.close();
    }
  }

  /// Send cancellation notice to parent executor/caller
  void sendCancelled(int id) {
    _isolateMainPort.send(['cancelled', id, 'Task was cancelled']);
  }

  /// Send error notice to parent executor/caller
  void sendError(int id, dynamic e) {
    _isolateMainPort.send(['error', id, e.toString()]);
  }

  /// Send a message to the parent caller
  void sendMessage(int id, IpcMessage message) {
    _isolateMainPort.send(['message', id, message]);
  }

  /// Send progress update to the parent caller
  void sendProgress(
    int id,
    double percentage,
    String activity, [
    String? detail,
    dynamic userdata,
  ]) {
    _isolateMainPort.send([
      'progress',
      id,
      percentage,
      activity,
      detail ?? "",
      userdata,
    ]);
  }

  /// Send result to the parent/caller
  void sendResult(int id, IpcIsolateResult result) {
    _isolateMainPort.send(['result', id, result]);
  }

  /// Send task started notification to the parent
  void sendTaskStarted(int id) {
    // report that current task has started, and there are # of queue tasks still pending (including current)
    _isolateMainPort.send(['started', id, DateTime.now(), _taskList.length]);
  }

  /// Send task finished notification to the parent
  void sendTaskEnded(int id) {
    // report that current task has completed, and there are # of queue tasks pending
    // if queued tasks pending = 0, that means isolate is idle
    _isolateMainPort.send(['ended', id, DateTime.now(), _taskList.length]);
  }

  /// wait on next task
  Completer<void>? _waitOnNextTaskCompleter;

  /// Wait for next task
  Future<bool> _waitForTask() async {
    // check if we need a new task
    if (_currentTask == null) {
      // remove any immediate tasks that have been cancelled from queue
      while (_taskList.firstOrNull?.isCancelled == true) {
        _removeTaskWorkerRequest(_taskList.first);
      }
      // check if current queue is empty
      if (_taskList.isEmpty) {
        // wait for a new task
        _waitOnNextTaskCompleter = Completer<void>();
        await _waitOnNextTaskCompleter?.future;
        _waitOnNextTaskCompleter = null;
      }
      // check the queue has a new task
      if (_taskList.isNotEmpty) {
        _currentTask = _taskList.first;
        return true;
      } else {
        // queue is empty even after a wait... no more tasks
        return false;
      }
    } else {
      return true;
    }
  }
}

// ----------------------------------------------------------------------------
/// Isolate Tasks uses IpcIsolateWorker interface to check status and communicate
/// back to the parent caller of the task/process.
class _IpcIsolateWorkerWrapper implements IpcIsolateWorker {
  /// Worker Wrapper constructor
  _IpcIsolateWorkerWrapper({required this.task, required this._worker}) {
    // check if task has method, else check task registry for mapping
    task.method ??= ipcIsolateTaskRegistry.getMethod(task.name);
  }

  /// Information about the task (ie. id, name, method, arguments]
  @override
  final IpcTaskInfo task;

  /// Interface back to the main Isolate worker processing instance
  final _IpcIsolateWorker _worker;

  /// Flag indicating whether this specific task was cancelled by parent
  bool _isCancelled = false;

  /// [checkCancellation] checks if isolate was cancelled by parent.
  /// If cancelled throws IpcIsolateCancelledException
  @override
  void checkCancellation() {
    if (_isCancelled) {
      throw IpcIsolateCancelledException();
    }
  }

  /// Is task cancelled?
  @override
  bool get isCancelled => _isCancelled;

  /// Report process back to caller
  @override
  void sendProgress(
    double percentage,
    String activity, [
    String? detail,
    dynamic userdata,
  ]) {
    _worker.sendProgress(task.id, percentage, activity, detail, userdata);
  }

  /// Send cancelled status back to caller
  @override
  void sendCancelled() {
    _worker.sendCancelled(task.id);
  }

  /// Send error/exception back to caller
  @override
  void sendError(e) {
    _worker.sendError(task.id, e);
  }

  /// Send a message back to caller
  @override
  void sendMessage(IpcMessage msg) {
    _worker.sendMessage(task.id, msg);
  }

  /// Send a result back to caller
  @override
  void sendResult(IpcIsolateResult result) {
    _worker.sendResult(task.id, result);
  }

  /// Queue messages (default: true)
  bool _queueMessages = true;

  /// Registered message handlers
  final List<IpcMessageHandler> _messageHandlers = [];

  /// Queued up messages
  final Queue<IpcMessage> _queuedMessages = Queue<IpcMessage>();

  /// get whether message queuing is enabled
  @override
  bool get queueMessages => _queueMessages;

  /// set whether to queue messages or not
  @override
  set queueMessages(bool flag) {
    _queueMessages = false;
    // flush any queued up messages
    if (_queueMessages == false) {
      _queuedMessages.clear();
    }
  }

  /// Register message handler
  @override
  Future<bool> registerMessageHandler(IpcMessageHandler handler) async {
    if (_messageHandlers.contains(handler)) return false;
    _messageHandlers.add(handler);

    // process any queued up messages
    while (_queuedMessages.isNotEmpty) {
      await processMessageFromCaller(_queuedMessages.removeFirst());
    }
    return true;
  }

  /// Unregister message handler
  @override
  void unregisterMessageHandler(IpcMessageHandler handler) {
    _messageHandlers.remove(handler);
  }

  /// Clear message handlers
  @override
  void clearMessageHandlers() {
    _messageHandlers.clear();
  }

  /// Processes the message against each registered message handler
  /// If any message handler returns fall, the processing is aborted, and
  /// subsequent message handlers are not invoked
  Future<void> processMessageFromCaller(IpcMessage msg) async {
    // queue up any messages if there is no message handler registered
    if (_messageHandlers.isEmpty) {
      if (_queueMessages) _queuedMessages.add(msg);
    } else {
      dynamic drc;
      for (int i = 0; i < _messageHandlers.length; i++) {
        try {
          drc = await _messageHandlers[i].call(msg);
          // break loop if message handler returned false
          if (drc != null && drc is bool && drc == false) break;
        } catch (ex) {
          // ignore any exception through by a message handler,
          // and proceed to the next handler
        }
      }
    }
  }
}
