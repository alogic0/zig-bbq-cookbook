# Chapter 19: WebAssembly and Freestanding Targets

WebAssembly (WASM) is a binary instruction format that runs in web browsers and other environments at near-native speed. Zig excels at targeting WebAssembly because it requires no runtime, has explicit memory management, and produces small, efficient binaries.

This chapter covers building WebAssembly modules with Zig, bridging between Zig and JavaScript, and handling the constraints of freestanding environments.

## What You'll Learn

- [Compiling Zig to WebAssembly modules](01-basic-wasm-module.md)
- [Exporting Zig functions for JavaScript to call](02-exporting-functions.md)
- [Importing JavaScript functions into Zig](03-importing-javascript-functions.md)
- [Passing data between Zig and JavaScript via linear memory](04-passing-strings-and-data.md)
- [Managing memory in freestanding environments](05-custom-allocators.md)
- [Implementing custom panic handlers for WASM](06-panic-handler.md)

## Freestanding Targets

The `wasm32-freestanding` target means your code runs without an operating system. This has important implications:

- No standard I/O (no `std.Io.File.stdout()`)
- No filesystem access
- No system allocator
- You must implement your own panic handler
- Limited standard library functionality

These constraints require explicit handling, which this chapter demonstrates through practical recipes.

## Target Audience

This chapter assumes you're comfortable with:
- Basic Zig programming (see [Phase 0: Zig Bootcamp](../../00-bootcamp/index.md))
- Memory management and allocators ([Recipe 0.12](../../00-bootcamp/12-allocators.md))
- Basic JavaScript and web development
- Understanding of how WebAssembly fits in web applications

## Getting Started

All recipes in this chapter use the `wasm32-freestanding` target and can be built with:

```bash
zig build-exe -O small -target wasm32-freestanding -fno-entry -rdynamic src/main.zig
```

The `-rdynamic` flag ensures exported symbols remain visible to JavaScript, and `-O small` optimizes for small binary size, critical for web distribution.
