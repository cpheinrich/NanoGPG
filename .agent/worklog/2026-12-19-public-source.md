---
date: 2026-12-19
roadmap: SG-26-12-19-19.05.19
tags: [engineering, devops]
---

# Nano GPG public source

The app and its build inputs are exported as a clean snapshot. The release compares file
paths, Git object IDs and executable modes between the reviewed app source and signing
checkout. The public preflight verifies the reviewed merge without signing secrets.
The signed app supports Apple silicon and Intel with macOS 15 or later.

## Test plan

Check the staged source for personal data, validate all workflows, build from a clean
checkout and run the Swift migration tests, release guards and runtime verifier tests.
CI exercises GnuPG in disposable keyrings. Verify a successful public preflight and
compare the source trees before distribution.

## Independent review

Independent review cleared the source export without findings. All 33 signing inputs match by path, blob and mode. The reviewer checked the public history, icon metadata, source scan and read-only preflight. CI passed 12 Swift tests, four runtime checks, release guards, bundled key round trips and PM checks. Packaging and distribution checks follow merge.

```morpheus-review
{
  "version": 2,
  "base": "596c4b9e1fa85c38cdafcee3ba746f0275096559",
  "reviewed": "0ce9a0300083e25835538fe77693c2879f7509c9",
  "covered": "0ce9a0300083e25835538fe77693c2879f7509c9",
  "authorSession": "01a29041-ba5e-7f11-acfd-c85840997e51",
  "reviewerSession": "/root/review_public",
  "risk": "high",
  "elapsedMinutes": 1.0166666666666666,
  "timing": {
    "source": "clock",
    "durationMs": 61000,
    "evidence": "Reviewer clock readings around the independent review, 1797735997 to 1797736058 seconds since epoch."
  },
  "outcome": "complete",
  "summary": "Independent review cleared the source export without findings. All 33 signing inputs match by path, blob and mode. The reviewer checked the public history, icon metadata, source scan and read-only preflight. CI passed 12 Swift tests, four runtime checks, release guards, bundled key round trips and PM checks. Packaging and distribution checks follow merge.",
  "contextRead": [
    "AGENTS.md",
    "README.md",
    ".agent/decisions.md",
    ".agent/learned.md",
    "hq/product/roadmap/SG-26-12-19-19.05.19-public-source.md",
    ".agent/worklog/2026-12-19-public-source.md",
    "docs/direct-distribution.md"
  ],
  "findings": []
}
```
