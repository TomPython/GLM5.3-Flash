# Security Policy

This repository contains launch scripts and documentation, not a hardened public inference
gateway. Both solution A and solution B bind to `127.0.0.1` by default for that reason.

Do not report leaked credentials in a public issue. Revoke them first, remove them from Git
history, and contact the repository owner through a private GitHub channel.

Model serving on an untrusted network requires authentication, TLS termination, request-size
limits, rate limiting, and operating-system isolation. Those controls are outside the validated
scope of this guide.
