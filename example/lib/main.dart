import 'dart:async';
import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:it_ipc_messaging/it_ipc_messaging.dart';

/// Main entry-point
void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(MyApp());
}

/// Example application
class MyApp extends StatelessWidget {
  MyApp({Key? key}) : super(key: key);

  final ThemeData appTheme = ThemeData(
    useMaterial3: true,

    colorScheme: ColorScheme.fromSeed(
      seedColor: const Color(0xff2b96c0),
      primary: const Color(0xff2b96c0),
      secondary: const Color(0xfff0c988),
      surface: Colors.white,
      brightness: Brightness.light,
    ),

    scaffoldBackgroundColor: Colors.white,

    // AppBar
    appBarTheme: const AppBarTheme(
      backgroundColor: Color(0xff2b96c0),
      foregroundColor: Colors.white,
      elevation: 0,
      centerTitle: false,
    ),

    // Default ElevatedButton
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: const Color(0xff08679f),
        foregroundColor: Colors.white,
        disabledBackgroundColor: Colors.grey.shade300,
        disabledForegroundColor: Colors.grey.shade600,
        padding: const EdgeInsets.symmetric(
          horizontal: 24,
          vertical: 14,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
        ),
      ),
    ),

    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: Colors.yellow,
    ),

  );

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Demo',
      debugShowCheckedModeBanner: false,
      theme: appTheme,
      home: const DemoPage(),
    );
  }
}

/// Demo page example
class DemoPage extends StatefulWidget {
  const DemoPage({super.key});

  @override
  State<DemoPage> createState() => _DemoPageState();
}

/// Example application to demonstrate it_ipc_messaging features
class _DemoPageState extends State<DemoPage> {
  final Random _rand = Random();

  /// setup busy indicator to track when application is busy doing some activity
  late final BusyIndicator _busyIndicator = BusyIndicator(onEnter: () {
    refresh();
  }, onExit: () {
    refresh();
  });

  /// local service - pipe channel - client side message listener
  late final StreamSubscription<IpcMessage> _subClientSide;
  String? _localServiceResponse;
  Timer? _localServiceResponseClearTimer;

  /// Isolate service -- isolate messaging
  final IpcIsolateExecutor _taskExecutor = IpcIsolateExecutor();
  IpcTaskHandle? _taskHandle;

  String? _isolateServiceProgressActivity;
  String? _isolateServiceResponse;
  Timer? _isolateServiceResponseClearTimer;

  @override
  void initState() {
    super.initState();

    // setup for pipe channel example
    _subClientSide = gLocalService.channel.clientSide.input.listen(
      (IpcMessage msg) {
        switch (msg.type) {
          case "result":
            {
              // show the human readable response from server
              _localServiceResponse = msg.args[1];
              _localServiceResponseClearTimer?.cancel();
              _localServiceResponseClearTimer = Timer(
                  const Duration(seconds: 10), _clearLocalServiceResponse);
              break;
            }
        }
        _busyIndicator.exit();
      },
      onError: (e) {
        debugPrint("Service encountered an error: $e");
      },
    );
  }

