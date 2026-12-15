## Problem

You need to transfer files over HTTP with proper progress tracking, support for chunked transfers, and multipart form uploads.

## Solution

Zig provides file I/O capabilities through `std.Io.Dir` and can be combined with HTTP networking to implement file transfers. This recipe demonstrates download management, multipart form uploads, and progress tracking:

```zig
{{#include ../../../code/04-specialized/11-network-web/recipe_11_9.zig:progress_callback}}
```

### Downloading Files

The `Downloader` supports multiple download strategies with optional progress tracking:

```zig
pub const DownloadOptions = struct {
    chunk_size: usize = 8192,
    resume_from: ?usize = null,
    progress_callback: ?ProgressCallback = null,
    max_retries: u32 = 3,
};

pub const Downloader = struct {
    allocator: std.mem.Allocator,
    options: DownloadOptions,

    pub fn init(allocator: std.mem.Allocator, options: DownloadOptions) Downloader {
        return .{
            .allocator = allocator,
            .options = options,
        };
    }

    pub fn downloadToMemory(self: *Downloader, url: []const u8) ![]const u8 {
        _ = url;
        // Simulate download - in real implementation, use std.http.Client
        var buffer = std.ArrayList(u8).empty;
        defer buffer.deinit(self.allocator);

        const test_data = "File contents from server";
        try buffer.appendSlice(self.allocator, test_data);

        // Simulate progress
        if (self.options.progress_callback) |callback| {
            callback(test_data.len, test_data.len);
        }

        return buffer.toOwnedSlice(self.allocator);
    }

    pub fn downloadToFile(self: *Downloader, io: std.Io, url: []const u8, file_path: []const u8) !void {
        _ = url;
        const file = try std.Io.Dir.cwd().createFile(io, file_path, .{});
        defer file.close(io);

        const test_data = "Downloaded file content";
        try file.writeStreamingAll(io, test_data);

        if (self.options.progress_callback) |callback| {
            callback(test_data.len, test_data.len);
        }
    }

    pub fn downloadChunked(self: *Downloader, url: []const u8) ![]const u8 {
        _ = url;
        var buffer = std.ArrayList(u8).empty;
        defer buffer.deinit(self.allocator);

        // Simulate chunked download
        const chunks = [_][]const u8{ "chunk1", "chunk2", "chunk3" };
        var total_size: usize = 0;
        for (chunks) |chunk| {
            total_size += chunk.len;
        }

        var transferred: usize = 0;
        for (chunks) |chunk| {
            try buffer.appendSlice(self.allocator, chunk);
            transferred += chunk.len;

            if (self.options.progress_callback) |callback| {
                callback(transferred, total_size);
            }
        }

        return buffer.toOwnedSlice(self.allocator);
    }
};
```

### Multipart Form Uploads

The `MultipartForm` struct handles both text fields and file uploads using the `multipart/form-data` encoding:

