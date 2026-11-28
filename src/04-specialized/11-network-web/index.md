# Chapter 11: Network and Web Programming

Build HTTP clients with Zig 0.17.0's `std.http.Client` and learn application-level networking patterns.

## Topics

- [Native HTTP GET and POST requests with explicit `std.Io`](01-http-requests.md)
- [JSON APIs](02-json-apis.md) and [XML parsing](05-xml-parsing.md)
- [WebSocket framing](03-websocket-communication.md) and [HTTP server models](04-http-server.md)
- [REST requests](06-rest-apis.md) and [cookies and sessions](07-cookies-sessions.md)
- [TLS concepts and HTTPS transport](08-tls-connections.md)
- [File transfers](09-file-transfers.md) and [rate limiting](10-rate-limiting.md)
- [GraphQL queries](11-graphql-client.md) and [OAuth2 flows](12-oauth2-authentication.md)

The native HTTP helper is tested against a local server. Several higher-level recipes use simulated services to teach request construction and policy; their limitations are described on each page. For real socket servers and file transfers, see [Chapter 20](../../05-zig-paradigms/20-high-perf-networking/index.md).
