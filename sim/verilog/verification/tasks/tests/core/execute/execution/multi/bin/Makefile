ROOT_DIR := $(abspath ../../../../../../../../../..)
LEVEL_MULTI := 1
# Isolate directed tests from the existing component regression.
ifeq ($(filter check-fp,$(MAKECMDGOALS)),)
include Makefile.regression
else
SHELL := /bin/bash
.SHELLFLAGS := -eu -o pipefail -c
.ONESHELL:
XLEN ?= 32
SIM ?= iverilog
RTL := $(ROOT_DIR)/rtl/verilog
LOCAL_METHOD := $(ROOT_DIR)/verification/tasks
APPLICATION := $(LOCAL_METHOD)/application/peripheral
SUPPORT := $(LOCAL_METHOD)/library/peripheral

.PHONY: check-fp
check-fp:
	@case "$(XLEN)" in 32|64) ;; *) echo "Invalid XLEN"; exit 2 ;; esac
	case "$(SIM)" in msim|vivado|iverilog) ;; *) echo "Use msim or vivado or iverilog for tasks with verilog RTL"; exit 2 ;; esac
	dir=$$(mktemp -d)
	trap 'rm -rf -- "$$dir"' EXIT
	cd "$$dir"
	case "$(SIM)" in
	  msim) source "$(ROOT_DIR)/settings64_msim.sh"; vlib work ;;
	  vivado) source "$(ROOT_DIR)/settings64_vivado.sh" ;;
	esac
	rtl=()
	for n in 32 64; do
	  for stage in rnd cmp f2i i2f addsub muldiv top; do
	    rtl+=("$(RTL)/peripheral/pfpu$$n/pu_riscv_pfpu$${n}_$${stage}.sv")
	  done
	done
	for unit in pfpu32 pfpu64; do
	  top=pu_riscv_$${unit}_unit_testbench
	  marker="* PASSED 1"
	  tb="$(APPLICATION)/$$unit/$$top.sv"
	  echo "verification/tasks DUT=$$unit RTL=verilog XLEN=$(XLEN) SIM=$(SIM)"
	  case "$(SIM)" in
	    iverilog)
	      iverilog -g2012 -I"$(SUPPORT)/$$unit" -s "$$top" -P"$$top.XLEN=$(XLEN)" -o dut "$${rtl[@]}" "$$tb"
	      timeout 60 vvp -N dut >result.log 2>&1 || { cat result.log; exit 1; } ;;
	    msim)
	      vlog -quiet -sv "+incdir+$(SUPPORT)/$$unit" "$${rtl[@]}" "$$tb"
	      timeout 120 vsim -c -onfinish exit +notimingchecks -gXLEN=$(XLEN) "$$top" -do 'run -all; quit -f' >result.log 2>&1 || { cat result.log; exit 1; } ;;
	    vivado)
	      xvlog -sv -i "$(SUPPORT)/$$unit" "$${rtl[@]}" "$$tb"
	      xelab -timescale 1ns/1ps -generic_top XLEN=$(XLEN) "$$top" -s "$$top"
	      timeout 120 xsim "$$top" -runall >result.log 2>&1 || { cat result.log; exit 1; } ;;
	  esac
	  if grep -Ei '([*][*] (Error|Fatal|Failure):|^ERROR:|[*] FAILED)' result.log; then exit 1; fi
	  grep -F "$$marker" result.log || { cat result.log; exit 1; }
	done
endif
