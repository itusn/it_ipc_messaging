import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:it_ipc_messaging/it_ipc_messaging.dart';

/*
 To run test:

 > flutter test
    OR
 > flutter test test/pipe_test.dart

 */

void debugPrint(String text) {
  if (kDebugMode) print(text);
}

void main() {
  testPipeChannel();
  testDirectedPipeChannel();
}

void testPipeChannel() {
  test('IpcPipeChannel #1', () async {
    Completer<String>? roundTripCompleter;

    IpcPipeChannel channel = IpcPipeChannel();
    final StreamSubscription<IpcMessage> subServerSide = channel
        .serverSide
        .input
        .listen((IpcMessage msg) async {
          switch (msg.type) {
            case "play":
              {
                // TODO: check/process msg arguments
                channel.serverSide.send("status", [
                  "playing",
                  msg.args[0],
                  msg.args[1],
                ]);
                break;
              }
            case "pause":
              {
                // TODO: check/process msg arguments
                channel.serverSide.send("status", ["paused"]);
                break;
              }
            case "stop":
              {
                // TODO: check/process msg arguments
                channel.serverSide.send("status", ["stopped"]);
                break;
              }
            default:
              {
                // TODO: check/process msg arguments
                channel.serverSide.send("status", ["invalid"]);
              }
          }
        });

    final StreamSubscription<IpcMessage> subClientSide = channel
        .clientSide
        .input
        .listen(
          (IpcMessage msg) {
            switch (msg.type) {
              case "status":
                {
                  debugPrint("Service updated status to ${msg.args[0]}");
                  roundTripCompleter?.complete(msg.args[0]);
                  break;
                }
            }
          },
          onError: (e) {
            debugPrint("Service encountered an error.");
          },
        );

    roundTripCompleter = Completer<String>();
    channel.clientSide.send("play", ["album 1", "track 17"]);
    expect(await roundTripCompleter.future, equals("playing"));

    roundTripCompleter = Completer<String>();
    channel.clientSide.send("pause");
    expect(await roundTripCompleter.future, equals("paused"));

    roundTripCompleter = Completer<String>();
    channel.clientSide.send("play", ["album 1", "track 15"]);
    expect(await roundTripCompleter.future, equals("playing"));

    roundTripCompleter = Completer<String>();
    channel.clientSide.send("stop");
    expect(await roundTripCompleter.future, equals("stopped"));

    roundTripCompleter = Completer<String>();
    channel.clientSide.send("something");
    expect(await roundTripCompleter.future, equals("invalid"));

    subClientSide.cancel();
    subServerSide.cancel();
    channel.dispose();
  });
}

void testDirectedPipeChannel() {
  test('IpcDirectedPipeChannel #1', () async {
    final List<int?> results = [];
    BusyIndicator pendingRequests = BusyIndicator();

    // Service-side Setup
    IpcDirectedPipeChannel channel = IpcDirectedPipeChannel();

    // ----------------------------------------------------------
    // Service-side message handling
    final StreamSubscription<IpcMessage>
    subServerSide = channel.serverSide.input.listen((IpcMessage msg) async {
      debugPrint("Service requested to perform action: ${msg.type}");
      // TODO: handle message type, timestamp, message args
      switch (msg.type) {
        case "add":
          {
            channel.serverSide.send("result", [(msg.args[0] + msg.args[1])]);
            break;
          }
        case "subtract":
          {
            channel.serverSide.send("result", [(msg.args[0] - msg.args[1])]);
            break;
          }
        case "multiply":
          {
            channel.serverSide.send("result", [
              (msg.args[0] * msg.args[1]).toInt(),
            ]);
            break;
          }
        case "divide":
          {
            channel.serverSide.send("result", [
              (msg.args[0] / msg.args[1]).toInt(),
            ]);
            break;
          }
        default:
          {
            channel.serverSide.send("result", [null]);
            break;
          }
      }
    });

    // ----------------------------------------------------------
    // Client - send requests to service to perform calculations
    //          NOTE: service is processing requests before client
    //                is listenning for responses
    pendingRequests.enter();
    channel.clientSide.send("add", [1, 2]);
    pendingRequests.enter();
    channel.clientSide.send("subtract", [5, 3]);
    pendingRequests.enter();
    channel.clientSide.send("multiply", [5, 8]);
    pendingRequests.enter();
    channel.clientSide.send("divide", [16, 8]);
    pendingRequests.enter();
    channel.clientSide.send("something", [16, 32]);

    //
    await Future.delayed(const Duration(milliseconds: 500));

    // ----------------------------------------------------------
    // Client - setup listener for responses to request
    final StreamSubscription<IpcMessage> subClientSide = channel
        .clientSide
        .input
        .listen((IpcMessage msg) async {
          switch (msg.type) {
            case "result":
              {
                debugPrint("Service returned result ${msg.args[0]}");
                results.add(msg.args[0]);
                pendingRequests.exit();
              }
          }
        });

    // wait til no more pending requests
    await pendingRequests.wait();

    // alternative: (poll til we have 5 results
    // await WaitUtility.waitForCondition(() => results.length == 5, timeout: Duration(minutes: 1));

    // check results
    debugPrint("Received ${results.length} results.");
    expect(results.length, equals(5));
    if (results.isNotEmpty) expect(results[0], equals(3));
    if (results.length >= 2) expect(results[1], equals(2));
    if (results.length >= 3) expect(results[2], equals(40));
    if (results.length >= 4) expect(results[3], equals(2));
    if (results.length >= 5) expect(results[4], equals(null));

    // cancel subscribution when done w/ messaging serverSide
    subClientSide.cancel();
    subServerSide.cancel();
    channel.dispose();
  });
}
