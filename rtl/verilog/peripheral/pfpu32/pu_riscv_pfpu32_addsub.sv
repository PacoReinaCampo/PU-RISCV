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
//              PFPU32 alignment and addition                                 //
//                                                                            //
////////////////////////////////////////////////////////////////////////////////

// Copyright (c) 2015-2016 by the author(s)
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
//   Paco Reina Campo <pacoreinacampo@queenfield.tech>

// Align the addend with a sticky bit shared by the H, S and D arithmetic stages.
package pu_riscv_pfpu32_addsub_pkg;

  //////////////////////////////////////////////////////////////////////////////
  // Functions
  //////////////////////////////////////////////////////////////////////////////
  // Collapse all discarded bits into the sticky bit, including very large shifts.
  function automatic [127:0] fp_shift_jam(
  // Align the magnitude and retain sticky information.
                                          input logic [127:0] magnitude,  // Unsigned significand to align.
                                          input integer distance);
    ////////////////////////////////////////////////////////////////////////////
    // Variables
    ////////////////////////////////////////////////////////////////////////////
    // Bit zero includes all bits shifted out of range.
    logic [127:0] shifted;
    begin
      //////////////////////////////////////////////////////////////////////////
      // Body
      //////////////////////////////////////////////////////////////////////////
      if (distance >= 128) begin
        shifted = {127'b0, |magnitude};
      end else if (distance > 0) begin
        shifted    = magnitude >> distance;
        shifted[0] = shifted[0] | (|(magnitude << (128 - distance)));
      end else begin
        shifted = magnitude;
      end
      fp_shift_jam = shifted;
    end
  endfunction
endpackage
