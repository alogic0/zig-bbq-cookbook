# Chapter 20: High-Performance & Low-Level Networking

Build high-performance network applications with Zig's safe low-level access.

## Topics

- [Implementing concurrent TCP servers with `std.Io.net` and `std.Io.Group`](01-nonblocking-tcp-servers.md)
- [Transferring files with `std.Io.Writer.sendFileAll`, Linux `splice`, and memory mapping](02-zero-copy-sendfile.md)
- [Parsing raw packets](03-parsing-raw-packets.md) (using `packed struct` for network protocols)
- [Implementing a basic HTTP/1.1 parser from scratch](04-http-parser.md) (using `std.mem` state machines)
- [Using UDP multicast](05-udp-multicast.md)
- [Creating raw sockets](06-raw-sockets.md) (reading raw ethernet frames)

The six recipes include portable I/O patterns and explicitly marked platform-specific examples. OS transfer optimizations depend on the selected I/O backend and destination.
