## Problem

You need to parse simple XML data to extract elements, attributes, and text content.

## Solution

### Find Element

```zig
{{#include ../../../code/03-advanced/06-data-encoding/recipe_6_3.zig:find_element}}
```

### Parse Attributes

```zig
{{#include ../../../code/03-advanced/06-data-encoding/recipe_6_3.zig:parse_attributes}}
```

### Find All Elements

```zig
{{#include ../../../code/03-advanced/06-data-encoding/recipe_6_3.zig:find_all_elements}}
```

## Discussion

### Basic XML Parsing

Zig doesn't have built-in XML support, so we build parsers manually:

```zig
pub fn parseSimpleElement(
    allocator: std.mem.Allocator,
    xml: []const u8,
    tag: []const u8,
) !?XmlElement {
    const content = findElement(xml, tag) orelse return null;

    const element = XmlElement{
        .name = tag,
        .attributes = std.StringHashMap([]const u8).init(allocator),
        .text = content,
        .allocator = allocator,
    };

    return element;
}

test "parse simple element" {
    const xml = "<user>Alice</user>";

    var element = (try parseSimpleElement(
        std.testing.allocator,
        xml,
        "user",
    )).?;
    defer element.deinit();

    try std.testing.expectEqualStrings("user", element.name);
    try std.testing.expectEqualStrings("Alice", element.text.?);
}
```

### Extracting Attributes

Parse XML attributes from element tags:

```zig
pub fn parseAttributes(
    allocator: std.mem.Allocator,
    tag_content: []const u8,
) !std.StringHashMap([]const u8) {
    var attrs = std.StringHashMap([]const u8).init(allocator);
    errdefer attrs.deinit();

    // First, remove the element name
    const first_space = std.mem.indexOfAny(u8, tag_content, " \t\n\r") orelse return attrs;
    const attrs_part = std.mem.trim(u8, tag_content[first_space..], " \t\n\r");

    var i: usize = 0;
    while (i < attrs_part.len) {
        // Skip whitespace
        while (i < attrs_part.len and (attrs_part[i] == ' ' or attrs_part[i] == '\t' or attrs_part[i] == '\n' or attrs_part[i] == '\r')) {
            i += 1;
        }
        if (i >= attrs_part.len) break;

        // Find key
        const key_start = i;
        while (i < attrs_part.len and attrs_part[i] != '=' and attrs_part[i] != ' ' and attrs_part[i] != '\t') {
            i += 1;
        }
        const key = std.mem.trim(u8, attrs_part[key_start..i], " \t");

        // Skip whitespace and =
        while (i < attrs_part.len and (attrs_part[i] == ' ' or attrs_part[i] == '\t' or attrs_part[i] == '=')) {
            i += 1;
        }
        if (i >= attrs_part.len) break;

        // Find value
        var value: []const u8 = undefined;
        if (attrs_part[i] == '"') {
            // Quoted value
            i += 1;
            const value_start = i;
            while (i < attrs_part.len and attrs_part[i] != '"') {
                i += 1;
            }
            value = attrs_part[value_start..i];
            if (i < attrs_part.len) i += 1; // Skip closing quote
        } else {
            // Unquoted value
            const value_start = i;
            while (i < attrs_part.len and attrs_part[i] != ' ' and attrs_part[i] != '\t') {
                i += 1;
            }
            value = attrs_part[value_start..i];
        }

        try attrs.put(key, value);
    }

    return attrs;
}

test "parse attributes" {
    const tag = "user id=\"123\" name=\"Alice\"";

    var attrs = try parseAttributes(std.testing.allocator, tag);
    defer attrs.deinit();

    try std.testing.expectEqualStrings("123", attrs.get("id").?);
    try std.testing.expectEqualStrings("Alice", attrs.get("name").?);
}
```

### Finding All Elements

Extract multiple elements with the same tag:

```zig
pub fn findAllElements(
    allocator: std.mem.Allocator,
    xml: []const u8,
    tag: []const u8,
) ![][]const u8 {
    var results: std.ArrayList([]const u8) = .empty;
    errdefer results.deinit(allocator);

    const open_tag = try std.fmt.allocPrint(allocator, "<{s}", .{tag});
    defer allocator.free(open_tag);

    const close_tag = try std.fmt.allocPrint(allocator, "</{s}>", .{tag});
    defer allocator.free(close_tag);

    var pos: usize = 0;
    while (std.mem.indexOfPos(u8, xml, pos, open_tag)) |start| {
        // Verify this is an exact tag match, not a prefix
        // e.g., searching for <user should not match <username>
        const char_after_tag = start + open_tag.len;
        if (char_after_tag < xml.len) {
            const next_char = xml[char_after_tag];
            // Check for valid tag boundaries: '>', ' ', '\t', '\n', '\r', '/'
            if (next_char == '>' or next_char == ' ' or next_char == '\t' or
                next_char == '\n' or next_char == '\r' or next_char == '/')
            {
                // This is a valid tag match
                const tag_end = std.mem.indexOfPos(u8, xml, start, ">") orelse break;
                const end = std.mem.indexOfPos(u8, xml, tag_end, close_tag) orelse break;

                const content = xml[tag_end + 1 .. end];
                try results.append(allocator, content);

                pos = end + close_tag.len;
                continue;
            }
        }
        // Not a valid match, continue searching
        pos = start + open_tag.len;
    }

    return try results.toOwnedSlice(allocator);
}

test "find all elements" {
    const xml =
        \\<users>
        \\  <user>Alice</user>
        \\  <user>Bob</user>
        \\  <user>Charlie</user>
        \\</users>
    ;

    const users = try findAllElements(std.testing.allocator, xml, "user");
    defer std.testing.allocator.free(users);

    try std.testing.expectEqual(@as(usize, 3), users.len);
    try std.testing.expect(std.mem.indexOf(u8, users[0], "Alice") != null);
    try std.testing.expect(std.mem.indexOf(u8, users[1], "Bob") != null);
    try std.testing.expect(std.mem.indexOf(u8, users[2], "Charlie") != null);
}
```

