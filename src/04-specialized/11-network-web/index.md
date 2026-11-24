# Chapter 11: Network and Web Programming

Build HTTP clients with Zig 0.17.0's `std.http.Client` and learn application-level networking patterns.

## Topics

- Native HTTP GET and POST requests with explicit `std.Io`
- JSON APIs and XML parsing
- WebSocket framing and HTTP server models
- REST requests, cookies, and sessions
- TLS concepts and HTTPS transport
- File transfers and rate limiting
- GraphQL queries and OAuth2 flows

The native HTTP helper is tested against a local server. Several higher-level recipes use simulated services to teach request construction and policy; their limitations are described on each page. For real socket servers and file transfers, see [Chapter 20](../../05-zig-paradigms/20-high-perf-networking/index.md).
