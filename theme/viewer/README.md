# zig-markdown-viewer styles

These assets come from zig-markdown-viewer revision
c9316c1f7a4ade9466634de01d93984f41755e31 (0.21.4):

- content.css is an unchanged copy of extension/css/content.css.
- math.css comes from extension/css/math.css; its extension-only font URL is
  replaced with a relative URL for static hosting.
- fonts/ZigMathSTIX.woff2 and fonts/OFL.txt are unchanged copies from
  extension/css/fonts/.

LICENSE contains the viewer's MIT license. The math font retains its SIL Open
Font License. SHA256SUMS records the bundled files.

The generated HTML uses the viewer's document and sidebar selectors directly.
Book-specific controls, chapter grouping, line numbers and print adjustments
live in ../book.css. Light, dark and system themes use the viewer's color
variables and syntax palette.
