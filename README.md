<p align="center">
  <img src="assets/zero_bbq_logo_500px.png" width="300" alt="Zig BBQ Logo" />
</p>

<h1 align="center">Zig BBQ Cookbook</h1>

<p align="center">
  <a href="https://alogic0.github.io/zig-bbq-cookbook/"><strong>Read the Cookbook Online</strong></a>
  · <a href="https://alogic0.github.io/zig-bbq-cookbook/zig-bbq-cookbook.zip"><strong>Download ZIP</strong></a>
</p>

<p align="center">
  <strong>A comprehensive cookbook-style guide for Zig programming</strong>
</p>

<p align="center">
  <a href="https://alogic0.github.io/zig-bbq-cookbook/"><img src="https://img.shields.io/badge/docs-live-blue.svg" alt="Documentation"></a>
  <a href="https://github.com/alogic0/zig-bbq-cookbook/actions/workflows/gh-pages.yml"><img src="https://img.shields.io/github/actions/workflow/status/alogic0/zig-bbq-cookbook/gh-pages.yml?branch=main" alt="Build Status"></a>
  <a href="https://ziglang.org/download/"><img src="https://img.shields.io/badge/zig-0.17.1-orange.svg" alt="Zig 0.17.1"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-green.svg" alt="License"></a>
</p>

---

## About

The Zig BBQ Cookbook is a comprehensive, cookbook-style guide teaching Zig programming through practical, tested examples. Organized into 5 phases covering 20 chapters with over 200 recipes, this resource takes you from beginner basics to advanced Zig paradigms.

