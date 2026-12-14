.PHONY: help test install

test: ## run every tests/*.sh, failing when one does; BASH=<path> picks the bash, BASH_WANT=3.2 insists on a version
	@bash tests/helpers/suite.sh $(if $(findstring command line,$(origin BASH)),'$(BASH)')

help: ## list the targets
	@awk -F':.*## ' '/^[a-z-]+:.*## / { printf "%-14s%s\n", $$1, $$2 }' $(MAKEFILE_LIST)

install: ## run ./install.sh; FORCE=1 on the command line replaces a phone that is not pocket's wrapper
	@./install.sh $(if $(and $(findstring command line,$(origin FORCE)),$(filter 1,$(FORCE))),--force)

-include dev.mk
