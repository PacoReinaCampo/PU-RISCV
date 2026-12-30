ROOT_DIR := $(abspath ../../../../../../../..)
LEVEL_MULTI := 1
# Isolate directed tests from the existing component regression.
ifeq ($(filter check-fp,$(MAKECMDGOALS)),)
include Makefile.regression
else
SHELL := /bin/bash
.SHELLFLAGS := -eu -o pipefail -c
.ONESHELL:
XLEN ?= 32
SIM ?= msim
RTL := $(ROOT_DIR)/rtl/verilog
LOCAL_METHOD := $(ROOT_DIR)/verification/procedures
APPLICATION := $(LOCAL_METHOD)/application/peripheral
SUPPORT := $(LOCAL_METHOD)/library/peripheral

.PHONY: check-fp
check-fp:
	@case "$(XLEN)" in 32|64) ;; *) echo "Invalid XLEN"; exit 2 ;; esac
	case "$(SIM)" in msim|vivado) ;; *) echo "Use msim or vivado for procedures with verilog RTL"; exit 2 ;; esac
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
	  if [[ "$$unit" == pfpu32 ]]; then top=pu_riscv_pfpu32_sv_unit_testbench; fi
	  bind=()
	  if [[ "$$unit" == pfpu64 ]]; then bind=("$(LOCAL_METHOD)/library/peripheral/pfpu64/pu_riscv_pfpu64_unit_verilog.vhd"); fi
	  marker="* PASSED 1"
	  tb="$(APPLICATION)/$$unit/$$top.vhd"
	  echo "verification/procedures DUT=$$unit RTL=verilog XLEN=$(XLEN) SIM=$(SIM)"
	  case "$(SIM)" in
	    msim)
	      vlog -quiet -sv "$${rtl[@]}"
	      vcom -quiet -2008 "$${bind[@]}" "$(SUPPORT)/$$unit/$${top}_support.vhd" "$$tb"
	      timeout 120 vsim -c -onfinish exit +notimingchecks -gXLEN=$(XLEN) "$$top" -do 'run -all; quit -f' >result.log 2>&1 || { cat result.log; exit 1; } ;;
	    vivado)
	      xvlog -sv "$${rtl[@]}"
	      xvhdl --2008 "$${bind[@]}" "$(SUPPORT)/$$unit/$${top}_support.vhd" "$$tb"
	      xelab -timescale 1ns/1ps -generic_top XLEN=$(XLEN) "$$top" -s "$$top"
	      timeout 120 xsim "$$top" -runall >result.log 2>&1 || { cat result.log; exit 1; } ;;
	  esac
	  if grep -Ei '([*][*] (Error|Fatal|Failure):|^ERROR:|[*] FAILED)' result.log; then exit 1; fi
	  grep -F "$$marker" result.log || { cat result.log; exit 1; }
	done
endif
