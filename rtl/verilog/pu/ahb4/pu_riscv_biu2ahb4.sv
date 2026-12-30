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
//              BIU to AHB4 adapter                                           //
//              AMBA4 AHB-Lite Bus Interface                                  //
////////////////////////////////////////////////////////////////////////////////

// Copyright (c) 2017-2018 by the author(s)
//
// Permission is hereby granted, free of charge, to any person obtaining a copy
// of this software and associated documentation files (the "Software"), to deal
// in the Software without restriction, including without limitation the rights
// to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
// copies of the Software, and to permit persons to whom the Software is
// furnished to do so, subject to the following conditions:
//
// The above copyright notice and this permission notice shall be included in
// all copies or substantial portions of the Software.
//
// THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
// IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
// FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
// AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
// LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
// OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
// THE SOFTWARE.
//
////////////////////////////////////////////////////////////////////////////////
// Author(s):
//   Francisco Javier Reina Campo <pacoreinacampo@queenfield.tech>

import peripheral_ahb4_verilog_pkg::*;
import peripheral_biu_verilog_pkg::*;

// Translate processor BIU requests to AHB-Lite transfers and return completion status.
module pu_riscv_biu2ahb4 #(
  // Processor word width in bits.
  parameter XLEN = 64,
  parameter PLEN = 64
) (
  // Rising bus clock and asynchronous active-low reset.
  input wire hclk,
  input wire hresetn,

  // AHB4 address and control.
  output reg              hsel,
  output reg  [PLEN -1:0] haddr,
  output reg  [      1:0] htrans,
  output reg              hwrite,
  output reg  [      2:0] hsize,
  output reg  [      2:0] hburst,
  output reg  [      3:0] hprot,
  output reg              hmastlock,
  input  wire             hready,
  // AHB4 write data.
  output reg  [XLEN -1:0] hwdata,
  // AHB4 read data and response.
  input  wire [XLEN -1:0] hrdata,
  input  wire             hresp,

  // BIU Bus (Core ports)
  input  wire             biu_stb_i,      // strobe
  output reg              biu_stb_ack_o,  // strobe acknowledge; can send new strobe
  output reg              biu_d_ack_o,    // data acknowledge (send new biu_d_i); for pipelined buses
  input  wire [PLEN -1:0] biu_adri_i,
  output reg  [PLEN -1:0] biu_adro_o,
  input  wire [      2:0] biu_size_i,     // transfer size
  input  wire [      2:0] biu_type_i,     // burst type
  input  wire [      2:0] biu_prot_i,     // protection
  // Lock, write direction and data for the current request.
  input  wire             biu_lock_i,
  input  wire             biu_we_i,
  input  wire [XLEN -1:0] biu_d_i,
  output reg  [XLEN -1:0] biu_q_o,
  output reg              biu_ack_o,      // transfer acknowledge
  output reg              biu_err_o       // transfer error
);

  //////////////////////////////////////////////////////////////////////////////
  // Functions
  //////////////////////////////////////////////////////////////////////////////

  // Encode the BIU transfer size for AHB.
  function automatic [2:0] biu_size2hsize;
    // Transfer size and associated address.
    input [2:0] size;

    case (size)
      3'b000: begin
        biu_size2hsize = HSIZE_BYTE;
      end
      3'b001: begin
        biu_size2hsize = HSIZE_HWORD;
      end
      3'b010: begin
        biu_size2hsize = HSIZE_WORD;
      end
      3'b011: begin
        biu_size2hsize = HSIZE_DWORD;
      end
      default: begin
        biu_size2hsize = 3'hx;
      end  // OOPSS
    endcase
  endfunction

  // convert burst type to counter length (actually length -1)
  function automatic [3:0] biu_type2cnt;
    // Requested burst mode.
    input [2:0] biu_type;

    case (biu_type)
      SINGLE: begin
        biu_type2cnt = 0;
      end
      INCR: begin
        biu_type2cnt = 0;
      end
      WRAP4: begin
        biu_type2cnt = 3;
      end
      INCR4: begin
        biu_type2cnt = 3;
      end
      WRAP8: begin
        biu_type2cnt = 7;
      end
      INCR8: begin
        biu_type2cnt = 7;
      end
      WRAP16: begin
        biu_type2cnt = 15;
      end
      INCR16: begin
        biu_type2cnt = 15;
      end
      default: begin
        biu_type2cnt = 4'hx;
      end  // OOPS
    endcase
  endfunction

  // convert burst type to counter length (actually length -1)
  function automatic [2:0] biu_type2hburst;
    // Requested burst mode.
    input [2:0] biu_type;

    case (biu_type)
      SINGLE: begin
        biu_type2hburst = HBURST_SINGLE;
      end
      INCR: begin
        biu_type2hburst = HBURST_INCR;
      end
      WRAP4: begin
        biu_type2hburst = HBURST_WRAP4;
      end
      INCR4: begin
        biu_type2hburst = HBURST_INCR4;
      end
      WRAP8: begin
        biu_type2hburst = HBURST_WRAP8;
      end
      INCR8: begin
        biu_type2hburst = HBURST_INCR8;
      end
      WRAP16: begin
        biu_type2hburst = HBURST_WRAP16;
      end
      INCR16: begin
        biu_type2hburst = HBURST_INCR16;
      end
      default: begin
        biu_type2hburst = 3'hx;
      end  // OOPS
    endcase
  endfunction

  // convert burst type to counter length (actually length -1)
  function automatic [3:0] biu_prot2hprot;
    // Protection attributes on the BIU request.
    input [2:0] biu_prot;

    biu_prot2hprot = biu_prot & PROT_DATA ? HPROT_DATA : HPROT_OPCODE;
    biu_prot2hprot = biu_prot2hprot | (biu_prot & PROT_PRIVILEGED ? HPROT_PRIVILEGED : HPROT_USER);
    biu_prot2hprot = biu_prot2hprot | (biu_prot & PROT_CACHEABLE ? HPROT_CACHEABLE : HPROT_NON_CACHEABLE);
  endfunction

  // convert burst type to counter length (actually length -1)
  function automatic [PLEN-1:0] nxt_addr;
    input [PLEN -1:0] addr;  // current address
    input [2:0] burst_code;  // AHB hburst

    // next linear address
    if (XLEN == 32) begin
      nxt_addr = (addr + 'h4) & ~'h3;
    end else begin
      nxt_addr = (addr + 'h8) & ~'h7;
    end

    // wrap?
    case (burst_code)
      HBURST_WRAP4: begin
        nxt_addr = (XLEN == 32) ? {addr[PLEN-1:4], nxt_addr[3:0]} : {addr[PLEN-1:5], nxt_addr[4:0]};
      end
      HBURST_WRAP8: begin
        nxt_addr = (XLEN == 32) ? {addr[PLEN-1:5], nxt_addr[4:0]} : {addr[PLEN-1:6], nxt_addr[5:0]};
      end
      HBURST_WRAP16: begin
        nxt_addr = (XLEN == 32) ? {addr[PLEN-1:6], nxt_addr[5:0]} : {addr[PLEN-1:7], nxt_addr[6:0]};
      end
      default: begin
      end
    endcase
  endfunction

  //////////////////////////////////////////////////////////////////////////////
  // Variables
  //////////////////////////////////////////////////////////////////////////////

  // Track progress through a multibeat transfer.
  logic [      3:0] burst_cnt;
  logic             data_ena;
  logic             data_ena_d;
  logic [XLEN -1:0] biu_di_dly;

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////

  // State Machine
  always @(posedge hclk, negedge hresetn) begin : p_address_phase
    if (!hresetn) begin
      data_ena  <= 1'b0;
      biu_err_o <= 1'b0;
      burst_cnt <= 'h0;

      hsel      <= 1'b0;
      haddr     <= 'h0;
      hwrite    <= 1'b0;
      hsize     <= 'h0;  // don't care
      hburst    <= 'h0;  // don't care
      hprot     <= HPROT_DATA | HPROT_PRIVILEGED | HPROT_NON_BUFFERABLE | HPROT_NON_CACHEABLE;
      htrans    <= HTRANS_IDLE;
      hmastlock <= 1'b0;
    end else begin
      // strobe/ack signals
      biu_err_o <= 1'b0;

      if (hready) begin
        if (~|burst_cnt) begin  // burst complete
          if (biu_stb_i && !biu_err_o) begin
            data_ena  <= 1'b1;
            burst_cnt <= biu_type2cnt(biu_type_i);

            hsel      <= 1'b1;
            htrans    <= HTRANS_NONSEQ;  // start of burst
            haddr     <= biu_adri_i;
            hwrite    <= biu_we_i;
            hsize     <= biu_size2hsize(biu_size_i);
            hburst    <= biu_type2hburst(biu_type_i);
            hprot     <= biu_prot2hprot(biu_prot_i);
            hmastlock <= biu_lock_i;
          end else begin
            data_ena <= 1'b0;

            hsel      <= 1'b0;
            htrans    <= HTRANS_IDLE;  // no new transfer
            hmastlock <= biu_lock_i;
          end
        end else begin  // continue burst
          data_ena  <= 1'b1;
          burst_cnt <= burst_cnt - 1;

          htrans <= HTRANS_SEQ;  // continue burst
          haddr  <= nxt_addr(haddr, hburst);  // next address
        end
      end else begin
        // error response
        if (hresp == HRESP_ERROR) begin
          burst_cnt <= 'h0;  // burst done (interrupted)

          hsel   <= 1'b0;
          htrans <= HTRANS_IDLE;

          data_ena  <= 1'b0;
          biu_err_o <= 1'b1;
        end
      end
    end
  end

  // Data section
  always @(posedge hclk) begin : p_delay_write_data
    if (hready) begin
      biu_di_dly <= biu_d_i;
    end
  end

  // Track pending AHB data phase responses.
  always @(posedge hclk) begin : p_data_phase
    if (hready) begin
      hwdata     <= biu_di_dly;
      biu_adro_o <= haddr;
    end
  end

  // Keep the response associated with the accepted address phase.
  always @(posedge hclk, negedge hresetn) begin : p_delay_data_enable
    if (!hresetn) begin
      data_ena_d <= 1'b0;
    end else if (hready) begin
      data_ena_d <= data_ena;
    end
  end

  assign biu_q_o       = hrdata;
  assign biu_ack_o     = hready & data_ena_d;
  assign biu_d_ack_o   = hready & data_ena;
  assign biu_stb_ack_o = hready & ~|burst_cnt & biu_stb_i & ~biu_err_o;
endmodule
