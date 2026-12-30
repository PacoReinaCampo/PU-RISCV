ROOT_DIR := $(abspath ../../../../../../../../..)
LEVEL_MULTI := 1
include Makefile.regression

# Run independent directed tests with the native simulator and isolated products.
.PHONY: check-bridges
check-bridges:
	@set -eu; case "$(XLEN)" in 32|64) ;; *) echo "Invalid XLEN"; exit 2 ;; esac; \
	dir=$$(mktemp -d); trap 'rm -rf -- "$$dir"' EXIT; cd "$$dir"; \
	for unit in riscv_apb2ahb riscv_apb2axi riscv_apb2bb riscv_apb2tl riscv_apb2wb; do \
	  top=$${unit}_testbench; mkdir "$$unit"; cd "$$unit"; \
	  iverilog -g2012 -s "$$top" -P"$$top.XLEN=$(XLEN)" -o dut "$(ROOT_DIR)/rtl/verilog/bridge/$$unit.sv" "$(ROOT_DIR)/verification/tasks/application/bridge/$$top.sv"; timeout 30 vvp -N dut >result.log 2>&1 || { cat result.log; exit 1; }; \
	  grep -F "PASS $$top XLEN=$(XLEN) transactions=5" result.log; cd ..; \
	done
