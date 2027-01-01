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

# An ordinary build produces the JTAG bitstream. The rtl target stops at synthesis.
.PHONY: all synthesize rtl bitstream implement timing integration clean
all: bitstream
synthesize: bitstream
XLEN ?= 32
PART ?= xc7a200tsbg484-1
# Functional CPU budget in ns. The XDC keeps dedicated JTAG at 1 MHz.
PERIOD ?= 20
CACHE ?= 0
# CACHE sets both capacities (KiB). Override either to isolate I or D.
ICACHE ?= $(CACHE)
DCACHE ?= $(CACHE)
FETCH_BITS ?= 32
export ICACHE DCACHE FETCH_BITS
# Reference interface budget in ns, measured relative to the rising hclk edge.
# Replace with the actual peer and interconnect delays when integrating.
IN_MIN ?= 4.0
IN_MAX ?= 8.0
OUT_MIN ?= -0.5
OUT_MAX ?= 4.0
rtl: IMPLEMENT ?= 0
bitstream: IMPLEMENT := 1

rtl bitstream:
	vivado -nojournal -log $@_rv$(XLEN).log -mode batch -source system.tcl \
	  -tclargs rtl $(XLEN) $(PART) $(PERIOD) $(CACHE) $(IMPLEMENT)

# Rebuild and route the CPU at PERIOD ns without attaching the JTAG fabric.
# A negative setup or hold slack fails the target after writing the reports.
timing: rtl
	vivado -nojournal -log timing_rv$(XLEN).log -mode batch -source system.tcl \
	  -tclargs timing $(XLEN) $(PART) $(PERIOD) $(CACHE) 1

# Route a synchronous parent with a real BUFG and registered bus peer.
# No board pin assignments or JTAG clock are involved.
integration: rtl
	vivado -nojournal -log integration_rv$(XLEN).log -mode batch -source system.tcl \
	  -tclargs integration $(XLEN) $(PART) $(PERIOD) $(CACHE) 1 $(IN_MIN) $(IN_MAX) $(OUT_MIN) $(OUT_MAX)

# Explicitly resume from the matching local synthesis checkpoint.
implement:
	vivado -nojournal -log implement_rv$(XLEN).log -mode batch -source system.tcl \
	  -tclargs resume $(XLEN) $(PART) $(PERIOD) $(CACHE) 1

clean:
	rm -f pu_riscv_ahb4_rv*_*.rpt pu_riscv_ahb4_rv*_*.dcp pu_riscv_ahb4_rv*_jtag.csv pu_riscv_ahb4_rv*.bit
	rm -rf *.vcd .Xil usage_statistics_webtalk.* *.log *.edif
