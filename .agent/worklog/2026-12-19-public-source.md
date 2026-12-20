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
