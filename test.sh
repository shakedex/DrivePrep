#!/bin/zsh
# Runs the unit tests. No test reaches a device: disks are faked, files go to a temporary folder.
set -e
cd "${0:A:h}"
swift test