```zig
pub const MultipartForm = struct {
    boundary: []const u8,
    fields: std.StringHashMap([]const u8),
    files: std.ArrayList(FileField),
    allocator: std.mem.Allocator,

    pub const FileField = struct {
        name: []const u8,
        filename: []const u8,
        content_type: []const u8,
        data: []const u8,
    };

    pub fn init(io: std.Io, allocator: std.mem.Allocator) !MultipartForm {
        // Generate cryptographically secure boundary
        // Using random bytes prevents boundary collision attacks where
        // malicious file content contains the boundary string
        var random_bytes: [16]u8 = undefined;
        try io.randomSecure(&random_bytes);

        var boundary_buf: [50]u8 = undefined;
        const hex = std.fmt.bytesToHex(random_bytes, .lower);
        const boundary = try std.fmt.bufPrint(&boundary_buf, "----Boundary{s}", .{hex});

        const owned_boundary = try allocator.dupe(u8, boundary);
        errdefer allocator.free(owned_boundary);

        return .{
            .boundary = owned_boundary,
            .fields = std.StringHashMap([]const u8).init(allocator),
            .files = std.ArrayList(FileField).empty,
            .allocator = allocator,
        };
    }

    pub fn deinit(self: *MultipartForm) void {
        self.allocator.free(self.boundary);

        var it = self.fields.iterator();
        while (it.next()) |entry| {
            self.allocator.free(entry.key_ptr.*);
            self.allocator.free(entry.value_ptr.*);
        }
        self.fields.deinit();

        for (self.files.items) |file| {
            self.allocator.free(file.name);
            self.allocator.free(file.filename);
            self.allocator.free(file.content_type);
            self.allocator.free(file.data);
        }
        self.files.deinit(self.allocator);
    }

    pub fn addField(self: *MultipartForm, name: []const u8, value: []const u8) !void {
        // HashMap Memory Leak Prevention
        //
        // Using getOrPut() instead of put() prevents memory leaks when the same
        // form field is added multiple times (e.g., updating a field value).
        //
        // This is critical for user-facing forms where duplicate field names
        // could occur due to user error or programmatic mistakes.
        //
        // See recipe_11_4.zig HttpResponse.setHeader for reference implementation.

        const owned_value = try self.allocator.dupe(u8, value);
        errdefer self.allocator.free(owned_value);

        const gop = try self.fields.getOrPut(name);
        if (gop.found_existing) {
            // Duplicate field: free old value, reuse existing key
            self.allocator.free(gop.value_ptr.*);
            gop.value_ptr.* = owned_value;
        } else {
            // New field: allocate key and store both
            const owned_name = try self.allocator.dupe(u8, name);
            gop.key_ptr.* = owned_name;
            gop.value_ptr.* = owned_value;
        }
    }

    pub fn addFile(self: *MultipartForm, name: []const u8, filename: []const u8, content_type: []const u8, data: []const u8) !void {
        const owned_name = try self.allocator.dupe(u8, name);
        errdefer self.allocator.free(owned_name);

        const owned_filename = try self.allocator.dupe(u8, filename);
        errdefer self.allocator.free(owned_filename);

        const owned_content_type = try self.allocator.dupe(u8, content_type);
        errdefer self.allocator.free(owned_content_type);

        const owned_data = try self.allocator.dupe(u8, data);
        errdefer self.allocator.free(owned_data);

        const file = FileField{
            .name = owned_name,
            .filename = owned_filename,
            .content_type = owned_content_type,
            .data = owned_data,
        };

        try self.files.append(self.allocator, file);
    }

    pub fn build(self: *const MultipartForm) ![]const u8 {
        var buffer = std.ArrayList(u8).empty;
        defer buffer.deinit(self.allocator);

        // Add text fields
        var it = self.fields.iterator();
        while (it.next()) |entry| {
            try buffer.appendSlice(self.allocator, "--");
            try buffer.appendSlice(self.allocator, self.boundary);
            try buffer.appendSlice(self.allocator, "\r\n");
            try buffer.appendSlice(self.allocator, "Content-Disposition: form-data; name=\"");
            try buffer.appendSlice(self.allocator, entry.key_ptr.*);
            try buffer.appendSlice(self.allocator, "\"\r\n\r\n");
            try buffer.appendSlice(self.allocator, entry.value_ptr.*);
            try buffer.appendSlice(self.allocator, "\r\n");
        }

        // Add file fields
        for (self.files.items) |file| {
            try buffer.appendSlice(self.allocator, "--");
            try buffer.appendSlice(self.allocator, self.boundary);
            try buffer.appendSlice(self.allocator, "\r\n");
            try buffer.appendSlice(self.allocator, "Content-Disposition: form-data; name=\"");
            try buffer.appendSlice(self.allocator, file.name);
            try buffer.appendSlice(self.allocator, "\"; filename=\"");
            try buffer.appendSlice(self.allocator, file.filename);
            try buffer.appendSlice(self.allocator, "\"\r\n");
            try buffer.appendSlice(self.allocator, "Content-Type: ");
            try buffer.appendSlice(self.allocator, file.content_type);
            try buffer.appendSlice(self.allocator, "\r\n\r\n");
            try buffer.appendSlice(self.allocator, file.data);
            try buffer.appendSlice(self.allocator, "\r\n");
        }

        // Final boundary
        try buffer.appendSlice(self.allocator, "--");
        try buffer.appendSlice(self.allocator, self.boundary);
        try buffer.appendSlice(self.allocator, "--\r\n");

        return buffer.toOwnedSlice(self.allocator);
    }

    pub fn getContentType(self: *const MultipartForm) ![]const u8 {
        var buffer = std.ArrayList(u8).empty;
        defer buffer.deinit(self.allocator);

        try buffer.appendSlice(self.allocator, "multipart/form-data; boundary=");
        try buffer.appendSlice(self.allocator, self.boundary);

        return buffer.toOwnedSlice(self.allocator);
    }
};
```

