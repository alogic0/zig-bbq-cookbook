# Your First Zig Program

Save this program as `hello.zig`. The entire program fits in the excerpt. The **Copy full source** button also includes the recipe's tests.

```zig
{{#include ../../code/00-bootcamp/recipe_0_3.zig:basic_hello}}
```

Run the program with Zig 0.17.0.

```bash
zig run hello.zig
```

The program writes one line to standard output.

```text
Hello, World!
```

## How it works

`@import("std")` brings the standard library into scope. Zig calls the public `main` function and supplies a `std.process.Init` value. Its `io` field lets the program perform I/O.

`std.Io.File.stdout()` returns the standard output handle. `writeStreamingAll` writes every byte in the supplied string, including the final newline. It accepts `init.io` and the bytes to write.

The return type `!void` lets `main` return an error. If the write fails, `try` propagates that error. On success the program reaches the end of `main` and exits with status zero.

## Build an executable

`zig run` builds and starts the program. To keep an executable for later, run these commands on Linux or macOS. On Windows, start the resulting `hello.exe`.

```bash
zig build-exe hello.zig
./hello
```

## Explore the full recipe

The full source also demonstrates error handling, explicit exit codes, and formatting. Save it as `hello.zig` and use `zig test hello.zig` to run its test blocks. Use `zig run hello.zig` to invoke `main`.

Continue with [Variables, constants, and type inference](04-variables-constants.md), or see [Optionals, errors, and resource cleanup](11-optionals-errors-cleanup.md) for more about `try`.
