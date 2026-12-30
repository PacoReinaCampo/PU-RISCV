////////////////////////////////////////////////////////////////////////////////
//                                            __ _      _     _               //
//                                           / _(_)    | |   | |              //
//                __ _ _   _  ___  ___ _ __ | |_ _  ___| | __| |              //
//               / _` | | | |/ _ \/ _ \ '_ \|  _| |/ _ \ |/ _` |              //
//              | (_| | |_| |  __/  __/ | | | | | |  __/ | (_| |              //
//               \__, |\__,_|\___|\___|_| |_|_| |_|\___|_|\__,_|              //
//                  | |                                                       //
//                  |_|                                                       //
//                                                                            //
//                                                                            //
//              MPSoC-RISCV CPU                                               //
//              Coverage                                                      //
//              UVM verification for AXI4                                     //
//                                                                            //
////////////////////////////////////////////////////////////////////////////////

// SPDX-License-Identifier: MIT
// See the project LICENSE for the copyright and permission notice.
////////////////////////////////////////////////////////////////////////////////
// Author(s):
//   Individual attribution not specified in the original source.

// Sample the registered coverpoints for every observed transaction.
class peripheral_uvm_coverage #(
  type T = peripheral_uvm_transaction
) extends uvm_subscriber #(T);

  //////////////////////////////////////////////////////////////////////////////
  // Variables
  //////////////////////////////////////////////////////////////////////////////
  // Hold the current sample for the covergroup.
  peripheral_uvm_transaction cov_transaction;

  // Declaration of component utils to register with factory
  `uvm_component_utils(peripheral_uvm_coverage)

  //////////////////////////////////////////////////////////////////////////////
  // Coverage
  //////////////////////////////////////////////////////////////////////////////
  // Functional coverage: covergroup for peripheral_design
  covergroup peripheral_uvm_cg;
    option.per_instance = 1;
    option.goal = 100;

    peripheral_uvm_aresetn: coverpoint cov_transaction.aresetn {bins low = {0}; bins high = {1};}

    peripheral_uvm_awadr: coverpoint cov_transaction.awadr {bins awadr_values[] = {[0 : $]};}

    peripheral_uvm_wrdata: coverpoint cov_transaction.wrdata {bins wrdata_values[] = {[0 : $]};}

    peripheral_uvm_araddr: coverpoint cov_transaction.araddr {bins araddr_values[] = {[0 : $]};}

    peripheral_uvm_address: coverpoint cov_transaction.address {bins address_values[] = {[0 : $]};}
  endgroup

  //////////////////////////////////////////////////////////////////////////////
  // Functions
  //////////////////////////////////////////////////////////////////////////////
  // Register the instance under its parent in the UVM hierarchy.
  function new(input string name = "peripheral_uvm_reference_model",  // Factory instance name.
               input uvm_component parent  // Parent of the component.
                 );
    super.new(name, parent);
    peripheral_uvm_cg = new();
    cov_transaction   = new();
  endfunction

  // Method name : sample
  // Description : sampling peripheral_design coverage
  function void write(T t);  // Sample delivered on the analysis port.
    this.cov_transaction = t;
    peripheral_uvm_cg.sample();
  endfunction
endclass