  @override
  void dispose() {
    // dispose busy indicator
    _busyIndicator.dispose();

    // dispose client subscription to local service
    _subClientSide.cancel();
    // dispose pipe channel clear response timer
    _localServiceResponseClearTimer?.cancel();

    // instruct isolate message calculator to stop
    _taskHandle?.send(IpcMessage("istop"));
    // cleanup executor
    _taskExecutor.dispose();
    // dispose isolate clear response timer
    _isolateServiceResponseClearTimer?.cancel();

    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
          title: Text("Example App"),
          actions: _busyIndicator.isBusy
              ? <Widget>[
                  Padding(
                      padding: EdgeInsets.only(left: 16, right: 16),
                      child: CircularProgressIndicator())
                ]
              : null),
      body: Center(
        child: Column(
          children: [
            // ---------------------------------------------------------------
            // BusyIndicator UI Section
            // ---------------------------------------------------------------
            _busyIndicator.isBusy
                ? Text(
                    "${_busyIndicator.busyCounter} tasks ${_busyIndicator.busyCounter == 1 ? 'is' : 'are'} running!")
                : Text("Application is idle."),
            ElevatedButton(
              onPressed: _doBusyExample,
              child: const Text('Do Busy Example'),
            ),
            Divider(),
            // ---------------------------------------------------------------
            // PipeChannel UI Section
            // ---------------------------------------------------------------
            Text("Local Service Response: ${_localServiceResponse ?? '--'}"),
            ElevatedButton(
                onPressed: _doPipeChannelExample,
                child: const Text('Do Pipe Channel Example')),
            Divider(),
            // ---------------------------------------------------------------
            // Isolate UI Section
            // ---------------------------------------------------------------
            Text(
                "Isolate Service Response: ${_isolateServiceResponse ?? '--'}"),
            ElevatedButton(
                onPressed: _doIsolateExample,
                child: const Text('Do Isolate Example')),
            SizedBox(height: 16, width: 16),
            (_taskHandle?.progress != null)
                ? LinearProgressIndicator(value: _taskHandle!.progress, color: Color(0xffde7138))
                : Container(),
            (_isolateServiceProgressActivity != null)
                ? Text("Isolate is $_isolateServiceProgressActivity")
                : Container(),
          ],
        ),
      ),
    );
  }

  void refresh() {
    if (mounted) {
      setState(() {});
    }
  }

  void _doBusyExample() async {
    try {
      // enter busy state
      _busyIndicator.enter();

      await WaitUtility.waitForRandomDuration(
          duration1: Duration(seconds: 5), duration2: Duration(seconds: 10));
    } finally {
      // exit busy state
      _busyIndicator.exit();
    }
  }

  // ---------------------------------------------------------------------------
  // Pipe Channel - related routines
  void _doPipeChannelExample() async {
    _busyIndicator.enter();

    String operation = ['add', 'subtract'].elementAt(_rand.nextInt(2));
    int number1 = _rand.nextInt(100);
    int number2 = _rand.nextInt(100);
    gLocalService.channel.clientSide.send(operation, [number1, number2]);
  }

  void _clearLocalServiceResponse() {
    _localServiceResponse = null;
    _localServiceResponseClearTimer = null;
    refresh();
  }

  // ---------------------------------------------------------------------------
  // Isolate - related routines
  final BusyIndicator _initIsolateWorkerSemaphore = BusyIndicator();

  void _doIsolateExample() async {
    // one-time setup for isolate example
    if (_taskHandle == null) {
      _initIsolateWorkerSemaphore.wait();
      if (_taskHandle == null) {
        _initIsolateWorkerSemaphore.enter();
        _taskHandle = await _taskExecutor.start(
            task: IpcTaskDetail(
                name: "Isolate Calculator",
                method: isolateMessagingCalculator,
                onStart: () {
                  refresh();
                },
                onFinish: () {
                  refresh();
                },
                onProgress: (percentage, activity, detail, data) {
                  _isolateServiceProgressActivity = activity;
                  refresh();
                },
                onMessage: (IpcMessage msg) {
                  switch (msg.type) {
                    case "iresult":
                      {
                        // show the human readable response from server
                        _isolateServiceResponse = msg.args[1];
                        _isolateServiceResponseClearTimer?.cancel();
                        _isolateServiceResponseClearTimer = Timer(
                            const Duration(seconds: 10),
                            _clearIsolateServiceResponse);
                        _isolateServiceProgressActivity = null;
                        break;
                      }
                  }
                  // exit busy state
                  _busyIndicator.exit();
                }));
        _initIsolateWorkerSemaphore.exit();
      }
    }

    // enter busy state
    _busyIndicator.enter();

    // Send a random request to the isolate worker
    String operation = ['iadd', 'isubtract'].elementAt(_rand.nextInt(2));
    int number1 = _rand.nextInt(100);
    int number2 = _rand.nextInt(100);

    _taskHandle!.send(IpcMessage(operation, [number1, number2]));
  }

  void _clearIsolateServiceResponse() {
    _isolateServiceResponse = null;
    _isolateServiceResponseClearTimer = null;
    refresh();
  }
}

