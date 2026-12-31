###################################################################################
##                                            __ _      _     _                  ##
##                                           / _(_)    | |   | |                 ##
##                __ _ _   _  ___  ___ _ __ | |_ _  ___| | __| |                 ##
##               / _` | | | |/ _ \/ _ \ '_ \|  _| |/ _ \ |/ _` |                 ##
##              | (_| | |_| |  __/  __/ | | | | | |  __/ | (_| |                 ##
##               \__, |\__,_|\___|\___|_| |_|_| |_|\___|_|\__,_|                 ##
##                  | |                                                          ##
##                  |_|                                                          ##
##                                                                               ##
##                                                                               ##
##              PU-RISCV CPU                                                     ##
##              Synthesis Test Makefile                                          ##
##                                                                               ##
###################################################################################

###################################################################################
##                                                                               ##
## Copyright (c) 2018-2019 by the author(s)                                      ##
##                                                                               ##
## Permission is hereby granted, free of charge, to any person obtaining a copy  ##
## of this software and associated documentation files (the "Software"), to deal ##
## in the Software without restriction, including without limitation the rights  ##
## to use, copy, modify, merge, publish, distribute, sublicense, and/or sell     ##
## copies of the Software, and to permit persons to whom the Software is         ##
## furnished to do so, subject to the following conditions:                      ##
##                                                                               ##
## The above copyright notice and this permission notice shall be included in    ##
## all copies or substantial portions of the Software.                           ##
##                                                                               ##
## THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR    ##
## IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,      ##
## FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE   ##
## AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER        ##
## LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, ##
## OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN     ##
## THE SOFTWARE.                                                                 ##
##                                                                               ##
## ============================================================================= ##
## Author(s):                                                                    ##
##   Francisco Javier Reina Campo <pacoreinacampo@queenfield.tech>               ##
##                                                                               ##
###################################################################################

all: synthesize

# Keep the source order identical to the direct Yosys script.
XLEN ?= 32
CACHE ?= 0
TOP := pu_riscv_axi4
RTL := $(shell awk 'index($$1, "../../../../../model/") == 1 {print $$1}' system.ys)

.PHONY: all synthesize rtl clean
synthesize rtl:
	@set -eu; \
	case "$(XLEN)" in 32|64) ;; *) echo "Invalid XLEN"; exit 2 ;; esac; \
	case "$(CACHE)" in 0|1|2|4|8|16|32|64) ;; *) echo "Invalid CACHE"; exit 2 ;; esac; \
	tmp=$$(mktemp -d); trap 'rm -f "$$tmp/core.v"; rmdir "$$tmp"' EXIT; \
	sv2v --top=$(TOP) $(RTL) > "$$tmp/core.v"; \
	yosys -p "read_verilog -defer -sv $$tmp/core.v; \
	  hierarchy -check -top $(TOP) -chparam XLEN $(XLEN) -chparam PLEN $(XLEN) \
	    -chparam PARCEL_SIZE 32 -chparam ICACHE_SIZE $(CACHE) -chparam ICACHE_WAYS 1 \
	    -chparam DCACHE_SIZE $(CACHE) -chparam WRITEBUFFER_SIZE 0; \
	  proc; opt; check -assert; stat; write_json $(TOP)_rv$(XLEN).json$(if $(filter synthesize,$@),; script system.ys map)"

clean:
	rm -f $(TOP)_sv2v.v $(TOP)_rv32.json $(TOP)_rv64.json
	rm -rf *.edif
