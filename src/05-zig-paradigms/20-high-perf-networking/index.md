# Chapter 20: High-Performance & Low-Level Networking

Build high-performance network applications with Zig's safe low-level access.

## Topics

- Implementing concurrent TCP servers with `std.Io.net` and `std.Io.Group`
- Transferring files with `std.Io.Writer.sendFileAll`, Linux `splice`, and memory mapping
- Parsing raw packets (using `packed struct` for network protocols)
- Implementing a basic HTTP/1.1 parser from scratch (using `std.mem` state machines)
- Using UDP multicast
- Creating raw sockets (reading raw ethernet frames)

The six recipes include portable I/O patterns and explicitly marked platform-specific examples. OS transfer optimizations depend on the selected I/O backend and destination.
