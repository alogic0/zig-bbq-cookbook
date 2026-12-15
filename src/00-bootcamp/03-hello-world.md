# Your First Zig Program

Save this complete program as [`hello.zig`](../../code/00-bootcamp/hello.zig). When you run it, Zig enters the public function declared with `pub fn main` and supplies its `init` argument. The function writes to standard output. The `\n` at the end of the string starts a new line. The return type `!void` means the function returns no value on success and can pass back an error if the write fails.

```zig
{{#include ../../code/00-bootcamp/hello.zig}}
```

Run the program with Zig 0.17.1.

```bash
zig run hello.zig
```

The program writes one line to standard output.

```text
Hello, World!
```

## How it works

As in the earlier tests, `@import("std")` makes the standard library available as `std`. Here `init` has type `std.process.Init`. Its `io` field supplies the I/O implementation for this process.

`std.Io.File.stdout()` returns the standard output handle. `writeStreamingAll` takes `init.io` and the bytes to write. If the write fails, `try` propagates the error to the caller of `main`.

## Build an executable

`zig run` builds and starts the program. To keep an executable for later, run these commands on Linux or macOS. On Windows, start the resulting `hello.exe`.

```bash
zig build-exe hello.zig
./hello
```

Continue with [Variables, constants, and type inference](04-variables-constants.md), or see [Optionals, errors, and resource cleanup](11-optionals-errors-cleanup.md) for more about `try`.
