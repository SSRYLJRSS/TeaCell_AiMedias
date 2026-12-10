# Local gateway TLS fixture

The loopback HTTPS fixture identity is generated at test runtime by
`test/helpers/gateway-fixture.mjs` with `node:crypto`; no private key or
certificate is stored in this directory. Each TLS fixture run creates a
throwaway RSA 2048 self-signed certificate for `127.0.0.1` (IP subject
alternative name) in its temporary directory, uses it for the local HTTPS
server, and injects it as the Rust trust root only when the test starts that
server.

Tests without that explicit trust must fail before an HTTP request reaches the
fixture. Never reuse a generated identity for a provider, service, or any
non-loopback endpoint.
