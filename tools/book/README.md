# Native book builder

Run `./build.sh book` from the repository root. This selects Zig 0.17.0 and
builds the generator defined here. The root recipe suite also targets Zig
0.17.0. The generator renders Markdown and syntax highlighting at
build time; the published pages need only static hosting.

`main.zig` assembles the site. `core.zig` handles configuration, SUMMARY,
code includes, URL rewriting, print anchors and search text. Each page gets a
temporary arena so rendering memory is released between chapters.

`serve.zig` provides the HTTP preview, watches content/configuration/assets,
rebuilds with the same native renderer, and reloads open pages after a successful
build. `check.zig` validates the generated site using the HTML tokenizer.
`integration.zig` tests publication and failure recovery in temporary
directories. `tooling.zig` runs the local Zig tools through zig-process with
bounded output, deadlines and owned browser cleanup. The shell launcher only
selects the compiler and starts these Zig commands.

The build reads these existing `book.toml` fields:

- Book title, description, language and source directory.
- Build output directory.
- Default theme (auto, light or dark), repository and edit URLs.
- Search enablement, result limit and teaser length.
- Print enablement, code copying and line numbers.

Strings use TOML basic strings compatible with JSON escapes. Unused mdBook
options are ignored by this generator. Search uses case-insensitive terms
combined with AND, with title matches ranked first. It indexes whole pages.

SUMMARY links determine sidebar and previous/next order; headings make
collapsible groups. Unlisted Markdown pages are generated and indexed too.
README.md maps to index.html. Named anchors and whole-file includes resolve
relative to the including file, support recursion up to 16 levels, and omit
anchor marker lines. Missing files, missing anchors and cycles fail the build.
Numeric line-range includes and mdBook plugins are outside this input format.

Use ordinary relative Markdown links for references. From
`src/00-bootcamp/03-hello-world.md`, link to `04-variables-constants.md` for
the next recipe or `../../code/00-bootcamp/hello.zig` for its source example.
The builder translates chapter links into HTML pages, or into anchors within
the print edition. Source links open the file published under `code/`. Run
`./build.sh check` after building to verify the links and fragments.

For a Zig example, place its include on the first line inside a `zig` or
`zon` fence. Use a whole-file include to display a complete program, as in
the first three Bootcamp recipes. Use a named anchor to display an excerpt.
**Copy full source**
copies the original file under `code/`, including its imports, helpers, tests,
and final newline. The builder embeds each referenced file once per page,
so copying also works offline. Shell commands and handwritten snippets use
**Copy** to copy the displayed text.

Generation happens in a separate output directory. Only a successful build
replaces the previous generated book. An existing target must carry this
builder's marker or recognizable mdBook output files. A concurrent build fails
while the staging directory is in use.

The output includes `build-info.json` and `search-index.json` for inspection
with `jqz`. The browser loads the equivalent `search-index.js` on demand,
which also supports opening the book from the filesystem.

## Verification

Run `./build.sh test-book`, `./build.sh book`, then
`./build.sh check`. The tests cover includes, malformed references,
duplicate SUMMARY pages, output paths, HTML attribute handling, print IDs and
search text. The generated-page check covers every Markdown page and its local
links, fragments, IDs and search entries.

`./build.sh check-tools` uses zigrep, zig-json-query's jqz, and zig-file-audit.
With the preview server running, `./build.sh check-browser` runs the checked-in
desktop and mobile sequences through zig-cdp, closes its owned browser, and
keeps reports/screenshots in `.zig-cache/`. These optional commands default
to built tools in `~/prog`; see the root README for overrides.

## Source provenance

The sources in `vendor/viewer/` are unchanged copies of the top-level
`src/*.zig` files from zig-markdown-viewer revision
`c9316c1f7a4ade9466634de01d93984f41755e31` (0.21.4).
The MIT license and SHA-256 ledger are beside them. Its editor support files
remain because the renderer also declares the viewer's Wasm exports.
The book calls the native `renderAllocOptions` API.

`build.zig.zon` pins each external package to a Git commit and verifies its
Zig package hash. The Markdown parser, math typesetter, syntax highlighter,
and regex use the viewer's revisions. Mermaid uses the public 0.9.1 commit
`efd60fa8e47c7d4900f4dae839f8f8e34302d317`.

The HTML tokenizer adapter selects raw-text modes and restores whitespace
around trimmed text spans. The optional tool and browser checks use
zig-process 0.6.1 for child-process ownership.

To update a dependency, review its native API, update its commit and package
hash in the manifest, and run the builder and browser checks. For a renderer
snapshot update, also refresh the files and checksums in `vendor/viewer/`.

The styles under `theme/viewer/` come from the same zig-markdown-viewer
revision as the renderer. Its content stylesheet and math font are unchanged;
the math stylesheet uses a relative font URL for static hosting. See that
directory's README, checksum ledger, MIT license and font license.
The HTML uses the viewer's document and sidebar selectors. `theme/book.css`
adapts book controls, chapter navigation, line numbers and printing;
`theme/book.js` supplies browser controls and persistent light/dark/system
theme selection.
