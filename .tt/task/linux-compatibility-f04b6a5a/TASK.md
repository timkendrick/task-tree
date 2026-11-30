---
title: "Linux compatibility"
status: IN-PROGRESS
created: 2026-11-30T14:29:05Z
updated: 2026-11-30T15:57:02Z
context: context/implementation-summary-5a7b55cd
---
The current code base has only been tested on macOS so far.

Various commands fail when run on Linux due to portability differences (e.g. `mktemp` requiring X values in the template).

Analyze the code base and determine where we need to add cross-platform compatibility fixes.

These should be abstracted into a separate module such that the application code doesn't know or care which platform it's running on
