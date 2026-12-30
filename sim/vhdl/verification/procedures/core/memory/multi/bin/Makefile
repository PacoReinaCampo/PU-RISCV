ROOT_DIR := $(abspath ../../../../../../../..)
LEVEL_MULTI := 1
include Makefile.regression

# Run independent directed tests with the native simulator and isolated products.
.PHONY: check-walk
check-walk:
	@set -eu; case "$(XLEN)" in 32|64) ;; *) echo "Invalid XLEN"; exit 2 ;; esac; \
	dir=$$(mktemp -d); trap 'rm -rf -- "$$dir"' EXIT; cd "$$dir"; \
	for unit in page_walk; do \
	  top=pu_riscv_$${unit}_unit_testbench; mkdir "$$unit"; cd "$$unit"; \
	  ghdl -a --std=08 "$(ROOT_DIR)/rtl/vhdl/core/memory/pu_riscv_mmu.vhd" "$(ROOT_DIR)/verification/procedures/application/core/memory/$$top.vhd"; timeout 30 ghdl -r --std=08 "$$top" -gXLEN=$(XLEN) --assert-level=error >result.log 2>&1 || { cat result.log; exit 1; }; \
	  grep -F "* PASSED 1" result.log; cd ..; \
	done
