# Seerhall: common tasks. Every target is a thin wrapper around a script,
# so you can also run the scripts directly.
SHELL := /bin/bash

.PHONY: help setup lint test e2e stress deploy bot clean

help: ## list the targets
	@grep -E '^[a-z0-9]+:.*## ' $(MAKEFILE_LIST) | awk -F ':.*## ' '{printf "  make %-8s %s\n", $$1, $$2}'

setup: ## build gno, gnokey, gnoland, gnoweb and gpao at mainnet's commit (v1.8.1) into .work/
	scripts/setup.sh

lint: ## shellcheck the scripts and syntax-check the JavaScript
	shellcheck -x -S warning scripts/*.sh tests/*.sh gno/sync.sh
	npm run -s lint

test: ## gno lint, unit tests, and check every import exists on chain
	tests/unit.sh

e2e: ## play a full game on a local node with mainnet's rules (about 4 minutes)
	tests/e2e.sh

stress: ## settle a question with N forecasters (default 100; N=300 is the maximum)
	tests/stress.sh

deploy: ## deploy to mainnet: make deploy NS=<g1 address or username> KEY=<key>
	NS=$(NS) KEY=$(KEY) scripts/deploy.sh

bot: ## run the agent player: make bot KEY=<key> PKG=<realm path>
	KEY=$(KEY) PKG=$(PKG) scripts/bot.sh

clean: ## remove the toolchain in .work/
	rm -rf .work
