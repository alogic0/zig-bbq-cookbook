# Recipe 13.14: Launching a Browser

## Problem

A command-line application needs to open a URL or generated HTML file in a browser while keeping arguments, child-process ownership, and URL policy explicit.

## Solution

Pass `std.Io` to the launcher. On Linux and macOS, the recipe uses `std.process.spawn` with an argument array and waits for the launcher process. On Windows, it uses `ShellExecuteW` with UTF-16 strings.

```zig
{{#include ../../../code/04-specialized/13-utility-scripting/recipe_13_14.zig:open_url}}
```

In an application, call `openURL(init.io, init.gpa, url)` from `main(init: std.process.Init)`. Completion refers to the launcher operation; it does not track the browser window's lifetime.

## Discussion

### Platform Selection

```zig
{{#include ../../../code/04-specialized/13-utility-scripting/recipe_13_14.zig:browser_launcher}}
```

Keep the executable and URL as separate arguments. `spawn` does not interpret shell syntax. The recipe additionally applies a conservative URL-character policy, which rejects some otherwise valid URLs, including ones containing an unescaped ampersand.

`defer process.kill(io)` releases an unfinished child on errors; after a successful `wait(io)`, it has no child left to kill. Programs with pipes must also drain them, as explained in [Recipe 13.5](05-executing-commands.md). Here stdout and stderr are ignored.

### Choosing a Browser

```zig
{{#include ../../../code/04-specialized/13-utility-scripting/recipe_13_14.zig:specific_browser}}
```

Browser executable names and available flags depend on the installation. A missing executable or launcher failure must be handled by the application. Only the host-independent validation and construction logic is exercised by the automated tests.

### Building and Validating URLs

```zig
{{#include ../../../code/04-specialized/13-utility-scripting/recipe_13_14.zig:url_builder}}
```

The builder copies query keys and values into allocator-owned storage and escapes query components. Release the builder and any returned URL using their documented allocator ownership.

```zig
{{#include ../../../code/04-specialized/13-utility-scripting/recipe_13_14.zig:url_validator}}
```

URL validation is a policy choice. Character filtering alone does not authorize a destination or make a remote website trustworthy. Applications accepting external URLs should select permitted schemes and hosts for their own use case.

### Launch Options and Restricted Destinations

```zig
{{#include ../../../code/04-specialized/13-utility-scripting/recipe_13_14.zig:browser_options}}
```

```zig
{{#include ../../../code/04-specialized/13-utility-scripting/recipe_13_14.zig:safe_launcher}}
```

The launcher borrows supplied strings while constructing its command. Keep the URL, browser path, and other options alive until the call returns.

### Opening a Generated HTML File

```zig
{{#include ../../../code/04-specialized/13-utility-scripting/recipe_13_14.zig:html_file_opener}}
```

Resolve a real filesystem path with the I/O API before constructing the file URL. Filesystem paths and URL paths have different escaping rules; review filenames with reserved URL characters when extending this example.

The automated suite checks URL validation and command construction without opening a browser. Actual launches require an installed browser and a desktop session.

## See Also

- [Recipe 13.5: Executing Commands](05-executing-commands.md)
- [Recipe 13.15: Parsing Command-Line Options](15-parsing-command-line.md)

Full compilable example: [`code/04-specialized/13-utility-scripting/recipe_13_14.zig`](../../../code/04-specialized/13-utility-scripting/recipe_13_14.zig)
