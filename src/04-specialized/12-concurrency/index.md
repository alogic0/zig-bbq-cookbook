# Chapter 12: Concurrency

Master concurrent programming in Zig.

## Topics

- [Starting and stopping threads](01-basic-threading.md) (`std.Thread.spawn`)
- Thread state determination
- [Inter-thread communication](05-queues-channels.md) (thread-safe queues with Mutex)
- [Locking critical sections](02-mutexes-locking.md) (`std.Io.Mutex`)
- [Deadlock avoidance](02-mutexes-locking.md)
- Thread-specific state (thread-local variables)
- [Thread pools](04-thread-pools.md) (`std.Io.Group`)
- [Simple parallel programming](04-thread-pools.md)
- GIL considerations (not applicable to Zig - explained why!)
- Actor task definition
- Publish/subscribe messaging
- Generators as thread alternatives (Zig `async`/`await` if applicable)