### Uploading Files

The `Uploader` provides convenient methods for file and data uploads:

```zig
pub const UploadOptions = struct {
    content_type: ?[]const u8 = null,
    chunk_size: usize = 8192,
    progress_callback: ?ProgressCallback = null,
};

pub const Uploader = struct {
    allocator: std.mem.Allocator,
    options: UploadOptions,

    pub fn init(allocator: std.mem.Allocator, options: UploadOptions) Uploader {
        return .{
            .allocator = allocator,
            .options = options,
        };
    }

    pub fn uploadFile(self: *Uploader, io: std.Io, url: []const u8, file_path: []const u8) !void {
        _ = url;
        const file = try std.Io.Dir.cwd().openFile(io, file_path, .{});
        defer file.close(io);

        const stat = try file.stat(io);
        const file_size = stat.size;

        // Simulate chunked upload
        var uploaded: usize = 0;
        while (uploaded < file_size) {
            const chunk_size = @min(self.options.chunk_size, file_size - uploaded);
            uploaded += chunk_size;

            if (self.options.progress_callback) |callback| {
                callback(uploaded, file_size);
            }
        }
    }

    pub fn uploadData(self: *Uploader, url: []const u8, data: []const u8) !void {
        _ = url;
        if (self.options.progress_callback) |callback| {
            callback(data.len, data.len);
        }
    }
};
```

### Resumable Downloads

The `ResumeInfo` struct enables resuming interrupted downloads:

```zig
pub const ResumeInfo = struct {
    url: []const u8,
    file_path: []const u8,
    bytes_downloaded: usize,
    total_bytes: ?usize,
    allocator: std.mem.Allocator,

    pub fn init(allocator: std.mem.Allocator, url: []const u8, file_path: []const u8) !ResumeInfo {
        const owned_url = try allocator.dupe(u8, url);
        errdefer allocator.free(owned_url);

        const owned_file_path = try allocator.dupe(u8, file_path);

        return .{
            .url = owned_url,
            .file_path = owned_file_path,
            .bytes_downloaded = 0,
            .total_bytes = null,
            .allocator = allocator,
        };
    }

    pub fn deinit(self: *ResumeInfo) void {
        self.allocator.free(self.url);
        self.allocator.free(self.file_path);
    }

    pub fn save(self: *const ResumeInfo, io: std.Io, resume_file: []const u8) !void {
        const file = try std.Io.Dir.cwd().createFile(io, resume_file, .{});
        defer file.close(io);

        var buffer = std.ArrayList(u8).empty;
        defer buffer.deinit(self.allocator);

        try buffer.print(self.allocator, "{d}\n", .{self.bytes_downloaded});
        if (self.total_bytes) |total| {
            try buffer.print(self.allocator, "{d}\n", .{total});
        }

        try file.writeStreamingAll(io, buffer.items);
    }

    pub fn load(io: std.Io, allocator: std.mem.Allocator, resume_file: []const u8, url: []const u8, file_path: []const u8) !ResumeInfo {
        const file = try std.Io.Dir.cwd().openFile(io, resume_file, .{});
        defer file.close(io);

        var info = try ResumeInfo.init(allocator, url, file_path);
        errdefer info.deinit();

        var buf: [1024]u8 = undefined;
        const bytes_read = try (read_bytes: {
            var raw_reader = file.readerStreaming(io, &.{});
            break :read_bytes raw_reader.interface.readSliceShort(&buf);
        });
        const content = buf[0..bytes_read];

        var lines = std.mem.splitScalar(u8, content, '\n');
        if (lines.next()) |line| {
            info.bytes_downloaded = try std.fmt.parseInt(usize, std.mem.trim(u8, line, " \r\n"), 10);
        }

        return info;
    }
};
```

## Discussion

This recipe demonstrates comprehensive file transfer capabilities in Zig. Key concepts include:

### Progress Tracking

The `ProgressCallback` type allows monitoring transfer progress. Callbacks receive:
- `bytes_transferred`: Current progress
- `total_bytes`: Optional total size (may be unknown for streaming)