### Nested Elements

Handle nested XML structures:

```zig
pub const XmlNode = struct {
    name: []const u8,
    text: ?[]const u8 = null,
    children: []XmlNode = &.{},
    attributes: std.StringHashMap([]const u8),
    allocator: std.mem.Allocator,

    pub fn deinit(self: *XmlNode) void {
        for (self.children) |*child| {
            child.deinit();
        }
        self.allocator.free(self.children);
        self.attributes.deinit();
    }
};

test "nested elements" {
    const xml =
        \\<person>
        \\  <name>Alice</name>
        \\  <address>
        \\    <city>New York</city>
        \\    <zip>10001</zip>
        \\  </address>
        \\</person>
    ;

    const name = findElement(xml, "name").?;
    try std.testing.expect(std.mem.indexOf(u8, name, "Alice") != null);

    const address = findElement(xml, "address").?;
    const city = findElement(address, "city").?;
    try std.testing.expect(std.mem.indexOf(u8, city, "New York") != null);

    const zip = findElement(address, "zip").?;
    try std.testing.expect(std.mem.indexOf(u8, zip, "10001") != null);
}
```

### Escaping Special Characters

Handle XML entities:

```zig
pub fn unescapeXml(allocator: std.mem.Allocator, text: []const u8) ![]u8 {
    var result: std.ArrayList(u8) = .empty;
    errdefer result.deinit(allocator);

    var i: usize = 0;
    while (i < text.len) {
        if (text[i] == '&') {
            if (std.mem.startsWith(u8, text[i..], "&lt;")) {
                try result.append(allocator, '<');
                i += 4;
            } else if (std.mem.startsWith(u8, text[i..], "&gt;")) {
                try result.append(allocator, '>');
                i += 4;
            } else if (std.mem.startsWith(u8, text[i..], "&amp;")) {
                try result.append(allocator, '&');
                i += 5;
            } else if (std.mem.startsWith(u8, text[i..], "&quot;")) {
                try result.append(allocator, '"');
                i += 6;
            } else if (std.mem.startsWith(u8, text[i..], "&apos;")) {
                try result.append(allocator, '\'');
                i += 6;
            } else {
                try result.append(allocator, text[i]);
                i += 1;
            }
        } else {
            try result.append(allocator, text[i]);
            i += 1;
        }
    }

    return try result.toOwnedSlice(allocator);
}

test "unescape xml" {
    const escaped = "Hello &lt;world&gt; &amp; &quot;friends&quot;";

    const unescaped = try unescapeXml(std.testing.allocator, escaped);
    defer std.testing.allocator.free(unescaped);

    try std.testing.expectEqualStrings("Hello <world> & \"friends\"", unescaped);
}
```

### Validating XML

Basic XML validation:

```zig
pub fn isWellFormed(xml: []const u8) bool {
    var depth: i32 = 0;
    var i: usize = 0;

    while (i < xml.len) {
        if (xml[i] == '<') {
            if (i + 1 < xml.len and xml[i + 1] == '/') {
                // Closing tag
                depth -= 1;
                if (depth < 0) return false;
            } else if (i + 1 < xml.len and xml[i + 1] != '!' and xml[i + 1] != '?') {
                // Opening tag (skip comments and declarations)
                depth += 1;
            }
        }
        i += 1;
    }

    return depth == 0;
}

test "validate xml" {
    try std.testing.expect(isWellFormed("<root><child>text</child></root>"));
    try std.testing.expect(!isWellFormed("<root><child>text</root>"));
    try std.testing.expect(!isWellFormed("<root><child>text</child>"));
}
```

### Reading XML from Files

Load and parse XML files:

