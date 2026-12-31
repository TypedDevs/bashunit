#!/usr/bin/env bash

# Entry point for the src/cli/ module. `source` lines and comments only,
# for the reason recorded in adrs/adr-011-source-layout-and-build-pipeline.md.
#
# The `bashunit <subcommand>` implementations. The parsers in src/main/ call them.
# The benchmarks are not here, because the runner uses them as well (src/benchmark/).
source "$BASHUNIT_ROOT_DIR/src/cli/upgrade.sh"
source "$BASHUNIT_ROOT_DIR/src/cli/watch.sh"
source "$BASHUNIT_ROOT_DIR/src/cli/doc.sh"
source "$BASHUNIT_ROOT_DIR/src/cli/init.sh"
