# Recipe 20.2: File Transfers with `sendFileAll`

## Problem

You want to send a file efficiently, handle short transfers correctly, and report progress without loading the whole file into memory.

## Solution

Use `std.Io.Writer.sendFileAll` with a `std.Io.File.Reader`. The writer can use a backend-specific file-transfer path and fall back to buffered copying when necessary.

```zig
{{#include ../../../code/05-zig-paradigms/20-high-perf-networking/recipe_20_2.zig:sendfile_basic}}
```

The destination writer needs a nonempty buffer. The reader's `seekTo` sets the logical starting position; it is not a method on `std.Io.File`. Flush the writer to send any buffered bytes before reporting completion.

### Sending an HTTP Response

This helper opens a trusted relative path beneath a directory, writes a response header, and sends the file:

```zig
{{#include ../../../code/05-zig-paradigms/20-high-perf-networking/recipe_20_2.zig:static_file_server}}
```

It demonstrates the transfer portion of a server. It does not parse requests or validate arbitrary URL paths. A caller accepting untrusted paths must enforce its own path and symlink policy before selecting the file.

### Transfer Progress

A bounded chunk size lets the caller update progress between transfers:

```zig
{{#include ../../../code/05-zig-paradigms/20-high-perf-networking/recipe_20_2.zig:chunked_transfer}}
```

The counter advances by bytes actually transferred. A zero chunk size is rejected, and unexpected EOF is an error instead of a loop that makes no progress. This is application-level batching, not HTTP chunked transfer encoding.

### Linux `splice`

For a Linux-specific descriptor path, `splice` moves data through a pipe. This example links libc, handles interrupted calls and partial writes, and closes both pipe ends:

```zig
{{#include ../../../code/05-zig-paradigms/20-high-perf-networking/recipe_20_2.zig:splice_pipes}}
```

This low-level example uses blocking descriptors. It does not participate in `std.Io` cancellation and is not a portable replacement for the writer API.

### Memory Mapping

A mapping can expose file bytes for algorithms that also inspect them:

```zig
{{#include ../../../code/05-zig-paradigms/20-high-perf-networking/recipe_20_2.zig:mmap_send}}
```

Mapping and then calling `writeAll` does not guarantee zero-copy networking. The mapping must remain alive until the writer has consumed its bytes. Destroy it through the same `io` when finished.

## Discussion

“Zero-copy” describes an available implementation path, not a guarantee of the portable API. File type, socket backend, TLS, and platform determine which transfers are supported. Benchmark realistic file sizes and account for flushing, short reads, and files changing while being sent.

The tests check byte-for-byte transfers, chunk progress, a loopback HTTP response, and the Linux pipe transfer.

## See Also

- [Recipe 20.1: Concurrent TCP Servers with `std.Io`](01-nonblocking-tcp-servers.md)
- [Recipe 5.10: Memory-Mapped Files](../../02-core/05-files-io/10-memory-mapped-files.md)
- [Recipe 20.4: Implementing a Basic HTTP/1.1 Parser](04-http-parser.md)

Full compilable example: [`code/05-zig-paradigms/20-high-perf-networking/recipe_20_2.zig`](../../../code/05-zig-paradigms/20-high-perf-networking/recipe_20_2.zig)
