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
RTL := $(ROOT_DIR)/rtl/vhdl
LOCAL_METHOD := $(ROOT_DIR)/verification/uvm
APPLICATION := $(LOCAL_METHOD)/application/peripheral
SUPPORT := $(LOCAL_METHOD)/library/peripheral

# Compiled only in the temporary simulator library.
define PLAN_OBSERVER
--------------------------------------------------------------------------------
--                                            __ _      _     _               --
--                                           / _(_)    | |   | |              --
--                __ _ _   _  ___  ___ _ __ | |_ _  ___| | __| |              --
--               / _` | | | |/ _ \/ _ \ '_ \|  _| |/ _ \ |/ _` |              --
--              | (_| | |_| |  __/  __/ | | | | | |  __/ | (_| |              --
--               \__, |\__,_|\___|\___|_| |_|_| |_|\___|_|\__,_|              --
--                  | |                                                       --
--                  |_|                                                       --
--                                                                            --
--                                                                            --
--              PU-RISCV CPU                                                  --
--              PFPU32 result and rounding plan monitor                       --
--              Mixed-language verification                                   --
--                                                                            --
--------------------------------------------------------------------------------

-- SPDX-License-Identifier: MIT
--------------------------------------------------------------------------------
-- Author(s):
--   PU-RISCV contributors

library ieee;
use ieee.std_logic_1164.all;
use work.pu_riscv_pfpu32_rnd_pkg.all;
use work.pu_riscv_pfpu64_rnd_pkg.all;

-- Flatten the registered VHDL plan at the mixed-language boundary.
entity pu_riscv_pfpu32_observer is
  port (
    -- Sample instruction and operands on issue. Reset is active low.
    clk : in std_logic;
    rstn : in std_logic;
    issue_i : in std_logic;
    instruction_i : in std_logic_vector(31 downto 0);
    a_i : in fp_bits_t;
    b_i : in fp_bits_t;
    c_i : in fp_bits_t;
    integer_i : in fp_bits_t;
    frm_i : in fp_mode_t;
    -- Report the iteration flag and the packed result with exception flags.
    busy_o : out std_logic;
    result_o : out fp_result_t
  );
end entity pu_riscv_pfpu32_observer;

-- Use the same RTL rounding function as the native plan-level test.
architecture monitor of pu_riscv_pfpu32_observer is
  ------------------------------------------------------------------------------
  -- Signals
  ------------------------------------------------------------------------------
  -- Retain the registered format and mode alongside the arithmetic plan.
  signal plan : fp_plan_t;
  signal fmt : fp_format_t;
  signal mode_q : fp_mode_t;
begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  -- Observe the native VHDL record without exposing it across the language boundary.
  u_dut : entity work.pu_riscv_pfpu32_top
    port map (
      clk       => clk,
      rstn      => rstn,
      issue_i   => issue_i,
      insn_i    => instruction_i,
      rfa_i     => a_i,
      rfb_i     => b_i,
      rfc_i     => c_i,
      integer_i => integer_i,
      frm_i     => frm_i,
      plan_o    => plan,
      format_o  => fmt,
      mode_o    => mode_q
    );
  busy_o <= '1' when plan.iterate else '0';
  result_o <= fp_pack(plan.magnitude, plan.exponent, plan.polarity, mode_q, fmt)
              when plan.round_en else plan.direct;
  -- Sample the registered plan half a cycle after the issue edge.
  p_control : process (clk)
  begin
    if falling_edge(clk) then
      if rstn = '0' then
        assert plan = FP_IDLE report "PFPU32 reset" severity failure;
      elsif issue_i = '1' then
        assert not plan.iterate and fmt = instruction_i(26 downto 25)
          report "Unexpected operation or format" severity failure;
        if instruction_i(14 downto 12) = "111" then
          assert mode_q = frm_i report "Dynamic rounding mode" severity failure;
        else
          assert mode_q = instruction_i(14 downto 12) report "Static rounding mode" severity failure;
        end if;
      end if;
    end if;
  end process p_control;
end architecture monitor;
endef
export PLAN_OBSERVER

.PHONY: check-fp
check-fp:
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
	rtl=()
	for stage in rnd cmp f2i i2f addsub muldiv top; do
	  for n in 32 64; do
	    rtl+=("$(RTL)/peripheral/pfpu$$n/pu_riscv_pfpu$${n}_$${stage}.vhd")
	  done
	done
	printf '%s\n' "$$PLAN_OBSERVER" > observer.vhd
	rtl+=(observer.vhd)
	for unit in pfpu32 pfpu64; do
	  top=pu_riscv_$${unit}_unit_testbench
	  if [[ "$$unit" == pfpu32 ]]; then top=pu_riscv_pfpu32_vhdl_unit_testbench; fi
	  marker="* PASSED 1"
	  tb="$(APPLICATION)/$$unit/$$top.sv"
	  if [[ "$$unit" == pfpu64 ]]; then
	    # Only the four operand port names differ on the VHDL implementation.
	    sed -E 's/\.instruction_i([[:space:]]*\()/.insn_i\1/g; s/\.([abc])_i([[:space:]]*\()/.rf\1_i\2/g' "$$tb" > "$$top.sv"
	    tb="$$top.sv"
	  fi
	  echo "verification/uvm DUT=$$unit RTL=vhdl XLEN=$(XLEN) SIM=$(SIM)"
	  case "$(SIM)" in
	    msim)
	      vcom -quiet -2008 "$${rtl[@]}"
	      vlog -quiet -sv "+incdir+$(SUPPORT)/$$unit" +define+UVM_NO_DPI "+incdir+$(LOCAL_METHOD)/src" "$$tb"
	      timeout 120 vsim -c -onfinish exit +notimingchecks -gXLEN=$(XLEN) "$$top" -do 'run -all; quit -f' >result.log 2>&1 || { cat result.log; exit 1; } ;;
	    vivado)
	      xvhdl --2008 "$${rtl[@]}"
	      xvlog -sv -i "$(SUPPORT)/$$unit" -L uvm "$$tb"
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
