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

## Independent review

Independent review cleared the public export with no findings. All 34 inputs match the signing source by path, mode and blob. The reviewer verified the runtime and deployment targets, seven bottles and source checksums, nine patch checksums and seven notice sets. Six verifier tests and sensitive-file checks passed. Signing and isolated installation remain release gates.

```morpheus-review
{
  "version": 2,
  "base": "5c39482e87b0df44c9ba6d524d2a97d7aaab3fa1",
  "reviewed": "4a63affd6adaa7622316ae994bb63cdf96b58b77",
  "covered": "4a63affd6adaa7622316ae994bb63cdf96b58b77",
  "authorSession": "01a29041-ba5e-7f11-acfd-c85840997e51",
  "reviewerSession": "/root/armsrcreview",
  "risk": "high",
  "elapsedMinutes": 0.8833333333333333,
  "timing": {
    "source": "clock",
    "durationMs": 53000,
    "evidence": "Reviewer clock readings around the independent review, 1797745095 to 1797745148 seconds since epoch."
  },
  "outcome": "complete",
  "summary": "Independent review cleared the public export with no findings. All 34 inputs match the signing source by path, mode and blob. The reviewer verified the runtime and deployment targets, seven bottles and source checksums, nine patch checksums and seven notice sets. Six verifier tests and sensitive-file checks passed. Signing and isolated installation remain release gates.",
  "contextRead": [
    "AGENTS.md",
    "README.md",
    ".agent/decisions.md",
    ".agent/learned.md",
    "docs/direct-distribution.md",
    ".agent/worklog/2026-12-19-public-source.md",
    ".agent/worklog/2026-12-19-apple-silicon.md",
    "hq/product/roadmap/SG-26-12-19-19.05.19-public-source.md",
    "hq/product/roadmap/SG-26-12-19-21.31.03-apple-silicon.md"
  ],
  "findings": []
}
```
