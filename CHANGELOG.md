# Changelog

## Unreleased

- Fixed the iOS and macOS build: QuickJS-ng's `VERSION` file is now `VERSION.txt`, because on case-insensitive file systems it was picked up as the C++ `<version>` header.

## 1.0.0

- First release: JavaScript scripts with QuickJS-ng on every native target, calls in both directions, live Haxe objects, `require`, timers, `async`/`await`, time and memory limits, syntax checks, reload and script broadcast.
