---
date: 2026-12-19
roadmap: SG-26-12-19-21.31.03
tags: [engineering, devops]
---

# Apple silicon distribution

Only Macs with Apple silicon and macOS 15 or later are supported. The package
uses checksum-pinned Homebrew arm64_sequoia bottles. The newer development host
otherwise produces helpers with a macOS 26 deployment target. Verify all non-system
libraries and match source versions and licenses before signing.

Built the arm64 app and assembled the pinned runtime. Protected and unprotected
key round trips passed. Six runtime and digest tests, six migration and executable
selection tests, three export tests and the release guards passed. Verified the
app and seven matching component inventories. Final signing, an isolated upgrade,
a fresh installation and anonymous downloads remain publication gates.