// ----------------------------------------------------------------------------
// Local Service - Pipe Channel Example
// ----------------------------------------------------------------------------
LocalService gLocalService = LocalService();

class LocalService {
  LocalService() {
    _subServerSide = channel.serverSide.input.listen((IpcMessage msg) async {
      // check message type (ie. add or subtract
      switch (msg.type) {
        case "add":
          {
            // wait to mimic computing...
            await WaitUtility.waitForRandomDuration(
                duration1: Duration(milliseconds: 500),
                duration2: Duration(milliseconds: 2000));
            // send result of operation
            channel.serverSide.send("result", [
              msg.args[0] + msg.args[1],
              "${msg.args[0]} + ${msg.args[1]} = ${msg.args[0] + msg.args[1]}"
            ]);
            break;
          }
        case "subtract":
          {
            // wait to mimic computing...
            await WaitUtility.waitForRandomDuration(
                duration1: Duration(milliseconds: 500),
                duration2: Duration(milliseconds: 2000));
            // send result of operation
            channel.serverSide.send("result", [
              msg.args[0] - msg.args[1],
              "${msg.args[0]} - ${msg.args[1]} = ${msg.args[0] - msg.args[1]}"
            ]);
            break;
          }
        default:
          {
            channel.serverSide.send("invalid", ["Can not compute request."]);
          }
      }
    });
  }

  // Pipe Channel Instance
  final IpcPipeChannel channel = IpcPipeChannel();

  // Server-Side message listener
  late final StreamSubscription<IpcMessage> _subServerSide;

  void dispose() {
    _subServerSide.cancel();
    channel.dispose();
  }
}

// ----------------------------------------------------------------------------
// Isolate Task Worker - Isolate Messaging Example
// ----------------------------------------------------------------------------
void isolateMessagingCalculator(IpcIsolateWorker worker) async {
  BusyIndicator isolateCalculatorBusy = BusyIndicator();
  isolateCalculatorBusy.enter();

  await worker.registerMessageHandler((IpcMessage msg) async {
    switch (msg.type) {
      case 'iadd':
        {
          // wait for random duration pretending to be thinking and computing
          await WaitUtility.waitForCondition(
            (elapsedTime, elaspedPercentage) {
              worker.sendProgress(elaspedPercentage,
                  elaspedPercentage < 0.25 ? "Thinking..." : "Computing...");
              return false;
            },
            timeout: WaitUtility.randomDuration(
                duration1: Duration(milliseconds: 500),
                duration2: Duration(milliseconds: 2000)),
          );
          worker.sendProgress(1.0, "Done");
          worker.sendMessage(IpcMessage("iresult", [
            msg.args[0] + msg.args[1],
            "${msg.args[0]} + ${msg.args[1]} = ${msg.args[0] + msg.args[1]}"
          ]));
          break;
        }
      case 'isubtract':
        {
          // wait for random duration pretending to be thinking and computing
          await WaitUtility.waitForCondition(
            (elapsedTime, elaspedPercentage) {
              worker.sendProgress(elaspedPercentage,
                  elaspedPercentage < 0.25 ? "Thinking..." : "Computing...");
              return false;
            },
            timeout: WaitUtility.randomDuration(
                duration1: Duration(milliseconds: 500),
                duration2: Duration(milliseconds: 2000)),
          );
          worker.sendProgress(1.0, "Done");
          worker.sendMessage(IpcMessage("iresult", [
            msg.args[0] - msg.args[1],
            "${msg.args[0]} - ${msg.args[1]} = ${msg.args[0] - msg.args[1]}"
          ]));
          break;
        }
      case "istop":
        {
          isolateCalculatorBusy.exit();
          break;
        }
      default:
        {
          worker
              .sendMessage(IpcMessage("invalid", ["Can not compute request."]));
        }
    }
  });

  // wait til calculate receives a "istop" message
  await isolateCalculatorBusy.wait();
}
