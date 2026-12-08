# Single validation gate for defuddle-dart.
# Loop `make handoff` until clean.

DART ?= dart

.PHONY: setup format-check analyze test handoff format

setup:
	$(DART) pub get

# Fail if any file is not formatted.
format-check:
	$(DART) format --output=none --set-exit-if-changed .

format:
	$(DART) format .

analyze:
	$(DART) analyze --fatal-warnings

test:
	$(DART) test

# The one command that must pass before handoff.
handoff: format-check analyze test
	@echo "✔ defuddle-dart: all checks passed"