**Live Documentation**: [https://alogic0.github.io/zig-bbq-cookbook/](https://alogic0.github.io/zig-bbq-cookbook/)

**Repository**: [https://github.com/alogic0/zig-bbq-cookbook](https://github.com/alogic0/zig-bbq-cookbook)

## Features

- **Code-First Approach**: Recipes have compilable `.zig` sources and focused tests
- **Single Source of Truth**: Markdown documentation uses named code anchors to include code directly from tested files
- **Comprehensive Testing**: The root suite discovers the recipe sources, runs their tests, compiles public APIs and executable entry points, and checks the standalone projects and WebAssembly modules
- **Beginner to Advanced**: Progressive learning path from bootcamp basics to advanced metaprogramming
- **Zig 0.17.1** for both recipes and the native book builder

## Progress

**Total: 239 recipes complete (100%)**

### All Phases Complete
- **Phase 0: Zig Bootcamp** - 14/14 recipes (100%)
- **Phase 1: Foundation & Philosophy** - 5/5 recipes (100%)
- **Phase 2: Core Recipes** - 81/81 recipes (100%)
- **Phase 3: Advanced Topics** - 60/60 recipes (100%)
- **Phase 4: Specialized Topics** - 47/47 recipes (100%)
- **Phase 5: Zig Paradigms** - 32/32 recipes (100%)

## Quick Start

To read offline, extract the entire ZIP and open `book/index.html` in your
browser. Reading and searching the book require no local server or Zig compiler.

### Requirements

- **Zig 0.17.1** for all recipes, tests and the book builder.
- **ICU and SQLite development headers/libraries**, plus `pkg-config`, for the C-backed recipes. On Debian/Ubuntu: `sudo apt-get install libicu-dev libsqlite3-dev pkg-config`.
- The full runtime suite targets a **Linux host**. Serial-port and interactive-terminal examples are compiled without requiring attached hardware; selected tests explicitly skip facilities they cannot exercise. Cross-platform build checks compile foreign targets without running them.

The wrapper selects the required compiler from `~/.zig/<version>/files/zig`,
then checks `zig` on PATH. Set `ZIG_EXE` to select a compiler explicitly.
The first documentation build downloads the pinned Markdown Viewer package
and its dependencies. Later builds use the package cache. The [builder
notes](tools/book/README.md) explain how to test a local Viewer checkout.

The builder, preview server, link checker and test runners are implemented in Zig.

### Running Tests

Run all recipe tests and build checks, or select a chapter or recipe:

~~~bash
./build.sh test

# A substring filter limits the recipe paths:
zig build test -Drecipe=12-concurrency
zig build test -Drecipe=recipe_6_6.zig

# Compile the build-system example for Linux, macOS and Windows:
zig build check-cross

# Recipes without translated C imports can also run directly:
zig test code/02-core/01-data-structures/recipe_1_1.zig
~~~

Use `zig build check-recipes` to compile without running the recipe tests.
`zig build check-projects` and `zig build check-wasm` select the standalone
project and WebAssembly checks. `-Dicu=false` explicitly excludes the ICU
recipe when its development files are unavailable; the default includes it.
Tests use local files, local POSIX commands, and loopback sockets. A few
recipes are protocol simulations, which their text identifies separately
from live network operations.

### Building the Documentation

~~~bash
# Build all pages into book/
./build.sh book

# Test parsing, includes and link handling
./build.sh test-book

# Check generated pages, local links, fragments and search
./build.sh check

# Serve at http://127.0.0.1:3000 with rebuilds and live reload
./build.sh serve
~~~

The native generator imports the public `renderer` module from
[zig-markdown-viewer](https://github.com/alogic0/zig-markdown-viewer), with its
Markdown parser and syntax highlighters. This branch also uses the viewer's
stylesheet: system typography, light/dark palettes, rounded code blocks and
syntax colors. The default theme follows the system preference; readers can
choose Light or Dark. Rust, Cargo and mdBook are no longer required to build
the documentation.

Inputs remain `src/SUMMARY.md`, Markdown under `src/`, anchored code
under `code/`, `book.toml`, `theme/` and `assets/`.
Pages outside SUMMARY are also rendered and searchable. Relative links and
heading fragments work on GitHub Pages and when opening `book/index.html`
directly. The site includes collapsible navigation, previous/next links, theme
selection, native syntax highlighting, code copying, line numbers, full-text
search and a combined print view.

A failed render leaves the previous output intact. Successful builds replace
the generated directory, removing stale pages.
See [the builder notes](tools/book/README.md) for supported inputs and source
provenance.

### GitHub Pages and CI

[Build and deploy Zig cookbook](.github/workflows/gh-pages.yml) runs on pull
requests targeting `main`, pushes to `main`, and manual dispatches. It checks
out the cookbook and uses Zig 0.17.1 to run the
recipe and cross-compilation checks, test the builder, generate `book/`
and check the pages, links and search index. Successful builds from `main` publish to
[GitHub Pages](https://alogic0.github.io/zig-bbq-cookbook/). Pull requests and
manual runs on other branches only run the build checks.

To enable publishing in a new fork:

1. Enable workflows in the repository's **Actions** tab if GitHub has disabled
   them for the fork.
2. Open **Settings → Pages → Build and deployment** and set **Source** to
   **GitHub Actions**.
3. Push the workflow to `main`, or select **Build and deploy Zig cookbook →
   Run workflow** in the Actions tab with `main` selected.

The workflow packages the checked `book/` directory, extracts the ZIP and
compares key files before adding `zig-bbq-cookbook.zip` to the Pages artifact.
Each successful deployment updates the site and the offline download together.
Only the deployment job receives Pages write permission. If you fork this
repository under another owner, update the site links in this README and
`src/README.md` and the repository/edit URLs in `book.toml`.
See GitHub's [publishing source instructions](https://docs.github.com/en/pages/getting-started-with-github-pages/configuring-a-publishing-source-for-your-github-pages-site)
for the repository settings.

### Checks with local Zig tools

With the relevant projects built under `~/prog`:

~~~bash
# Use zigrep, jqz and zig-file-audit to check the generated output:
./build.sh check-tools

# With ./build.sh serve running, exercise the book using zig-cdp:
./build.sh check-browser
~~~

Browser checks cover desktop and mobile navigation, search, light/dark/system
themes, theme persistence, code copying, and print anchors. Reports and
light/dark/mobile screenshots are saved beneath
`.zig-cache/`. `BOOK_TOOLS_ROOT` can replace `~/prog`; individual
overrides are `ZIGREP_EXE`, `JQZ_EXE`, `ZIG_FILE_AUDIT_EXE` and
`ZIG_CDP_EXE`. These tools are optional development checks.

## Project Structure

```
zig-bbq-cookbook/
├── book.toml                    # Book metadata and rendering options
├── build.sh                     # Book builds, preview and verification
├── build.zig                    # Zig 0.17.1 recipe tests
├── tools/book/                  # Zig 0.17.1 documentation generator
├── build.zig.zon                # Package manifest
├── src/                         # Markdown recipes (documentation)
│   ├── SUMMARY.md              # Table of contents
│   ├── 00-bootcamp/            # Phase 0: Zig Bootcamp
│   ├── 01-foundation/          # Phase 1: Foundation & Philosophy
│   ├── 02-core/                # Phase 2: Core Recipes
│   ├── 03-advanced/            # Phase 3: Advanced Topics
│   ├── 04-specialized/         # Phase 4: Specialized Topics
│   └── 05-zig-paradigms/       # Phase 5: Zig Paradigms
├── code/                        # Compilable .zig files (mirroring src/)
│   ├── 00-bootcamp/            # Bootcamp code examples
│   ├── 01-foundation/          # Foundation code examples
│   ├── 02-core/                # Core recipes code
│   ├── 03-advanced/            # Advanced topics code
│   ├── 04-specialized/         # Specialized topics code
│   └── 05-zig-paradigms/       # Zig paradigms code
├── theme/                       # Viewer styles, math font and book controls
├── assets/                      # Images and static assets
└── book/                        # Built documentation (generated)
```

## Recipe Format

Each recipe follows a consistent Problem/Solution/Discussion structure:

```markdown
# Recipe Title

## Problem
What problem this recipe solves.

## Solution
Zig code demonstrating the solution using `{{#include}}` directives.

\`\`\`zig
{{#include ../code/phase/chapter/recipe_x_y.zig:anchor_name}}
\`\`\`

## Discussion
How it works, Zig-specific considerations, and best practices.

## See Also
Links to related recipes.
```

The recipe sources live in `code/` and are checked by the root test suite. Named includes pull those examples into the book; surrounding snippets illustrate individual calls or variations and use the declarations explained on their page.

## Contributing

Contributions are welcome! When adding recipes:

1. **Write code first** - Create compilable `.zig` file in `code/` directory
2. **Add anchors** - Mark code sections with `// ANCHOR: name` comments
3. **Write tests** - Use `std.testing` and `testing.allocator` to catch memory leaks
4. **Test thoroughly** - Run `zig test` to ensure code compiles and passes
5. **Write markdown** - Create `.md` file in `src/` using `{{#include}}` directives
6. **Verify build** - Run `./build.sh book` to ensure documentation renders correctly

## Book Structure

The cookbook is organized into 5 progressive phases:

### Phase 0: Zig Bootcamp (14 recipes)
Introduction to Zig fundamentals for absolute beginners.

### Phase 1: Foundation & Philosophy (5 recipes)
Idiomatic patterns, error handling, testing, and safety.

### Phase 2: Core Recipes (81 recipes)
Practical solutions for everyday programming tasks:
- Data structures and algorithms
- Strings and text processing
- Numbers, dates, and iterators
- Files and I/O operations

### Phase 3: Advanced Topics (60 recipes)
Deep dives into complex Zig features:
- Data encoding (CSV, JSON, XML)
- Functions and callbacks
- Structs, unions, and object patterns
- Metaprogramming with comptime
- Modules and build system

### Phase 4: Specialized Topics (40 recipes)
Domain-specific programming:
- Network and web programming
- Concurrency and parallelism
- System administration
- Testing and debugging
- C interoperability

### Phase 5: Zig Paradigms (30 recipes)
Advanced Zig-specific patterns:
- Build system mastery
- Advanced comptime metaprogramming
- Explicit memory management patterns
- WebAssembly and freestanding targets
- High-performance networking

## Writing Style

The cookbook aims for:
- Clear, beginner-friendly explanations without condescension
- Concise, practical examples that solve real problems
- Real, compilable code with comprehensive tests
- Fun and engaging tone, not academic or overly formal
- Comparisons to other languages (especially Python) where helpful

## License

MIT License - see [LICENSE](LICENSE) for details.

## Acknowledgments

Built with:
- [zig-markdown-viewer](https://github.com/alogic0/zig-markdown-viewer) - Native rendering, highlighting and styles
- [zig-html-tokenizer](https://github.com/alogic0/zig-html-tokenizer) - HTML attributes and search text
- [Zig](https://ziglang.org/) - The Zig programming language

Inspired by:
- [Zig Cookbook](https://github.com/zigcc/zig-cookbook) - Another excellent Zig cookbook worth checking out!

---

<p align="center">
  <strong>Happy Zigging!</strong>
</p>
