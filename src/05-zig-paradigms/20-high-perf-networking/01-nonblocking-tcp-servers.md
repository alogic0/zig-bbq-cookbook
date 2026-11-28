# Recipe 20.1: Concurrent TCP Servers with `std.Io`

## Problem

You need to accept several TCP clients and keep one client's reads from preventing another client from making progress.

## Solution

Use `std.Io.net` for sockets and `std.Io.Group` for concurrent connection handlers. Pass the application's `io` through the server; the selected I/O backend controls scheduling and operating-system I/O.

### Listen and Echo

The example listens on IPv4 loopback. Port zero asks the operating system for an available port, which keeps the tests independent of fixed port assignments.

```zig
{{#include ../../../code/05-zig-paradigms/20-high-perf-networking/recipe_20_1.zig:basic_nonblocking}}
```

A stream reader and writer borrow their buffers. Flush the writer before closing the connection. `streamRemaining` transfers data until the peer closes its sending side.

### Concurrent Clients

This bounded example accepts at most 16 clients, transfers each accepted stream to a group task, and joins the tasks before returning:

```zig
{{#include ../../../code/05-zig-paradigms/20-high-perf-networking/recipe_20_1.zig:poll_based_server}}
```

Each task closes its stream. If task submission fails, the submitting code closes the stream it still owns. The cancellation defer joins already submitted tasks on every exit path.

### Stateful Connections

A line protocol needs framing and a limit on how much input it will accept:

```zig
{{#include ../../../code/05-zig-paradigms/20-high-perf-networking/recipe_20_1.zig:connection_state}}
```

`takeDelimiter` returns a borrowed slice, so this connection copies the line before the reader can reuse its buffer. `writeAll` handles partial writes through the writer interface.

```zig
{{#include ../../../code/05-zig-paradigms/20-high-perf-networking/recipe_20_1.zig:stateful_server}}
```

## Discussion

Concurrency here is expressed through `std.Io`, rather than a manually maintained poll loop. The backend may use threads or platform-specific facilities. The API does not promise one thread, `epoll`, or nonblocking file descriptors; benchmark the chosen backend for your workload.

The recipe demonstrates a finite batch so tests can join every task and release every socket. A long-running server also needs connection limits, an accept/shutdown policy, deadlines, and a way to collect handler errors. The batch reports handler failure after joining; it does not abandon a task that still owns a stream.

The tests exercise real loopback connections, concurrent clients, and line framing. They do not contact external services.

## See Also

- [Recipe 11.4: Building a Simple HTTP Server](../../04-specialized/11-network-web/04-http-server.md)
- [Recipe 12.10: Waiting for Tasks with `std.Io.Group`](../../04-specialized/12-concurrency/10-wait-groups.md)
- [Recipe 20.2: File Transfers with `sendFileAll`](02-zero-copy-sendfile.md)
- [Recipe 20.4: Implementing a Basic HTTP/1.1 Parser](04-http-parser.md)

Full compilable example: [`code/05-zig-paradigms/20-high-perf-networking/recipe_20_1.zig`](../../../code/05-zig-paradigms/20-high-perf-networking/recipe_20_1.zig)
