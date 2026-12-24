#!/bin/bash
# What SceneKit says about the last few seconds: a shader that will not compile
# draws nothing and says so only here.
DEVICE="${DEVICE:-iPhone 17 Pro}"
xcrun simctl spawn "$DEVICE" log show --last "${1:-20}s" --style compact \
  --predicate 'process == "Farshore" AND (subsystem == "com.apple.scenekit" OR subsystem == "FarshoreKit")' 2>/dev/null \
  | grep -v "C3DBaseTypeFromMetalString\|^Timestamp" | grep -E "Error|error|Warning|FarshoreKit" | cut -c1-600 | sort -u -k5 | head -40
