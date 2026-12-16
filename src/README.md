# The Zig BBQ Cookbook

Welcome to the Zig BBQ Cookbook - your comprehensive guide to Zig programming through practical, tested recipes.

**[Download the latest cookbook (ZIP)](https://alogic0.github.io/zig-bbq-cookbook/zig-bbq-cookbook.zip)** for offline reading.
Extract the entire archive and open `book/index.html` in your browser.
Search, navigation and code examples work offline.

## About This Book

This cookbook is organized into 5 phases covering 20 chapters with ~200 recipes:

- **[Phase 1: Foundation & Philosophy](01-foundation/index.md)** - Idiomatic Zig patterns
- **[Phase 2: Core Recipes](02-core/index.md)** - Essential Zig programming techniques
- **[Phase 3: Advanced Topics](03-advanced/index.md)** - Deep dives into Zig's powerful features
- **[Phase 4: Specialized Topics](04-specialized/index.md)** - Network, concurrency, and C interop
- **[Phase 5: Zig-Specific Paradigms](05-zig-paradigms/index.md)** - Unique Zig capabilities

The recipe sources and build examples target **Zig v0.17.1** and are checked by the repository's test suite.

## Copying code examples

The first three Bootcamp recipes show each Zig file in full. Choose **Copy full source**, save it under the name given, and run the command beside the example.

Later recipes often show an excerpt. **Copy full source** copies the entire file, including imports, helpers, and tests outside the displayed lines. A button labeled **Copy** copies the displayed text, such as a shell command.

## Zig 0.17 Conventions

A **struct** groups named fields into one value. Applications that perform I/O
accept a struct value named `init`, of type `std.process.Init`, in `main`.
The dot in `init.io` reads its `io` field. Use that field for I/O, `init.gpa`
for general allocation, `init.minimal.args` for arguments, and
`init.environ_map` for borrowed environment values.
Recipe fragments assume these values have been supplied by the surrounding
application. Tests use `std.testing.io` and `std.testing.allocator`.

`std.Io.File` readers and writers borrow buffers supplied by the caller.
Flush buffered output before closing the file. A streaming file read reports
EOF as `error.EndOfStream`; a reader's `readSliceShort` instead returns the
number of collected bytes, possibly zero. Positional file operations take
an explicit offset.

Growable lists start with `.empty`. An allocator supplies their storage when
they grow and releases it when the list’s `deinit` method runs. C-backed examples import a module created by
`b.addTranslateC`; run them through the root build so their translated
headers and libraries are configured.

Run `./build.sh test` from the repository root for the recipe tests,
standalone build projects, and WebAssembly compilation checks. See the
[repository README](https://github.com/alogic0/zig-bbq-cookbook/blob/main/README.md) for ICU/SQLite development dependencies and platform limits.

## Navigation

Browse the chapters in the sidebar to explore recipes organized by topic.
