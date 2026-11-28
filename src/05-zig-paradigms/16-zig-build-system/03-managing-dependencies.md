# Recipe 16.3: Managing Dependencies

## Problem

You need another Zig package and want its modules, target, and build options to be reproducible.

## Solution

Declare the dependency in [`build.zig.zon`](../../../code/05-zig-paradigms/16-zig-build-system/recipe_16_3/build.zig.zon), then obtain its module in [`build.zig`](../../../code/05-zig-paradigms/16-zig-build-system/recipe_16_3/build.zig). This recipe includes a small local dependency so the example builds without a placeholder download URL:

```zig
{{#include ../../../code/05-zig-paradigms/16-zig-build-system/recipe_16_3/build.zig.zon:dependencies_manifest}}
```

```zig
{{#include ../../../code/05-zig-paradigms/16-zig-build-system/recipe_16_3/build.zig:using_dependencies}}
```

Run it from the repository root:

```bash
zig build --build-file code/05-zig-paradigms/16-zig-build-system/recipe_16_3/build.zig
```

The package under `deps/my-dependency` exposes the module named `my-dependency`. The application imports that name with `@import("my-dependency")`.

## Discussion

### Local and Downloaded Packages

A `.path` dependency is resolved relative to the package containing the manifest. Include that directory in the package's `.paths` if you distribute the parent package.

A downloaded dependency uses `.url` and `.hash`. Pin a specific release or commit. Obtain the package hash with `zig fetch` and preserve exactly what the compiler prints; modern package hashes are opaque identifiers, not fixed-length `1220` strings.

```bash
# Substitute a real, reviewed package archive:
zig fetch --save https://example.org/package.tar.gz
```

The URL above illustrates the command syntax; it is not a dependency used by this recipe. `--save` updates the current manifest. Updating a dependency means selecting its new URL/revision and hash, then reviewing and testing that change. Clearing the cache does not update a pinned dependency.

### Package Identity and Compiler Version

Zig 0.17 manifests use an enum-literal package name, a package fingerprint, a package version, and a minimum Zig version. Keep a package's fingerprint stable when updating it. Follow the compiler's diagnostic when creating a new package identity.

`.minimum_zig_version` describes the required compiler. A dependency's release is selected by its URL/hash or local path; the build system does not interpret an arbitrary minimum/maximum dependency-version struct as a package constraint.

### Modules and Options

`b.dependency(name, options)` configures the dependency. `dep.module(name)` retrieves a module it exported with `b.addModule`. Pass the target and optimization options the dependency supports, then add the module to the consuming module's import table.

The import name used by application code can differ from the dependency key in the manifest. Both are explicit choices in [`build.zig`](../../../code/05-zig-paradigms/16-zig-build-system/recipe_16_3/build.zig).

### Dependency Graphs

Packages list their direct dependencies. Zig resolves their dependencies recursively. Avoid circular relationships and keep manifests limited to packages actually used by the project.

The companion [`recipe_16_3.zig`](../../../code/05-zig-paradigms/16-zig-build-system/recipe_16_3.zig) contains small data-model exercises about metadata, options, and dependency graphs. Those structs are illustrative application types; the standalone [`build.zig`](../../../code/05-zig-paradigms/16-zig-build-system/recipe_16_3/build.zig) and manifest above demonstrate the compiler's actual package API.

## See Also

- [Recipe 16.1: Basic build.zig setup](01-basic-build-setup.md)
- [Recipe 16.2: Multiple executables and libraries](02-multiple-artifacts.md)
- [Recipe 16.4: Custom build steps](04-custom-build-steps.md)
- [Recipe 16.6: Build options and configurations](06-build-options-configurations.md)

Full compilable examples: [`code/05-zig-paradigms/16-zig-build-system/recipe_16_3.zig`](../../../code/05-zig-paradigms/16-zig-build-system/recipe_16_3.zig) and the adjacent project's [`build.zig`](../../../code/05-zig-paradigms/16-zig-build-system/recipe_16_3/build.zig).
