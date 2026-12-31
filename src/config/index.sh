#!/usr/bin/env bash

# Entry point for the src/config/ module. `source` lines and comments only,
# for the reason recorded in adrs/adr-011-source-layout-and-build-pipeline.md.
#
# Run-scoped configuration and the state that a run keeps for the next one.
#
# env.sh and scratch.sh execute at source time: env.sh loads .bashunitrc and .env,
# scratch.sh creates the scratch folders and calls readers of settings.sh. So these
# three keep their order, and the module loads ahead of console/, which builds its
# palette from these values.
#
# src/config/parallel.sh answers "is this run parallel". src/runner/parallel.sh waits
# for job slots.
source "$BASHUNIT_ROOT_DIR/src/config/parallel.sh"
source "$BASHUNIT_ROOT_DIR/src/config/env.sh"
source "$BASHUNIT_ROOT_DIR/src/config/settings.sh"
source "$BASHUNIT_ROOT_DIR/src/config/scratch.sh"
source "$BASHUNIT_ROOT_DIR/src/config/rerun.sh"
source "$BASHUNIT_ROOT_DIR/src/config/suites.sh"