Progress tracking is optional and can be enabled per-transfer by setting the callback in options.

### Download Strategies

Three download approaches are supported:

1. **Memory Download**: Entire file loaded into memory (`downloadToMemory`)
2. **Direct to File**: Streaming download to disk (`downloadToFile`)
3. **Chunked Transfer**: Download in chunks with progress updates (`downloadChunked`)

Choose based on file size and memory constraints. Large files should use chunked or direct-to-file downloads.

### Multipart Form Encoding

The multipart/form-data encoding (RFC 2388) allows uploading files with metadata:

- **Boundary**: Unique separator between form parts
- **Text Fields**: Regular form fields with name/value pairs
- **File Fields**: Files with name, filename, content-type, and data

The `build()` method generates the properly formatted multipart body with boundary markers, content-disposition headers, and data sections.

### Memory Safety

Critical memory safety patterns used throughout:

**Error Cleanup with errdefer**:
```zig
pub fn addField(self: *MultipartForm, name: []const u8, value: []const u8) !void {
    const owned_name = try self.allocator.dupe(u8, name);
    errdefer self.allocator.free(owned_name);
    const owned_value = try self.allocator.dupe(u8, value);
    errdefer self.allocator.free(owned_value); // Prevents leak if put() fails
    try self.fields.put(owned_name, owned_value);
}
```

**Chained Error Cleanup**:
```zig
pub fn addFile(...) !void {
    const owned_name = try self.allocator.dupe(u8, name);
    errdefer self.allocator.free(owned_name);

    const owned_filename = try self.allocator.dupe(u8, filename);
    errdefer self.allocator.free(owned_filename);

    const owned_content_type = try self.allocator.dupe(u8, content_type);
    errdefer self.allocator.free(owned_content_type);

    const owned_data = try self.allocator.dupe(u8, data);
    errdefer self.allocator.free(owned_data);

    // All allocations protected - if append fails, all are freed
    try self.files.append(self.allocator, file);
}
```

This pattern ensures that if any allocation fails, all previous allocations are properly cleaned up.

### Resumable Downloads

The `ResumeInfo` struct enables resuming interrupted downloads by:
1. Tracking download progress (bytes downloaded, total bytes)
2. Persisting state to a resume file
3. Loading state when resuming

This is useful for large files over unreliable connections. In a real implementation, you would:
- Use HTTP Range requests (`Range: bytes=12345-`)
- Verify file integrity with checksums
- Handle server resume support detection

### Real Implementation Considerations

This recipe uses simulated transfers for testing. A production implementation would:

**Use std.http.Client**: Stream the response into a file writer. This helper performs a complete GET and flushes the file before returning:

```zig
pub fn downloadHttp(io: std.Io, allocator: std.mem.Allocator, url: []const u8, destination: []const u8) !void {
    var client: std.http.Client = .{ .allocator = allocator, .io = io };
    defer client.deinit();
    const file = try std.Io.Dir.cwd().createFile(io, destination, .{});
    defer file.close(io);
    var buffer: [8192]u8 = undefined;
    var output = file.writer(io, &buffer);
    const result = try client.fetch(.{
        .location = .{ .url = url },
        .response_writer = &output.interface,
    });
    if (result.status != .ok) return error.UnexpectedHttpStatus;
    try output.interface.flush();
}
```

This minimal helper truncates the destination and can leave partial output after an error. A production downloader should write to a temporary file, enforce a size limit, verify the result, and rename it into place after success. Use the lower-level `request`/`receiveHead` API when you must inspect response headers before streaming the body.

**Handle HTTP headers**:
- `Content-Length` for total size
- `Content-Range` for resume support
- `Content-Type` for file type detection

**Error handling and retries**:
- Network timeouts
- Connection failures
- Partial writes
- Disk space errors

**Security considerations**:
- Validate file paths (prevent directory traversal)
- Limit file sizes
- Sanitize filenames
- Verify content types
- Use HTTPS for sensitive transfers

### Zig 0.17.1 ArrayList API

This code uses the unmanaged ArrayList pattern in Zig 0.17.1:

```zig
var buffer = std.ArrayList(u8).empty;
defer buffer.deinit(allocator);

try buffer.appendSlice(allocator, data);
return buffer.toOwnedSlice(allocator);
```

The allocator is passed to each method rather than stored in the ArrayList.

