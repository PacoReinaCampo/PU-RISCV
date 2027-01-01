ROOT_DIR := $(abspath ../../../../../../../../..)
LEVEL_MULTI := 1
include Makefile.regression

# Rebuild the directed images privately and select the local P1 scoreboard.
.PHONY: check-p1
check-p1:
	@set -eu; \
	dir=$$(mktemp -d "$${TMPDIR:-/tmp}/pu-riscv-p1.XXXXXXXX"); \
	trap 'rm -rf -- "$$dir"' EXIT; \
	$(MAKE) --no-print-directory -C "$(ROOT_DIR)/software/baremetal/conformance" p1 P1_DIR="$$dir"; \
	for spec in 5_lsu:1:32 5_fp:2:32 5_load:3:32; do \
	  test="rv$(XLEN)_p1_$${spec%%:*}"; \
	  flags=$${spec#*:}; check=$${flags%:*}; bits=$${flags#*:}; \
	  $(MAKE) --no-print-directory -f Makefile.include run LEVEL=core SIM=$(SIM) XLEN=$(XLEN) \
	    REQUIRE_ENGINE=1 TEST="$$test" HEX_FILE="$$dir/$$test.hex" HOST_ADDR=80001000 \
	    ICACHE_SIZE=0 DCACHE_SIZE=0 WRITEBUFFER_SIZE=0 MULT_LATENCY=1 MEM_LATENCY=6 \
	    FETCH_BITS="$$bits" SPIKE=0 \
	    PARAMETERS="XLEN=$(XLEN) MEM_LATENCY=6 MULT_LATENCY=1 P1_CHECK=$$check MAX_CYCLES=5000 TOHOST_OFFSET=4096"; \
	done
