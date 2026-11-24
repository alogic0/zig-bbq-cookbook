const std = @import("std");
const testing = std.testing;

// ANCHOR: wait_group
// A Group owns its tasks. await joins them; cancel also joins on an error path.
fn worker(io: std.Io, completed: *std.atomic.Value(usize)) std.Io.Cancelable!void {
    try io.sleep(.fromMilliseconds(1), .awake);
    _ = completed.fetchAdd(1, .monotonic);
}

test "wait group basic usage" {
    const io = testing.io;
    var completed = std.atomic.Value(usize).init(0);
    var group: std.Io.Group = .init;
    defer group.cancel(io);
    for (0..3) |_| try group.concurrent(io, worker, .{ io, &completed });
    try group.await(io);
    try testing.expectEqual(3, completed.load(.monotonic));
}
// ANCHOR_END: wait_group

// ANCHOR: parallel_tasks
fn parallelTask(id: usize, results: []i32) void {
    var sum: i32 = 0;
    for (0..100) |i| sum += @intCast(i);
    // Each task writes to its own element. The array outlives the group.
    results[id] = sum;
}

test "wait for parallel tasks" {
    const io = testing.io;
    var results: [5]i32 = undefined;
    var group: std.Io.Group = .init;
    defer group.cancel(io);
    for (0..results.len) |i| try group.concurrent(io, parallelTask, .{ i, &results });
    try group.await(io);
    for (results) |result| try testing.expectEqual(4950, result);
}
// ANCHOR_END: parallel_tasks

// ANCHOR: dynamic_spawning
fn dynamicWorker(counter: *std.atomic.Value(i32)) void {
    _ = counter.fetchAdd(1, .monotonic);
}

test "dynamic task spawning" {
    const io = testing.io;
    var counter = std.atomic.Value(i32).init(0);
    var group: std.Io.Group = .init;
    defer group.cancel(io);
    // Submit tasks while discovering work, then await after submission ends.
    for (0..10) |_| try group.concurrent(io, dynamicWorker, .{&counter});
    try group.await(io);
    try testing.expectEqual(10, counter.load(.monotonic));
}
// ANCHOR_END: dynamic_spawning

// ANCHOR: nested_wait_groups
fn outerWorker(io: std.Io, counter: *std.atomic.Value(i32)) std.Io.Cancelable!void {
    var inner: std.Io.Group = .init;
    defer inner.cancel(io);
    // These independent CPU tasks do not require concurrent progress.
    // async permits the I/O implementation to execute them during await.
    for (0..3) |_| inner.async(io, dynamicWorker, .{counter});
    try inner.await(io);
}

test "nested wait groups" {
    const io = testing.io;
    var counter = std.atomic.Value(i32).init(0);
    var outer: std.Io.Group = .init;
    defer outer.cancel(io);
    for (0..2) |_| try outer.concurrent(io, outerWorker, .{ io, &counter });
    try outer.await(io);
    try testing.expectEqual(6, counter.load(.monotonic));
}
// ANCHOR_END: nested_wait_groups
