#!/bin/sh
# The one command that must pass before any change is done: lint, build without warnings, test.
set -eu
cd "$(dirname "$0")/.."
swift format lint --strict --recursive Package.swift Sources Tests
swift build -Xswiftc -warnings-as-errors
swift test -Xswiftc -warnings-as-errors
