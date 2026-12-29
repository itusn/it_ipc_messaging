<!--
This README describes the package. If you publish this package to pub.dev,
this README's contents appear on the landing page for your package.

For information about how to write a good package README, see the guide for
[writing package pages](https://dart.dev/tools/pub/writing-package-pages).

For general information about developing packages, see the Dart guide for
[creating packages](https://dart.dev/guides/libraries/create-packages)
and the Flutter guide for
[developing packages and plugins](https://flutter.dev/to/develop-packages).
-->

Easy to use bidirectional message passing between clients and services, parent process and isolates (ie. background process), as well as busy activity monitoring.

## Features

* Bidirectional pipe for messaging between client and service.
* Bidirectional messaging between parent process and isolate.
* Tracking busy state of application (as application performs multiple concurrent activities).

## Getting started
Import the IPC utility library. 

```dart
import 'dart:async';
import 'package:it_ipc_messaging/it_ipc_messaging.dart';
```

See details in the sections below for more information on a particular feature.

### Bidirectional Communication Pipes

Bidirectional pipes allow two sides to communicate back and forth 
asynchronously.  Each side listens for messages and processes them 
as they come, while also sending message to the other side.

---
#### 1: One-to-Many or Many-to-Many

![Pipe Channel Architecture](doc/images/pipeChannel.png "Pipe Channel Architecture")

Use IpcPipeChannel to have one or more services send and receive message 
between one or more clients.

#### 1.1 Service-side setup
```dart
  // Service-side Setup
  final IpcPipeChannel channel = IpcPipeChannel();

  // Service-side message handling
  final StreamSubscription<IpcMessage> subServerSide = 
    channel.serverSide.input.listen( (IpcMessage msg) async {
      // TODO: handle message type, timestamp, message args
      switch (msg.type) {
        case "...": // ...
        // send message from server to client 
        // channel.serverSide.send("...", [ ... ]);
        // ...
      }
    });
// ...
```
#### 1.2 Client-side setup
```dart
  // For each Client: Client-side Setup
  final StreamSubscription<IpcMessage> subClientSide =
    channel.clientSide.input.listen( (IpcMessage msg) async {
      // TODO: handle message type, timestamp, message args
      switch (msg.type) {
        case "...": // ...
      }
    });

  // send message from client to server
  channel.clientSide.send("...", [ /* list of arguments */ ]);
  // ...
```
#### 1.3 Client-side tear-down
```dart
  // cancel subscription when done w/ messaging serverSide
  subClientSide.cancel();
```
#### 1.4 Server-side tear-down
```dart
  // Service-side cancelation & teardown
  subServerSide.cancel();
  channel.dispose();
```
---
#### 2: One-to-One (Loss-less messaging)

![Directed Pipe Channel Architecture](doc/images/directedPipeChannel.png "Directed Pipe Channel Architecture")

Use IpcDirectedPipeChannel when you don't want any messages from service side to be lost or dropped.  You want messages to be queued up until a client registers it's listener.  Once the first client registers its listener, it consumes all pending/queued up messages first.
The code is identical to IpcPipeChannel.

#### 2.1 Service-side setup
```dart
  // Service-side Setup - Setup Directed Pipe
  IpcDirectedPipeChannel channel = IpcDirectedPipeChannel();
    
  // Service-side message handling
  final StreamSubscription<IpcMessage> subServerSide = 
    channel.serverSide.input.listen( (IpcMessage msg) async {
      // TODO: handle message type, timestamp, message args
      switch (msg.type) {
        case "...": // ...
          // send message from server to client 
          // channel.serverSide.send("...", [ ... ]);
          // ...
      }
    });
  // ...
```
#### 2.2 Client-side setup
```dart
  // For each Client: Client-side Setup
  final StreamSubscription<IpcMessage> subClientSide =
    channel.clientSide.input.listen( (IpcMessage msg) async {
      // TODO: handle message type, timestamp, message args
      switch (msg.type) {
        case "...": // ...
      }
    });

  // send message from client to server
  channel.clientSide.send("...", [ /* list of arguments */ ]);
  // ...
```
#### 2.3 Client-side tear-down
```dart
  // cancel subscription when done w/ messaging serverSide
  subClientSide.cancel();
```
#### 2.4 Service-side tear-down
```dart
  // Service-side cancelation & teardown
  subServerSide.cancel();
  channel.dispose();
```
---
### Isolates (Bidirectional Communications)

The Isolate functions provide a loss-less messaging interface on both child and parent isolate side.

#### Defining a child Isolate method

````dart
// 1. Preferred 
Future<void> myIsolateMethod(IpcIsolateWorker worker) async {
  // body  
}

// 2. Traditional 
Future<void> myIsolateMethod(List<dynamic> args) async {
  // refer to ipcActiveIsolateWorker global variable for task info, 
  // receiving messages, sending messages, progress, and results.
  
  // body
}

````
#### Spawning a child isolate from parent

Spawn a child isolate process to perform a single task.

```dart
  IpcTaskHandle handle = await IpcIsolateExecutor().start(
    task: IpcTaskDetail(
      name: "My Isolate Name",
      method: myIsolateMethod, 
      args: [ ... ],
    ),
  );
```

#### Reusing Isolate with Keep-Alive

Keep-alive re-uses the isolate process, and sequentially runs each task requested.

```dart
  IpcIsolateExecutor executor = IpcIsolateExecutor(keepAlive: true);
  handle1 = await executor.start(IpcTaskDetail( ... ));
  handle2 = await executor.start(IpcTaskDetail( ... ));
  handle3 = await executor.start(IpcTaskDetail( ... ));
  ...
```

#### Waiting for result from child isolate

```dart
  IpcIsolateResult result = await handle.result;
```

#### Send messages to child isolate

```dart
  // send a message
  handle.send( IpcMessage("type") );
  handle.send( IpcMessage("type", [ arguments ]) );
    
  // send cancellation request
  handle.cancel();
```

#### Isolate handle interface
```dart
  handle.id; // child isolate task id # 
  handle.name; // child isolate task name (user-defined)
  await handle.result; // task result (upon completion)
  handle.cancel(); // request to cancel child task
  handle.send(IpcMessage(...)); // send a message to child task
  handle.progress; // (optional) current progress of task (0.0 to 1.0)
  handle.startTime; // DateTime of when task started
  handle.endTime; // DateTime of when task completed, errored, cancelled
  handle.isCancelled; // Is task cancelled
  handle.isErrored; // Did task terminate w/ error
```

#### Creating task w/ message processing
```dart
  IpcTaskHandle handle = await IpcIsolateExecutor().start(
    task: IpcTaskDetail(
      name: "My Isolate Name",    // name of child task
      method: myIsolateMethod,    // method of child task
      args: [ ... ],              // arguments for child task
      onMessage: (IpcMessage msg) { // messages from child task
        switch (msg.type) {
          // ...
        }
      },
      onProgress: (percentage, activity, detail, userdata) {
        // progress update from child task
      },
      onStart: () { /* child isolate task started in background */ },
      onFinish: () { /* child isolate task finished in background */  },
    ),
  );
```

#### Child Isolate-side worker interface

Use the IpcIsolateWorker worker instance to access information about the child task.
This includes task id, name, method, and arguments.
The worker interface allows the child task to check if parent requested cancellation,
parent sent messages.  In addition, the child task can send progress update, messages, 
a result, an error, or even a cancel from its side.


```dart
  Future<void> myIsolateMethod(IpcIsolateWorker worker) async {
    worker.task.id;   // task id #
    worker.task.name; // name of child task
    worker.task.method; // pointer to this isolate method
    worker.task.args; // list of arguments passed to child task

    // check if task was cancelled (throws exception if cancelled to abort task
    worker.checkCancellation(); 
    // check if task was cancelled (no exception thrown, allow child to exit cleanly)
    worker.isCancelled;

    // notify parent that child has cancelled operation (in case of clean exit)
    worker.sendCancelled();
    
    // send exception/error to parent
    worker.sendError(Exception(...));

    // send progress update to parent
    worker.sendProgress(double percentage, String activity, [String? detail, dynamic userdata]);
    
    // send message to parent
    worker.sendMessage(IpcMessage( "type", [ ... ] ));

    // send result to parent (just before terminating)
    worker.sendResult(IpcIsolateResult( ... ));

    // get/set whether messages to child should be queued, before message handler is registered
    // defaults to true.
    worker.queueMessages;

    // register a message handler to process messages from parent
    // if messages are queued up from parent, it will return once 
    // all queued up messages have been processed.
    await worker.registerMessageHandler((IpcMessage msg) {
      switch (msg.type) {
        // ...
      }      
    });
    // unregister message handler
    worker.unregisterMessageHandler(messageHandler);
    // clear all message handlers
    worker.clearMessageHandlers();
    
  }
```

#### Method Registry

A registry is provided to register named methods.  When defining a task, the name of
the method may be provided w/o the method entry point, and the module will look up the registry
for the corresponding method entry point.  Each isolate (parent/child) maintain their own registry.
When tasks are sent to child isolate with a named method, but no entry point, the worker interface 
will dynamically lookup the entry point using the name.

```dart
  // register isolate function w/ Ipc Registry
  ipcIsolateTaskRegistry.register("my calculator", calculator );

  IpcTaskHandle handle = await IpcIsolateExecutor().start(
    task: IpcTaskDetail( name: "my calculator" )
  );
```

### Busy monitoring

The busy indicator is a simple way to tracking whether the application is busy processing nested 
or concurrent activities.  Before each activity is called, enter() is called, and after each 
activity finishes exit() is called.  The busy indicator tracks level of activity, which may then 
be used to show a progress indicator or wait til the application has completed processing.

#### Create an instance of busy indicator
```dart
  BusyIndicator _busyIndicator = BusyIndicator(
    onEnter: () {
      // example: refresh user interface, when some processing starts
      if (mounted) setState(() { });
    },
    onExit: () {
      // example: refresh user interface, when some processing ends
      if (mounted) setState(() { });
    }
  );
```
#### Use around activity
```dart
  try {
    _busyIndicator.enter();
    // perform some long running activity ...
    
    
  } finally {
    _busyIndicator.exit();
  }
```


#### Check if application is busy
```dart
  _busyIndicator.isBusy // returns true if busy, else false if idle 
```

#### Wait for processing to complete
```dart
  await _busyIndicator.wait() // wait for all processing to complete 
```

## Example

The Example application provides a visual demonstration of some of the features (ie. BusyIndicator, Pipe Channel, and Isolate)

https://github.com/user-attachments/assets/67d1b0e6-3e7d-4292-99ff-c17d0fc51647

## Additional information

See test samples for more examples on how to use pipes, spawn isolates, busy indicators, 
and wait operations.
