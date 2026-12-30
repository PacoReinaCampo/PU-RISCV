ROOT_DIR := $(abspath ../../../../../../../..)
LEVEL_MULTI := 1
include Makefile.regression

# Run independent directed tests with the native simulator and isolated products.
.PHONY: check-bridges
check-bridges:
	@set -eu; case "$(XLEN)" in 32|64) ;; *) echo "Invalid XLEN"; exit 2 ;; esac; \
	dir=$$(mktemp -d); trap 'rm -rf -- "$$dir"' EXIT; cd "$$dir"; \
	for unit in riscv_axi2ahb riscv_axi2apb riscv_axi2bb riscv_axi2tl riscv_axi2wb; do \
	  top=$${unit}_testbench; mkdir "$$unit"; cd "$$unit"; \
	  ghdl -a --std=08 "$(ROOT_DIR)/rtl/vhdl/bridge/$$unit.vhd" "$(ROOT_DIR)/verification/procedures/application/bridge/$$top.vhd"; timeout 30 ghdl -r --std=08 "$$top" -gXLEN=$(XLEN) --assert-level=error >result.log 2>&1 || { cat result.log; exit 1; }; \
	  grep -F "PASS $$top XLEN=$(XLEN) transactions=5" result.log; cd ..; \
	done
