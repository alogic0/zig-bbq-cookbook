# The Zig BBQ Cookbook

Welcome to the Zig BBQ Cookbook - your comprehensive guide to Zig programming through practical, tested recipes.

## About This Book

This cookbook is organized into 5 phases covering 20 chapters with ~200 recipes:

- **Phase 1: Foundation & Philosophy** - Idiomatic Zig patterns
- **Phase 2: Core Recipes** - Essential Zig programming techniques
- **Phase 3: Advanced Topics** - Deep dives into Zig's powerful features
- **Phase 4: Specialized Topics** - Network, concurrency, and C interop
- **Phase 5: Zig-Specific Paradigms** - Unique Zig capabilities

The recipe sources and build examples target **Zig v0.17.0** and are checked by the repository's test suite.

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

Growable lists start with `.empty` and receive an allocator when they grow
or deinitialize. C-backed examples import a module created by
`b.addTranslateC`; run them through the root build so their translated
headers and libraries are configured.

Run `./build.sh test` from the repository root for the recipe tests,
standalone build projects, and WebAssembly compilation checks. See the
repository README for ICU/SQLite development dependencies and platform limits.

## Navigation

Browse the chapters in the sidebar to explore recipes organized by topic.
