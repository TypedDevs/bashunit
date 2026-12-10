#!/usr/bin/env bash

# Entry point for the src/config/ module. `source` lines and comments only,
# for the reason recorded in adrs/adr-011-source-layout-and-build-pipeline.md.
#
# Run-scoped configuration and the state a run persists: every BASHUNIT_* default
# (env), the readers over them (settings), the scratch dirs (scratch), whether this run is parallel and its stop flag
# (parallel), and the last-failed cache the next run reads (rerun). They cluster
# for real -- env reads rerun's setting, parallel reads env's.
#
# env.sh and scratch.sh execute at source time: env.sh loads .bashunitrc and .env,
# scratch.sh creates the scratch dirs. scratch.sh calls settings.sh readers at
# file scope, so env.sh, settings.sh and scratch.sh keep this order. The module
# must stay where parallel.sh and env.sh sat, ahead of console/, whose palette is
# built at file scope from these values.
#
# Note src/config/parallel.sh is a different concern from src/runner/parallel.sh:
# this one answers "is this run parallel", that one waits on job slots.
source "$BASHUNIT_ROOT_DIR/src/config/parallel.sh"
source "$BASHUNIT_ROOT_DIR/src/config/env.sh"
source "$BASHUNIT_ROOT_DIR/src/config/settings.sh"
source "$BASHUNIT_ROOT_DIR/src/config/scratch.sh"
source "$BASHUNIT_ROOT_DIR/src/config/rerun.sh"
source "$BASHUNIT_ROOT_DIR/src/config/suites.sh"
