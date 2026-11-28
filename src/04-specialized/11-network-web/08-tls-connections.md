# Making an HTTPS Request

Use `std.http.Client` with an HTTPS URL. The client establishes the connection and verifies the server certificate for the requested host using its default trust configuration.

## Integration with std.http.Client

```zig
{{#include ../../../code/04-specialized/11-network-web/https_get.zig:request}}
```

Choose **Copy full source**, save it as [`https_get.zig`](../../../code/04-specialized/11-network-web/https_get.zig), and run it with network access.

```bash
zig run https_get.zig
```

On an HTTP 200 response, the program writes the body to standard output. The full example uses a 16 KiB fixed buffer for this small page. A larger body will exhaust the writer and cause the fetch to fail. For a download, supply a file writer and flush it after the request. A failed connection or certificate check propagates through `try`. An HTTP error response, such as 404, reaches the separate status check.

## Walk through a handshake in a test

The following example comes from a different file. It models state transitions in memory. Each call to `handshake` advances an enum. The model creates its own certificate data and never opens a socket, exchanges keys, or verifies a peer. Use it to explore Zig enums and tests. The HTTP client above performs the real TLS handshake.

```zig
{{#include ../../../code/04-specialized/11-network-web/recipe_11_8.zig:test_tls_handshake}}
```

After the first call the test expects `.server_hello`. After the last it expects `.established`. Breaking a transition makes the corresponding assertion fail. Choose **Copy full source** on this excerpt, save it as [`handshake_model.zig`](../../../code/04-specialized/11-network-web/recipe_11_8.zig), and run the tests locally.

```bash
zig test handshake_model.zig
```

The full test file also exercises certificate date comparisons, allocator cleanup, and selection from a list of cipher suites. Its `TlsConfig` belongs to the model. The HTTPS example uses the standard client's own configuration.

See [Making HTTP requests](01-http-requests.md#native-http-requests) for a request you can test against a local HTTP server.
