#!/usr/bin/env bash

# Entry point for the src/util/ module. `source` lines and comments only,
# for the reason recorded in adrs/adr-011-source-layout-and-build-pipeline.md.
#
# Computation: strings, arithmetic, time and similar names. clock.sh and suggest.sh start
# programs through src/system/. suggest.sh also asks src/console/ and src/helper/, which
# load later, so call it only after everything is loaded.
source "$BASHUNIT_ROOT_DIR/src/util/str.sh"
source "$BASHUNIT_ROOT_DIR/src/util/math.sh"
source "$BASHUNIT_ROOT_DIR/src/util/clock.sh"
source "$BASHUNIT_ROOT_DIR/src/util/suggest.sh"
