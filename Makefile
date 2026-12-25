SHELL := /usr/bin/env bash
SCRIPTS := install.sh skills/dev-review-loop/scripts/init-repo.sh skills/dev-review-loop/scripts/run-verify.sh skills/dev-review-loop/scripts/run-review.sh tests/test_scripts.sh

.PHONY: verify syntax lint test

verify: syntax lint test

syntax:
	@for f in $(SCRIPTS); do \
		echo "+ bash -n $$f"; \
		bash -n "$$f" || exit 1; \
	done

lint:
	@if command -v shellcheck >/dev/null 2>&1; then \
		echo "+ shellcheck $(SCRIPTS)"; \
		shellcheck $(SCRIPTS); \
	elif [ "$${CI:-}" = "true" ]; then \
		echo "[error] shellcheck is required in CI" >&2; \
		exit 1; \
	else \
		echo "[warn] shellcheck not installed locally; skipping shellcheck (enforced in CI)"; \
	fi

test:
	@echo "+ bash tests/test_scripts.sh"
	@bash tests/test_scripts.sh
