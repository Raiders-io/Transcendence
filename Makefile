# Dumb wrapper: every target is forwarded to ./run.sh
.DEFAULT_GOAL := help
%: FORCE
	@./run.sh $@
FORCE:
.PHONY: FORCE
# prevent make from trying to rebuild this Makefile through the % rule
Makefile: ;
