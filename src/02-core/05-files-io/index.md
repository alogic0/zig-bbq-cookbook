# Chapter 5: Files and I/O

Master file operations and I/O in Zig with explicit error handling.

## Topics

- [Reading and writing text](01-reading-writing-text.md) (buffered readers/writers)
- [Printing to files](02-printing-to-file.md)
- [Custom separators and line endings](03-print-custom-separator.md)
- [Binary data I/O](04-binary-data.md) (`reader.readInt`)
- [File creation flags](05-exclusive-file-creation.md) (`O_EXCL`)
- [String-based I/O](06-string-io-operations.md) (`std.Io.Reader.fixed` and `std.Io.Writer.fixed`)
- [Compressed datafiles](07-compressed-data.md) (`std.compress`)
- [Fixed-sized records](08-fixed-sized-records.md)
- [Mutable buffer operations](09-mutable-buffer-reads.md)
- [Memory mapping](10-memory-mapped-files.md) (`std.os.mmap`)
- [Path manipulation](11-pathname-manipulation.md) (`std.Io.Dir.path`)
- [File existence testing](12-file-existence.md)
- [Directory listings](13-directory-listing.md) (`std.Io.Dir`)
- [Filename encoding](14-bypassing-encoding.md)
- File descriptor wrapping
- Temporary files and directories
- [Serial port communication](18-communicating-serial.md)
- [Object serialization](19-serializing-objects.md)
