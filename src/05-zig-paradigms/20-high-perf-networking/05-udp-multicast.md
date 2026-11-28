# Recipe 20.5: UDP Multicast on Linux

## Problem

You want to send a datagram to an IPv4 multicast group and receive it on a selected local interface.

## Solution

Use `std.Io.net.Socket` for UDP operations and Linux's libc socket options for multicast membership and interface selection. This recipe requires Linux and links libc.

### Sending

The sender validates that the destination is in the IPv4 multicast range, binds a UDP socket, and sends through `std.Io`:

```zig
{{#include ../../../code/05-zig-paradigms/20-high-perf-networking/recipe_20_5.zig:multicast_sender}}
```

Call `setInterface` with the local interface's IPv4 address when routing must be explicit. Close the socket with `deinit(io)` after the last send.

### Joining and Receiving

The receiver binds to the requested port, then joins the group using `IP_ADD_MEMBERSHIP` before waiting for packets:

```zig
{{#include ../../../code/05-zig-paradigms/20-high-perf-networking/recipe_20_5.zig:multicast_receiver}}
```

The `interface` argument selects the receiving interface. Port zero is useful for tests; read the actual bound address from the receiver's socket. `receive` takes a `std.Io.Timeout`, rejects truncated datagrams, and returns a slice borrowed from the caller's buffer.

### TTL and Local Loopback

```zig
{{#include ../../../code/05-zig-paradigms/20-high-perf-networking/recipe_20_5.zig:multicast_config}}
```

TTL limits routing hops. Multicast loopback controls whether local receivers can receive the sender's traffic. These settings do not provide reliable delivery, ordering, acknowledgments, or authentication.

## Discussion

Membership is associated with a socket and interface. Binding a UDP port alone does not join a multicast group. The native socket API supplies send/receive operations, while `setsockopt` supplies the Linux-specific multicast controls used here.

The integration test joins `239.255.0.1` on `127.0.0.1`, selects loopback for the sender, sends a packet, and receives it with a deadline. It uses an automatically assigned port and does not send traffic onto an external interface. A host that disables multicast may require a different test environment.

For deployment, select an appropriate administratively scoped group and interface, and check the network's routing policy. Other operating systems require reviewing their socket-option types and behavior before porting this code.

## See Also

- [Recipe 20.1: Concurrent TCP Servers with `std.Io`](01-nonblocking-tcp-servers.md)
- [Recipe 20.3: Parsing Raw Network Packets](03-parsing-raw-packets.md)

Full compilable example: [`code/05-zig-paradigms/20-high-perf-networking/recipe_20_5.zig`](../../../code/05-zig-paradigms/20-high-perf-networking/recipe_20_5.zig)