### Advanced: Secure Boundary Generation

**Security Issue:** The multipart form boundary must be generated securely to prevent boundary collision attacks.

#### Why Boundary Security Matters

Consider this attack scenario:

1. Attacker uploads a malicious file containing: `----Boundary1234567890`
2. If the boundary is predictable (timestamp-based), attacker can guess it
3. File content matches the boundary, breaking multipart parsing
4. Server misinterprets file data as form fields
5. Can lead to injection attacks or data corruption

**Example Attack:**
```
// Malicious file content:
----Boundary1234567890
Content-Disposition: form-data; name="admin"

true
----Boundary1234567890--
```

If the boundary is predictable, this content can inject fake form fields.

#### Vulnerable Implementation (DO NOT USE)

```zig
// INSECURE: Timestamp is predictable
const timestamp = std.Io.Clock.real.now(io).toSeconds();
const boundary = try std.fmt.bufPrint(&boundary_buf, "----Boundary{d}", .{timestamp});

// Attacker can:
// 1. Know approximate server time
// 2. Include boundary string in file content
// 3. Break multipart parsing
```

Timestamps are predictable because:
- Server time can be inferred from HTTP Date headers
- Upload happens at known time (attacker controls timing)
- Only ~1 million possible values per day (1 second resolution)
- Easy to brute force all possibilities in file content

#### Secure Implementation (CORRECT)

The updated implementation uses cryptographically random boundaries:

```zig
pub fn makeBoundary(io: std.Io, allocator: std.mem.Allocator) ![]u8 {
    // Generate cryptographically secure boundary
    var random_bytes: [16]u8 = undefined;
    try io.randomSecure(&random_bytes);

    const hex = std.fmt.bytesToHex(random_bytes, .lower);
    return std.fmt.allocPrint(allocator, "----Boundary{s}", .{hex});
}
```

**Security Benefits:**
1. **128 bits of entropy** - 2^128 possible boundaries (~3.4 × 10^38)
2. **Unpredictable** - Attacker cannot guess boundary value
3. **Unique per upload** - New random boundary for each form
4. **Collision resistant** - Astronomically unlikely to match file content

**Why 16 bytes?**
- 128 bits of randomness exceeds security requirements
- 32 hex characters fit comfortably in boundary
- Same strength as AES-128 encryption
- Industry standard (comparable to UUIDs)

#### Comparison: Timestamp vs Cryptographic Random

| Aspect | Timestamp | Crypto Random |
|--------|-----------|---------------|
| Entropy | ~20 bits | 128 bits |
| Possible values | ~1 million/day | 2^128 |
| Predictable | Yes | No |
| Collision risk | High | Negligible |
| Attack difficulty | Trivial | Impossible |

#### When Boundaries Matter

Secure boundaries are critical when:
- Accepting file uploads from untrusted users
- Processing user-generated content
- Implementing public APIs
- Handling sensitive data

For internal tools with trusted users, timestamp boundaries may be acceptable, but crypto random has negligible overhead and is always safer.

#### Boundary Validation

Production systems should also validate boundaries don't appear in content:

```zig
pub fn validateBoundary(self: *const MultipartForm) !void {
    // Check boundary doesn't appear in any file data
    for (self.files.items) |file| {
        if (std.mem.indexOf(u8, file.data, self.boundary)) |_| {
            return error.BoundaryCollision;
        }
    }
}
```

However, with 128-bit random boundaries, collision probability is:
- 1 in 2^128 for random data
- Effectively impossible in practice
- More likely to win lottery 20 times consecutively

#### Industry Standards

Major platforms use similar approaches:
- **Browsers**: Generate random multipart boundaries (16+ bytes)
- **Python requests**: UUID4-based boundaries (128-bit random)
- **Node.js multer**: Crypto random boundaries
- **PHP**: Unique random identifiers

Our implementation follows these best practices while demonstrating the security rationale for educational purposes.

## See Also

- [Recipe 11.1: Making HTTP requests](01-http-requests.md)
- [Recipe 11.4: Building a simple HTTP server](04-http-server.md)
- [Recipe 11.6: Working with REST APIs](06-rest-apis.md)

Full compilable example: [`code/04-specialized/11-network-web/recipe_11_9.zig`](../../../code/04-specialized/11-network-web/recipe_11_9.zig)
