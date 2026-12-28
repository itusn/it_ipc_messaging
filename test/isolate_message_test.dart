import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:it_ipc_messaging/it_ipc_messaging.dart';

/*
 To run test:

 > flutter test
    OR
 > flutter test test/isolate_message_test.dart

 */

void debugPrint(String text) {
  if (kDebugMode) print(text);
}

void main() {
  testIsolateWithMessaging();
}

// -----------------------------------------------------------------------------
// Isolate Method: calculator
// ignore: non_constant_identifier_names
Future<void> message_calculator(IpcIsolateWorker worker) async {
  // debugPrint("message_calculator - begin");
  BusyIndicator busyIndicator = BusyIndicator();
  busyIndicator.enter();

  // listen from message-based instructions
  await worker.registerMessageHandler((IpcMessage msg) {
    switch (msg.type) {
      case "add":
        {
          worker.sendMessage(IpcMessage("result", [msg.args[0] + msg.args[1]]));
          break;
        }
      case "subtract":
        {
          worker.sendMessage(IpcMessage("result", [msg.args[0] - msg.args[1]]));
          break;
        }
      case "stop":
        {
          busyIndicator.exit();
          break;
        }
      default:
        {
          worker.sendMessage(IpcMessage("invalid"));
        }
    }
    // NOTE:
    // return true or null -- to allow downstream message handlers to process message
    // return false -- to stop downstream message handlers from processing message
  });

  // wait til parent process sends stop message
  await busyIndicator.wait();
}

// -----------------------------------------------------------------------------
void testIsolateWithMessaging() {
  test('Isolate Messaging #1', () async {
    // hold results returned by child isolate via messaging
    List<int> results = [];
    // waitForResults is used by parent to wait til results come back from
    // child isolate before checking result.
    BusyIndicator waitForResults = BusyIndicator();

    IpcTaskHandle handle = await IpcIsolateExecutor().start(
      task: IpcTaskDetail(
        name: "Messaging Calculator",
        method: message_calculator,
        args: [],
        onMessage: (IpcMessage msg) {
          switch (msg.type) {
            case "result":
              {
                results.add(msg.args[0]);
                waitForResults.exit();
                break;
              }
          }
        },
        onStart: () {
          debugPrint("Background message-based calculator process started.");
        },
        onFinish: () {
          debugPrint("Background message-based calculator process finished.");
        },
      ),
    );

    // Send 1 message request to child isolate
    waitForResults.enter();
    handle.send(IpcMessage("add", [1, 2]));
    // wait for result
    await waitForResults.wait();

    // check result
    expect(results.length, equals(1));
    expect(results[0], equals(3));

    // Send 2 message requests to child isolate
    waitForResults.enter();
    handle.send(IpcMessage("add", [3, 5]));
    waitForResults.enter();
    handle.send(IpcMessage("subtract", [8, 5]));
    // wait for results
    await waitForResults.wait();

    // check results
    expect(results.length, equals(3));
    expect(results[1], equals(8));
    expect(results[2], equals(3));

    // Send message to child isolate to stop processing
    handle.send(IpcMessage("stop"));
    await handle.result;
  });
}
