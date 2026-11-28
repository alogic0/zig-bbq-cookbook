# Recipe 15.1: Accessing C Code from Zig

## Problem

You need to translate C headers and call functions such as `printf`, `sqrt`, or `strlen` from Zig 0.17.

## Solution

Translate the headers in `build.zig` with `b.addTranslateC`, then expose the translated declarations as a module. The recipe imports that module by name:

```zig
{{#include ../../../code/04-specialized/15-c-interoperability/recipe_15_1.zig:basic_cimport}}
```

For a standalone project containing `main.zig`, use this build file:

```zig
const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const headers = b.addWriteFiles();
    const translated = b.addTranslateC(.{
        .root_source_file = headers.add("bindings.h", "#include <stdio.h>\n#include <stdlib.h>\n#include <string.h>\n#include <math.h>\n"),
        .target = target,
        .optimize = optimize,
    });
    const module = b.createModule(.{
        .root_source_file = b.path("main.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    module.addImport("c", translated.createModule());
    const tests = b.addTest(.{ .root_module = module });
    b.step("test", "Run C interoperability tests").dependOn(&b.addRunArtifact(tests).step);
}
```

The cookbook's root build already translates the complete set of headers needed by this chapter. Run a recipe from the repository root:

```bash
zig build test -Drecipe=recipe_15_1.zig
```

## Discussion

### Calling C Functions

```zig
{{#include ../../../code/04-specialized/15-c-interoperability/recipe_15_1.zig:calling_printf}}
```

```zig
{{#include ../../../code/04-specialized/15-c-interoperability/recipe_15_1.zig:calling_math}}
```

Header translation supplies declarations; linking supplies implementations. Set `.link_libc = true` for libc calls, and use `module.linkSystemLibrary("name", .{})` for additional libraries. A direct `zig test file.zig -lc` does not provide the named `c` module used by these recipes.

### C Types and Strings

```zig
{{#include ../../../code/04-specialized/15-c-interoperability/recipe_15_1.zig:c_types}}
```

Use types such as `c_int`, `c_uint`, `c_long`, and `c_longdouble` where the C ABI requires them. A C `void *` commonly appears as `?*anyopaque`; translated `[*c]T` pointers can also be null and require explicit checks before dereferencing.

```zig
{{#include ../../../code/04-specialized/15-c-interoperability/recipe_15_1.zig:strlen_example}}
```

C strings need a terminating zero. Zig string literals have one; arbitrary slices may need an owned sentinel-terminated copy.

### Preprocessor Definitions and Platform Headers

Put `#define` directives before the relevant includes in the input header, or use the translate step's macro options. The cookbook header defines feature-test macros and uses `#ifdef _WIN32` to select platform headers. It is translated for the module's target, so its C type sizes match that target.

```zig
{{#include ../../../code/04-specialized/15-c-interoperability/recipe_15_1.zig:cdefine_example}}
```

```zig
{{#include ../../../code/04-specialized/15-c-interoperability/recipe_15_1.zig:conditional_import}}
```

Related headers can share one translated module. Zig modules then import the same declarations instead of translating a new copy for each source file.

### Constants, Buffers, and Errors

```zig
{{#include ../../../code/04-specialized/15-c-interoperability/recipe_15_1.zig:c_constants}}
```

```zig
{{#include ../../../code/04-specialized/15-c-interoperability/recipe_15_1.zig:allocator_with_c}}
```

Check C return codes and null pointers explicitly. Cast variadic arguments to their promoted C types, such as `c_int` or `f64`.

```zig
{{#include ../../../code/04-specialized/15-c-interoperability/recipe_15_1.zig:error_handling}}
```

### Inspecting Bindings

`zig translate-c header.h` can print translated declarations for inspection. The build step is preferable when generated bindings must track the target, include paths, macros, and input-header changes automatically.

## See Also

- [Recipe 15.2: Writing a Zig Library Callable from C](02-writing-c-library.md)
- [Recipe 15.5: Wrapping Existing C Libraries](05-wrapping-c-libraries.md)
- [Recipe 15.6: Passing NULL-terminated Strings to C Functions](06-null-terminated-strings.md)
- [Recipe 15.7: Calling C Functions with Variadic Arguments](07-variadic-arguments.md)

Full compilable example: [`code/04-specialized/15-c-interoperability/recipe_15_1.zig`](../../../code/04-specialized/15-c-interoperability/recipe_15_1.zig)
