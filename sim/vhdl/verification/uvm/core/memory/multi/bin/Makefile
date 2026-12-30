ROOT_DIR := $(abspath ../../../../../../../..)
LEVEL_MULTI := 1
# Isolate directed tests from the existing component regression.
ifeq ($(filter check-walk,$(MAKECMDGOALS)),)
include Makefile.regression
else
SHELL := /bin/bash
.SHELLFLAGS := -eu -o pipefail -c
.ONESHELL:
XLEN ?= 32
SIM ?= msim
RTL := $(ROOT_DIR)/rtl/vhdl
LOCAL_METHOD := $(ROOT_DIR)/verification/uvm
APPLICATION := $(LOCAL_METHOD)/application/core/memory

.PHONY: check-walk
check-walk:
	@case "$(XLEN)" in 32|64) ;; *) echo "Invalid XLEN"; exit 2 ;; esac
	case "$(SIM)" in msim|vivado) ;; *) echo "Use msim or vivado for uvm with vhdl RTL"; exit 2 ;; esac
	dir=$$(mktemp -d)
	trap 'rm -rf -- "$$dir"' EXIT
	cd "$$dir"
	case "$(SIM)" in
	  msim) source "$(ROOT_DIR)/settings64_msim.sh"; vlib work ;;
	  vivado) source "$(ROOT_DIR)/settings64_vivado.sh" ;;
	esac
	if [[ "$(SIM)" == msim ]]; then
	  vlog -quiet -sv +define+UVM_NO_DPI "+incdir+$(LOCAL_METHOD)/src" "$(LOCAL_METHOD)/src/uvm_pkg.sv"
	fi
	for unit in page_walk; do
	  rtl=("$(RTL)/core/memory/pu_riscv_mmu.vhd")
	  top=pu_riscv_$${unit}_unit_testbench
	  marker="* PASSED 1"
	  tb="$(APPLICATION)/$$top.sv"
	  echo "verification/uvm DUT=$$unit RTL=vhdl XLEN=$(XLEN) SIM=$(SIM)"
	  case "$(SIM)" in
	    msim)
	      vcom -quiet -2008 "$${rtl[@]}"
	      vlog -quiet -sv +define+UVM_NO_DPI "+incdir+$(LOCAL_METHOD)/src" "$$tb"
	      timeout 120 vsim -c -onfinish exit +notimingchecks -gXLEN=$(XLEN) "$$top" -do 'run -all; quit -f' >result.log 2>&1 || { cat result.log; exit 1; } ;;
	    vivado)
	      xvhdl --2008 "$${rtl[@]}"
	      xvlog -sv -L uvm "$$tb"
	      xelab -L uvm -timescale 1ns/1ps -generic_top XLEN=$(XLEN) "$$top" -s "$$top"
	      timeout 120 xsim "$$top" -runall >result.log 2>&1 || { cat result.log; exit 1; } ;;
	  esac
	  if grep -Ei '([*][*] (Error|Fatal|Failure):|^ERROR:|[*] FAILED)' result.log; then exit 1; fi
	  for severity in UVM_ERROR UVM_FATAL; do
	    grep -Eq "$$severity *: *0([[:space:]]|$$)" result.log || { cat result.log; exit 1; }
	  done
	  grep -F "$$marker" result.log || { cat result.log; exit 1; }
	done
endif
