# Chapter 15: C Interoperability

Learn to seamlessly integrate Zig with C code.

## Topics

- [Accessing C code with `b.addTranslateC`](01-accessing-c-code.md)
- [Writing C extension modules](02-writing-c-library.md) (exporting Zig functions with `export`)
- [Array operations across boundaries](03-passing-arrays.md) (C pointers to multi-item pointers `[*]T`)
- [Managing opaque pointers in extensions](04-managing-opaque-types.md)
- [Wrapping existing C libraries with Zig](05-wrapping-c-libraries.md)
- [Calling Zig from C](02-writing-c-library.md)
- [Managing memory between C and Zig](04-managing-opaque-types.md)
- [Passing NULL-terminated strings](06-null-terminated-strings.md) (`std.cstr`, sentinels `[*:0]u8`)
- Passing Unicode strings to C
- [Wrapping C variadic functions](07-variadic-arguments.md)
