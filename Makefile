# From PATH, because NixOS and `nix-shell --pure` have no /bin/bash.
SHELL := $(shell command -v bash 2>/dev/null || echo /bin/bash)

-include .env

# `command -v`, because `nix-shell --pure` has no `which`.
STATIC_ANALYSIS_CHECKER := $(shell command -v shellcheck 2> /dev/null)
LINTER_CHECKER := $(shell command -v editorconfig-checker 2> /dev/null)
GIT_DIR = $(shell git rev-parse --git-dir 2> /dev/null)

help:
	@echo ""
	@echo "Usage: make [command]"
	@echo ""
	@echo "Commands:"
	@echo "  test                     Run the tests sequentially"
	@echo "  test/parallel            Run the tests in parallel (much faster)"
	@echo "  test/list                List all tests under the tests directory"
	@echo "  test/watch               Automatically run tests every second"
	@echo "  docker/alpine            Run into a Docker Linux/Alpine:latest image"
	@echo "  pre_commit/install       Install the pre-commit hook"
	@echo "  pre_commit/run           Function that will be called when the pre-commit hook runs"
	@echo "  test/strict              Run the suite the way CI's strict job does"
	@echo "  sa                       Run shellcheck static analysis tool"
	@echo "  lint                     Run editorconfig linter tool"
	@echo "  docs/install             Install docs npm dependencies (in docs/)"
	@echo "  docs/dev                 Start the VitePress dev server"
	@echo "  docs/build               Build the documentation site"
	@echo "  docs/preview             Preview the built documentation"

SRC_SCRIPTS_DIR=src
TEST_SCRIPTS_DIR=tests
PRE_COMMIT_SCRIPTS_FILE=./bin/pre-commit

# In all folders, because tests/unit/ has the folders of src/. The files in fixtures/ are no
# tests, although some of their names end like one. `make test` and `make test/list` both use
# this, and tests/unit/project/collection_test.sh checks it.
TEST_SCRIPTS_FIND = find $(TEST_SCRIPTS_DIR) -name '*[tT]est.sh' -not -path '*/fixtures/*'
TEST_SCRIPTS = $(shell $(TEST_SCRIPTS_FIND) | sort)

# Runs `find` again, because the list is too long for a command line in Git Bash.
test/list:
	@echo "Test scripts found:"
	@$(TEST_SCRIPTS_FIND) | sort

test: $(TEST_SCRIPTS)
	@bash ./bashunit $(TEST_SCRIPTS)

test/watch: $(TEST_SCRIPTS)
	@bash ./bashunit $(TEST_SCRIPTS)
	@fswatch -m poll_monitor -or $(SRC_SCRIPTS_DIR) $(TEST_SCRIPTS_DIR) .env Makefile | xargs -n1 bash ./bashunit $(TEST_SCRIPTS)

docker/alpine:
	@docker run --rm -it -v "$(shell pwd)":/project -w /project alpine:latest \
		sh -c  "apk add bash make shellcheck git && bash"

docker/ubuntu:
	@docker run --rm -it -v "$(shell pwd)":/project -w /project ubuntu:latest \
		sh -c "apt update && apt install -y bash make shellcheck git && bash"

pre_commit/install:
	@echo "Installing pre-commit hook"
	cp $(PRE_COMMIT_SCRIPTS_FILE) $(GIT_DIR)/hooks/

pre_commit/run:
	@$(MAKE) -j3 test/parallel sa lint

# The options are in .bashunitrc, and the files here, because a suite cannot leave out fixtures/.
test/parallel: $(TEST_SCRIPTS)
	@bash ./bashunit --suite parallel $(TEST_SCRIPTS)

# As the strict job of CI.
test/strict: $(TEST_SCRIPTS)
	@bash ./bashunit --suite strict $(TEST_SCRIPTS)

# With xargs, because `find -exec {} \;` loses the exit code. One file per call, as in CI:
# shellcheck 0.11.0 can crash with several files and -x. The -e options are those of the CI job.
#
# The files come from git, because `find` also looks into .claude/worktrees/ and does not find
# scripts without an ending. --others adds new files that nobody has staged yet.
sa:
ifndef STATIC_ANALYSIS_CHECKER
	@printf "\e[1m\e[31m%s\e[0m\n" "Shellcheck not installed: Static analysis not performed!" && exit 1
else
	@{ if git rev-parse --is-inside-work-tree >/dev/null 2>&1; then \
		git ls-files -z --cached --others --exclude-standard \
			"*.sh" "*.bash" bashunit bin/pre-commit \
			':(exclude)tests/acceptance/fixtures/test_bashunit_when_syntax_error.bash'; \
	else \
		find . \( -name "*.sh" -o -name "*.bash" \) \
			-not -path "./tests/acceptance/fixtures/test_bashunit_when_syntax_error.bash" \
			-not -path "./local/*" -not -path "./.claude/worktrees/*" -print0; \
	fi; } \
		| xargs -0 -n 1 -P 4 shellcheck -xC -e SC1091 -e SC2155 -e SC2016 \
		&& printf "\e[1m\e[32m%s\e[0m\n" "ShellCheck: OK!"
endif

lint:
ifndef LINTER_CHECKER
	@printf "\e[1m\e[31m%s\e[0m\n" "Editorconfig not installed: Lint not performed!" && exit 1
else
	@editorconfig-checker && printf "\e[1m\e[32m%s\e[0m\n" "editorconfig-check: OK!"
endif

docs/install:
	@cd docs && npm ci

docs/dev:
	@cd docs && npm run dev

docs/build:
	@cd docs && npm run build

docs/preview:
	@cd docs && npm run preview
