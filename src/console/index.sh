#!/usr/bin/env bash

# Entry point for the src/console/ module. `source` lines and comments only,
# for the reason recorded in adrs/adr-011-source-layout-and-build-pipeline.md.
#
# colors.sh first: it defines the _BASHUNIT_COLOR_* palette everything else
# renders with. test_line, deferred and summary build on line, duration and diff.
source "$BASHUNIT_ROOT_DIR/src/console/colors.sh"
source "$BASHUNIT_ROOT_DIR/src/console/header.sh"
source "$BASHUNIT_ROOT_DIR/src/console/line.sh"
source "$BASHUNIT_ROOT_DIR/src/console/duration.sh"
source "$BASHUNIT_ROOT_DIR/src/console/diff.sh"
source "$BASHUNIT_ROOT_DIR/src/console/test_line.sh"
source "$BASHUNIT_ROOT_DIR/src/console/deferred.sh"
source "$BASHUNIT_ROOT_DIR/src/console/summary.sh"
