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
SIM ?= ghdl
RTL := $(ROOT_DIR)/rtl/vhdl
LOCAL_METHOD := $(ROOT_DIR)/verification/procedures
APPLICATION := $(LOCAL_METHOD)/application/peripheral
SUPPORT := $(LOCAL_METHOD)/library/peripheral

.PHONY: check-fp
check-fp:
	@case "$(XLEN)" in 32|64) ;; *) echo "Invalid XLEN"; exit 2 ;; esac
	case "$(SIM)" in msim|vivado|ghdl) ;; *) echo "Use msim or vivado or ghdl for procedures with vhdl RTL"; exit 2 ;; esac
	dir=$$(mktemp -d)
	trap 'rm -rf -- "$$dir"' EXIT
	cd "$$dir"
	case "$(SIM)" in
	  msim) source "$(ROOT_DIR)/settings64_msim.sh"; vlib work ;;
	  vivado) source "$(ROOT_DIR)/settings64_vivado.sh" ;;
	esac
	rtl=()
	for stage in rnd cmp f2i i2f addsub muldiv top; do
	  for n in 32 64; do
	    rtl+=("$(RTL)/peripheral/pfpu$$n/pu_riscv_pfpu$${n}_$${stage}.vhd")
	  done
	done
	for unit in pfpu32 pfpu64; do
	  top=pu_riscv_$${unit}_unit_testbench
	  bind=()
	  if [[ "$$unit" == pfpu64 ]]; then bind=("$(LOCAL_METHOD)/library/peripheral/pfpu64/pu_riscv_pfpu64_unit_vhdl.vhd"); fi
	  marker="* PASSED 1"
	  tb="$(APPLICATION)/$$unit/$$top.vhd"
	  echo "verification/procedures DUT=$$unit RTL=vhdl XLEN=$(XLEN) SIM=$(SIM)"
	  case "$(SIM)" in
	    ghdl)
	      ghdl -a --std=08 "$${rtl[@]}" "$${bind[@]}" "$(SUPPORT)/$$unit/$${top}_support.vhd" "$$tb"
	      timeout 60 ghdl -r --std=08 "$$top" -gXLEN=$(XLEN) --assert-level=error >result.log 2>&1 || { cat result.log; exit 1; } ;;
	    msim)
	      vcom -quiet -2008 "$${rtl[@]}" "$${bind[@]}" "$(SUPPORT)/$$unit/$${top}_support.vhd" "$$tb"
	      timeout 120 vsim -c -onfinish exit +notimingchecks -gXLEN=$(XLEN) "$$top" -do 'run -all; quit -f' >result.log 2>&1 || { cat result.log; exit 1; } ;;
	    vivado)
	      xvhdl --2008 "$${rtl[@]}" "$${bind[@]}" "$(SUPPORT)/$$unit/$${top}_support.vhd" "$$tb"
	      xelab -timescale 1ns/1ps -generic_top XLEN=$(XLEN) "$$top" -s "$$top"
	      timeout 120 xsim "$$top" -runall >result.log 2>&1 || { cat result.log; exit 1; } ;;
	  esac
	  if grep -Ei '([*][*] (Error|Fatal|Failure):|^ERROR:|[*] FAILED)' result.log; then exit 1; fi
	  grep -F "$$marker" result.log || { cat result.log; exit 1; }
	done
endif
