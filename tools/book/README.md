# Native book builder

Run `./build.sh book` from the cookbook root. Zig 0.17.1 fetches the
Markdown Viewer package pinned in [build.zig.zon](build.zig.zon) and imports
its public `renderer` module. Local builds and CI use the same package.
The root recipe suite (`./build.sh test`) also uses Zig 0.17.1.

To try a local Viewer checkout, pass its path to `--fork` for each build.
For example, with the Viewer next to the cookbook, run these commands
from the cookbook root.

```sh
./build.sh test-book --fork "$PWD/../zig-markdown-viewer"
./build.sh book --fork "$PWD/../zig-markdown-viewer"
tools/book/zig-out/bin/zig-bbq-book check "$PWD"
```

The last command checks the generated pages using the executable built
with the local Viewer. Run `./build.sh book` again to return to the pinned
package. The generator renders Markdown and syntax highlighting at build
time. The published pages need only static hosting.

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
search text. A chapter and print fixture checks duplicate heading links,
Zig highlighting, math and Mermaid SVG. The generated-page check covers
every Markdown page and its local links, fragments, IDs and search entries.

`./build.sh check-tools` uses zigrep, zig-json-query's jqz, and zig-file-audit.
With the preview server running, `./build.sh check-browser` runs the checked-in
desktop and mobile sequences through zig-cdp, closes its owned browser, and
keeps reports/screenshots in `.zig-cache/`. These optional commands default
to built tools in `~/prog`; see the root README for overrides.

## Source provenance

The generator calls `renderer.renderAllocOptions` with safe URLs enabled.
Markdown Viewer selects the Markdown parser, math typesetter, syntax
highlighter, regex and Mermaid revisions. Generated `build-info.json` records
`renderer_version` from the imported module and `zig_version` from the compiler.
The book manifest pins the exact Viewer commit and its Zig package hash.

The HTML tokenizer adapter selects raw-text modes and restores whitespace
around trimmed text spans. The optional tool and browser checks use
zig-process 0.6.1 for child-process ownership.

To upgrade the renderer, test the candidate with `--fork`. Compare chapter
and print output, links, heading IDs and search entries. Once the Viewer
commit is published, update its URL and Zig package hash in `build.zig.zon`.
Repeat the builder and browser checks with the pinned package.

The styles under `theme/viewer/` remain at zig-markdown-viewer 0.21.4.
The content stylesheet and math font are unchanged, and
the math stylesheet uses a relative font URL for static hosting. See that
directory's README, checksum ledger, MIT license and font license.
The HTML uses the viewer's document and sidebar selectors. `theme/book.css`
adapts book controls, chapter navigation, line numbers and printing;
`theme/book.js` supplies browser controls and persistent light/dark/system
theme selection.
