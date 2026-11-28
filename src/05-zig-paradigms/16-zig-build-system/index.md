# Chapter 16: The Zig Build System

Master Zig's native build system to replace traditional build tools.

## Topics

- [Basic build scripts](01-basic-build-setup.md) (`zig build run` vs `zig build test`)
- [Managing dependencies with `build.zig.zon`](03-managing-dependencies.md) (Zig's package manager)
- [Cross-compiling projects](05-cross-compilation.md) (using `-Dtarget`)
- [Compiling mixed C/C++ and Zig projects](../../04-specialized/15-c-interoperability/01-accessing-c-code.md) (replacing CMake)
- [Embedding static assets](../17-advanced-comptime/06-build-time-resource-embedding.md) (`@embedFile` and build steps)
- [Creating custom build steps](04-custom-build-steps.md) (code generation)
- [Conditional compilation](06-build-options-configurations.md) (using `builtin` target OS/Arch)
