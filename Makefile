# Dumb wrapper: every target is forwarded to ./run.sh
.DEFAULT_GOAL := help
%: FORCE
	@./run.sh $@
FORCE:
.PHONY: FORCE
# prevent make from trying to rebuild this Makefile through the % rule
Makefile: ;

# Print the code that registers shell completion. Run in your shell:
#   eval "$$(make completion)"
.PHONY: completion
completion:
	@./run.sh completion

# One-shot install: adds the source line to ~/.zshrc or ~/.bashrc.
.PHONY: completion-install
completion-install:
	@./run.sh completion-install