```zig
pub fn parseXmlFile(
    io: std.Io,
    allocator: std.mem.Allocator,
    path: []const u8,
) ![]u8 {
    const file = try std.Io.Dir.cwd().openFile(io, path, .{});
    defer file.close(io);

    const xml_content = try (read_bytes: {
        var raw_reader = file.readerStreaming(io, &.{});
        break :read_bytes raw_reader.interface.allocRemaining(allocator, .limited(10 * 1024 * 1024));
    });
    return xml_content;
}

test "read xml file" {
    const io = std.testing.io;
    const xml_content = "<test>content</test>";

    // Create temporary file
    var tmp_dir = std.testing.tmpDir(.{});
    defer tmp_dir.cleanup();

    var tmp_file = try tmp_dir.dir.createFile(io, "test.xml", .{});
    try tmp_file.writeStreamingAll(io, xml_content);
    tmp_file.close(io);

    // Read it back using the tmp_dir
    const file = try tmp_dir.dir.openFile(io, "test.xml", .{});
    defer file.close(io);

    const content = try (read_bytes: {
        var raw_reader = file.readerStreaming(io, &.{});
        break :read_bytes raw_reader.interface.allocRemaining(std.testing.allocator, .limited(10 * 1024 * 1024));
    });
    defer std.testing.allocator.free(content);

    try std.testing.expectEqualStrings(xml_content, content);
}
```

### Using C Libraries

For full XML support, use a library such as libxml2. In Zig 0.17.0, generate a header including `<libxml/parser.h>` and `<libxml/tree.h>` and translate it with `b.addTranslateC`. Use `translated.linkSystemLibrary("xml2", .{})` to discover its include paths through pkg-config, expose `translated.createModule()` as `c`, and link libc and `xml2` on the application module. See [Recipe 15.1](../../04-specialized/15-c-interoperability/01-accessing-c-code.md) for the build pattern.

The application then imports the generated module:

```zig
const c = @import("c");

pub fn parseXmlWithLibxml2(xml: []const u8) !*c.xmlDoc {
    const len = std.math.cast(c_int, xml.len) orelse return error.XmlTooLarge;
    return c.xmlReadMemory(xml.ptr, len, null, null, c.XML_PARSE_NONET) orelse error.InvalidXml;
}
```

The caller owns the document and must release it with `c.xmlFreeDoc`. Install libxml2's development headers and pkg-config metadata to build this optional integration. The native parser examples in this recipe do not need libxml2.

### Performance Considerations

**Manual Parsing:**
- Fast for simple, known XML structures
- Low memory overhead
- No external dependencies
- Limited validation

**Using libxml2:**
- Full XML specification support
- Better error handling
- Heavier dependency
- More complex to integrate

**Best Practices:**
```zig
// Good: Parse once, reuse results
const elements = try findAllElements(allocator, xml, "item");
defer allocator.free(elements);
for (elements) |elem| {
    try processElement(elem);
}

// Bad: Repeated parsing
for (0..count) |i| {
    const elem = findElement(xml, "item"); // Inefficient!
}
```

### Error Handling

Handle malformed XML gracefully:

```zig
pub const XmlError = error{
    MalformedXml,
    UnexpectedEndOfInput,
    InvalidTag,
};

pub fn parseElementSafe(xml: []const u8, tag: []const u8) XmlError![]const u8 {
    if (!isWellFormed(xml)) {
        return error.MalformedXml;
    }

    const content = findElement(xml, tag) orelse return error.InvalidTag;

    return content;
}

test "error handling" {
    const bad_xml = "<root><unclosed>";

    const result = parseElementSafe(bad_xml, "root");
    try std.testing.expectError(error.MalformedXml, result);
}
```

### Common Patterns

**Configuration files:**
```zig
pub fn loadConfig(io: std.Io, allocator: std.mem.Allocator, path: []const u8) !Config {
    const xml = try parseXmlFile(io, allocator, path);
    defer allocator.free(xml);

    const host = findElement(xml, "host") orelse return error.MissingHost;
    const port = findElement(xml, "port") orelse return error.MissingPort;

    return Config{
        .host = try allocator.dupe(u8, host),
        .port = try std.fmt.parseInt(u16, port, 10),
    };
}
```

**Data extraction:**
```zig
pub fn extractData(allocator: std.mem.Allocator, xml: []const u8) ![]Data {
    const items = try findAllElements(allocator, xml, "item");
    defer allocator.free(items);

    var results: std.ArrayList(Data) = .empty;
    errdefer results.deinit(allocator);

    for (items) |item| {
        const name = findElement(item, "name") orelse continue;
        const value = findElement(item, "value") orelse continue;

        try results.append(allocator, Data{
            .name = try allocator.dupe(u8, name),
            .value = try std.fmt.parseInt(i32, value, 10),
        });
    }

    return try results.toOwnedSlice(allocator);
}
```

### Limitations

This simple parser handles basic XML but doesn't support:
- CDATA sections
- Processing instructions
- Namespaces
- DTD validation
- Complex entity references

For production XML parsing, consider using libxml2 or a Zig XML library.

### Related Functions

- `std.mem.indexOf()` - Find substrings
- `std.mem.tokenizeAny()` - Split strings
- `std.mem.trim()` - Remove whitespace
- `std.StringHashMap` - Store attributes
- `std.ArrayList` - Dynamic arrays
- `std.Io.Dir.readFileAlloc(io, path, allocator, limit)` - Read files
