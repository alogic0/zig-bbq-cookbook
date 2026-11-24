#!/bin/sh
set -eu

book_root=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
cd "$book_root"
book_command=${1:-book}
if [ "$#" -gt 0 ]; then shift; fi
case "$book_command" in
    book|test-book|serve|check|check-tools|check-browser) book_zig_version=0.17.0 ;;
    test) book_zig_version=0.15.2 ;;
    *) echo "Usage: ./build.sh [book|test-book|test|serve|check|check-tools|check-browser] [options]" >&2; exit 2 ;;
esac
book_zig_exe=${ZIG_EXE:-"$HOME/.zig/$book_zig_version/files/zig"}
if [ ! -x "$book_zig_exe" ] && [ -z "${ZIG_EXE:-}" ]; then
    book_zig_exe=$(command -v zig || true)
fi
if [ ! -x "$book_zig_exe" ]; then
    echo "Zig $book_zig_version is required. Install it or set ZIG_EXE to its executable." >&2
    exit 1
fi
book_actual_version=$("$book_zig_exe" version)
if [ "$book_actual_version" != "$book_zig_version" ]; then
    echo "Zig $book_zig_version is required for $book_command; found $book_actual_version. Set ZIG_EXE to the required compiler." >&2
    exit 1
fi
case "$book_command" in
    book) exec "$book_zig_exe" build --build-file tools/book/build.zig book "-Dbook-root=$book_root" "$@" ;;
    test-book) exec "$book_zig_exe" build --build-file tools/book/build.zig test "$@" ;;
    test) exec "$book_zig_exe" build test "$@" ;;
    *)
        "$book_zig_exe" build --build-file tools/book/build.zig
        exec "$book_root/tools/book/zig-out/bin/zig-bbq-book" "$book_command" "$book_root" "$@"
        ;;
esac
