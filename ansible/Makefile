# Ansible project tasks. Run from ansible/.  Examples:
#   make install
#   make lint
#   make ping ENV=prod
#   make bootstrap ENV=dev ARGS="--limit web-01"
#   make role ROLE=docker TARGET=docker_hosts
#   make molecule ROLE=nginx
SHELL := /bin/bash
.DEFAULT_GOAL := help

# Always use this project's ansible.cfg (Ansible ignores it in world-writable directories).
export ANSIBLE_CONFIG := $(CURDIR)/ansible.cfg

ENV       ?= dev
INVENTORY ?= inventories/$(ENV)/hosts.yml
ARGS      ?=
ROLE      ?=
TARGET    ?=
FORCE     ?=
# Outside the repo: shared by ansible, ansible-lint and molecule, and fast even on /mnt/* in WSL.
COLLECTIONS_DIR ?= $(HOME)/.ansible/collections
PLAYBOOKS := $(wildcard playbooks/*.yml)

.PHONY: help install lint syntax ping bootstrap site check role molecule

help: ## Show this help
	@grep -E '^[a-z-]+:.*## ' $(MAKEFILE_LIST) | awk -F ':.*## ' '{printf "  %-10s %s\n", $$1, $$2}'

install: ## Install the collections from requirements.yml (FORCE=1 to reinstall)
	ansible-galaxy collection install -r requirements.yml -p $(COLLECTIONS_DIR) $(if $(FORCE),--force)

lint: ## ansible-lint (production profile) + syntax-check of every playbook
	ansible-lint
	$(MAKE) --no-print-directory syntax

syntax: ## ansible-playbook --syntax-check on every playbook
	@for p in $(PLAYBOOKS); do \
		echo "syntax-check $$p"; \
		ansible-playbook -i $(INVENTORY) --syntax-check "$$p" >/dev/null || exit 1; \
	done

ping: ## Ping every host of the inventory
	ansible all -i $(INVENTORY) -m ansible.builtin.ping

bootstrap: ## common + users + ssh_hardening + firewall on all hosts
	ansible-playbook -i $(INVENTORY) playbooks/bootstrap.yml $(ARGS)

site: ## Full stack by host group
	ansible-playbook -i $(INVENTORY) playbooks/site.yml $(ARGS)

check: ## Dry run of site.yml (--check --diff)
	ansible-playbook -i $(INVENTORY) playbooks/site.yml --check --diff $(ARGS)

role: ## Run one role's playbook: make role ROLE=docker [TARGET=group]
	@test -n "$(ROLE)" || { echo "usage: make role ROLE=<role> [TARGET=<group>]"; exit 2; }
	ansible-playbook -i $(INVENTORY) playbooks/$(subst _,-,$(ROLE)).yml \
		$(if $(TARGET),-e target=$(TARGET)) $(ARGS)

molecule: ## Docker-based role test: make molecule ROLE=nginx
	@test -n "$(ROLE)" || { echo "usage: make molecule ROLE=<role>"; exit 2; }
	cd roles/$(ROLE) && molecule test
