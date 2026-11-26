.PHONY: install uninstall lint smoke check

install:
	./install.sh

uninstall:
	./bin/corral uninstall

# shellcheck from PATH if present, otherwise a throwaway copy via uv.
SHELLCHECK := $(shell command -v shellcheck 2>/dev/null || echo uvx --from shellcheck-py shellcheck)

lint:
	$(SHELLCHECK) -x bin/corral install.sh test/smoke.sh

smoke:
	./test/smoke.sh

check: lint smoke
