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
//              AHB to AXI bridge support                                     //
//              UVM verification                                              //
//                                                                            //
////////////////////////////////////////////////////////////////////////////////

// SPDX-License-Identifier: MIT
////////////////////////////////////////////////////////////////////////////////
// Author(s):
//   PU-RISCV contributors

// Include inside the testbench module so each instance uses its own XLEN and pins.
////////////////////////////////////////////////////////////////////////////////
// Classes
////////////////////////////////////////////////////////////////////////////////
// The driver receives only pin stimulus, never reference values.
class riscv_ahb2axi_item extends uvm_sequence_item;
  `uvm_object_utils(riscv_ahb2axi_item)
  // Carry only the physical drive vector.
  drive_t stimulus;

  //////////////////////////////////////////////////////////////////////////////
  // Functions
  //////////////////////////////////////////////////////////////////////////////
  // Construct the UVM object using its factory name.
  function new(string name = "item");  // Instance name registered with UVM.
    super.new(name);
  endfunction
endclass

// Predictions and monitor snapshots are separate objects in cycle order.
class riscv_ahb2axi_record extends uvm_object;
  `uvm_object_utils(riscv_ahb2axi_record)
  // Keep the inputs, expected output mask and cycle index together.
  drive_t inputs;
  sample_t values;
  sample_t mask;
  int unsigned cycle_id;

  //////////////////////////////////////////////////////////////////////////////
  // Functions
  //////////////////////////////////////////////////////////////////////////////
  // Construct the UVM object using its factory name.
  function new(string name = "record");  // Instance name registered with UVM.
    super.new(name);
  endfunction
endclass

// Translate directed cases into cycle transactions and independently masked pin checks.
class riscv_ahb2axi_sequence extends uvm_sequence #(riscv_ahb2axi_item);
  `uvm_object_utils(riscv_ahb2axi_sequence)
  // Publish a reference for each generated cycle.
  uvm_tlm_analysis_fifo #(riscv_ahb2axi_record)              predictions;
  // Update individual pins and pack only complete cycles to avoid partial
  // writes to packed class properties changing adjacent pins in XSim.
  logic                                                      stimulus_rst_l;
  logic                                                      stimulus_scan_mode;
  logic                                                      stimulus_bus_clk_en;
  logic                                                      stimulus_axi4_aw_ready;
  logic                                                      stimulus_axi4_ar_ready;
  logic                                                      stimulus_axi4_w_ready;
  logic                                         [       9:0] stimulus_axi4_r_id;
  logic                                         [XLEN - 1:0] stimulus_axi4_r_data;
  logic                                         [       1:0] stimulus_axi4_r_resp;
  logic                                                      stimulus_axi4_r_last;
  logic                                         [       9:0] stimulus_axi4_r_user;
  logic                                                      stimulus_axi4_r_valid;
  logic                                         [       9:0] stimulus_axi4_b_id;
  logic                                         [       1:0] stimulus_axi4_b_resp;
  logic                                         [       9:0] stimulus_axi4_b_user;
  logic                                                      stimulus_axi4_b_valid;
  logic                                                      stimulus_ahb4_hsel;
  logic                                         [XLEN - 1:0] stimulus_ahb4_haddr;
  logic                                         [XLEN - 1:0] stimulus_ahb4_hwdata;
  logic                                                      stimulus_ahb4_hwrite;
  logic                                         [       2:0] stimulus_ahb4_hsize;
  logic                                         [       2:0] stimulus_ahb4_hburst;
  logic                                         [       3:0] stimulus_ahb4_hprot;
  logic                                         [       1:0] stimulus_ahb4_htrans;
  logic                                                      stimulus_ahb4_hmastlock;
  logic                                                      stimulus_ahb4_hreadyin;

  logic [        9:0] reference_data_axi4_aw_id;  // Expected pin values for the current replay cycle.
  logic [ XLEN - 1:0] reference_data_axi4_aw_addr;
  logic [        7:0] reference_data_axi4_aw_len;
  logic [        2:0] reference_data_axi4_aw_size;
  logic [        1:0] reference_data_axi4_aw_burst;
  logic               reference_data_axi4_aw_lock;
  logic [        3:0] reference_data_axi4_aw_cache;
  logic [        2:0] reference_data_axi4_aw_prot;
  logic [        3:0] reference_data_axi4_aw_qos;
  logic [        3:0] reference_data_axi4_aw_region;
  logic [        9:0] reference_data_axi4_aw_user;
  logic               reference_data_axi4_aw_valid;
  logic [        9:0] reference_data_axi4_ar_id;
  logic [ XLEN - 1:0] reference_data_axi4_ar_addr;
  logic [        7:0] reference_data_axi4_ar_len;
  logic [        2:0] reference_data_axi4_ar_size;
  logic [        1:0] reference_data_axi4_ar_burst;
  logic               reference_data_axi4_ar_lock;
  logic [        3:0] reference_data_axi4_ar_cache;
  logic [        2:0] reference_data_axi4_ar_prot;
  logic [        3:0] reference_data_axi4_ar_qos;
  logic [        3:0] reference_data_axi4_ar_region;
  logic [        9:0] reference_data_axi4_ar_user;
  logic               reference_data_axi4_ar_valid;
  logic [ XLEN - 1:0] reference_data_axi4_w_data;
  logic [LANES - 1:0] reference_data_axi4_w_strb;
  logic               reference_data_axi4_w_last;
  logic [        9:0] reference_data_axi4_w_user;
  logic               reference_data_axi4_w_valid;
  logic               reference_data_axi4_r_ready;
  logic               reference_data_axi4_b_ready;
  logic [ XLEN - 1:0] reference_data_ahb4_hrdata;
  logic               reference_data_ahb4_hreadyout;
  logic               reference_data_ahb4_hresp;

  logic        [        9:0] compare_mask_axi4_aw_id;  // Mask only fields that are meaningful for this response.
  logic        [ XLEN - 1:0] compare_mask_axi4_aw_addr;
  logic        [        7:0] compare_mask_axi4_aw_len;
  logic        [        2:0] compare_mask_axi4_aw_size;
  logic        [        1:0] compare_mask_axi4_aw_burst;
  logic                      compare_mask_axi4_aw_lock;
  logic        [        3:0] compare_mask_axi4_aw_cache;
  logic        [        2:0] compare_mask_axi4_aw_prot;
  logic        [        3:0] compare_mask_axi4_aw_qos;
  logic        [        3:0] compare_mask_axi4_aw_region;
  logic        [        9:0] compare_mask_axi4_aw_user;
  logic                      compare_mask_axi4_aw_valid;
  logic        [        9:0] compare_mask_axi4_ar_id;
  logic        [ XLEN - 1:0] compare_mask_axi4_ar_addr;
  logic        [        7:0] compare_mask_axi4_ar_len;
  logic        [        2:0] compare_mask_axi4_ar_size;
  logic        [        1:0] compare_mask_axi4_ar_burst;
  logic                      compare_mask_axi4_ar_lock;
  logic        [        3:0] compare_mask_axi4_ar_cache;
  logic        [        2:0] compare_mask_axi4_ar_prot;
  logic        [        3:0] compare_mask_axi4_ar_qos;
  logic        [        3:0] compare_mask_axi4_ar_region;
  logic        [        9:0] compare_mask_axi4_ar_user;
  logic                      compare_mask_axi4_ar_valid;
  logic        [ XLEN - 1:0] compare_mask_axi4_w_data;
  logic        [LANES - 1:0] compare_mask_axi4_w_strb;
  logic                      compare_mask_axi4_w_last;
  logic        [        9:0] compare_mask_axi4_w_user;
  logic                      compare_mask_axi4_w_valid;
  logic                      compare_mask_axi4_r_ready;
  logic                      compare_mask_axi4_b_ready;
  logic        [ XLEN - 1:0] compare_mask_ahb4_hrdata;
  logic                      compare_mask_ahb4_hreadyout;
  logic                      compare_mask_ahb4_hresp;
  int unsigned               issued;  // Track the number of requests issued by the sequence.

  //////////////////////////////////////////////////////////////////////////////
  // Functions
  //////////////////////////////////////////////////////////////////////////////
  // Construct the UVM object using its factory name.
  function new(string name = "directed");  // Instance name registered with UVM.
    super.new(name);
  endfunction

  // Clear the next expectation without disturbing held input values.
  function void clear_prediction();
    {
    // AXI write address channel reference values.
    reference_data_axi4_aw_id, reference_data_axi4_aw_addr, reference_data_axi4_aw_len, reference_data_axi4_aw_size,
      reference_data_axi4_aw_burst, reference_data_axi4_aw_lock, reference_data_axi4_aw_cache,
      reference_data_axi4_aw_prot, reference_data_axi4_aw_qos, reference_data_axi4_aw_region,
      reference_data_axi4_aw_user, reference_data_axi4_aw_valid,
    // AXI read address channel reference values.
    reference_data_axi4_ar_id, reference_data_axi4_ar_addr, reference_data_axi4_ar_len, reference_data_axi4_ar_size,
      reference_data_axi4_ar_burst, reference_data_axi4_ar_lock, reference_data_axi4_ar_cache,
      reference_data_axi4_ar_prot, reference_data_axi4_ar_qos, reference_data_axi4_ar_region,
      reference_data_axi4_ar_user, reference_data_axi4_ar_valid,
    // AXI write data channel reference values.
    reference_data_axi4_w_data, reference_data_axi4_w_strb, reference_data_axi4_w_last, reference_data_axi4_w_user,
      reference_data_axi4_w_valid, reference_data_axi4_r_ready, reference_data_axi4_b_ready, reference_data_ahb4_hrdata,
      reference_data_ahb4_hreadyout, reference_data_ahb4_hresp} = '0;
    {
    // AXI write address channel comparison mask.
    compare_mask_axi4_aw_id, compare_mask_axi4_aw_addr, compare_mask_axi4_aw_len, compare_mask_axi4_aw_size,
      compare_mask_axi4_aw_burst, compare_mask_axi4_aw_lock, compare_mask_axi4_aw_cache, compare_mask_axi4_aw_prot,
      compare_mask_axi4_aw_qos, compare_mask_axi4_aw_region, compare_mask_axi4_aw_user, compare_mask_axi4_aw_valid,
    // AXI read address channel comparison mask.
    compare_mask_axi4_ar_id, compare_mask_axi4_ar_addr, compare_mask_axi4_ar_len, compare_mask_axi4_ar_size,
      compare_mask_axi4_ar_burst, compare_mask_axi4_ar_lock, compare_mask_axi4_ar_cache, compare_mask_axi4_ar_prot,
      compare_mask_axi4_ar_qos, compare_mask_axi4_ar_region, compare_mask_axi4_ar_user, compare_mask_axi4_ar_valid,
    // AXI write data channel comparison mask.
    compare_mask_axi4_w_data, compare_mask_axi4_w_strb, compare_mask_axi4_w_last, compare_mask_axi4_w_user,
      compare_mask_axi4_w_valid, compare_mask_axi4_r_ready, compare_mask_axi4_b_ready, compare_mask_ahb4_hrdata,
      compare_mask_ahb4_hreadyout, compare_mask_ahb4_hresp} = '0;
  endfunction

  //////////////////////////////////////////////////////////////////////////////
  // Tasks
  //////////////////////////////////////////////////////////////////////////////
  // Publish the expected response before the driver can launch its input vector.
  task tick();
    riscv_ahb2axi_item   stimulus_item;
    riscv_ahb2axi_record prediction;
    stimulus_item = riscv_ahb2axi_item::type_id::create("stimulus_item");
    prediction    = riscv_ahb2axi_record::type_id::create("prediction");
    start_item(stimulus_item);
    issued++;
    prediction.cycle_id = issued;
    prediction.inputs = {
      stimulus_rst_l,
      stimulus_scan_mode,
      stimulus_bus_clk_en,
      stimulus_axi4_aw_ready,
      stimulus_axi4_ar_ready,
      stimulus_axi4_w_ready,
      // AXI read response channel stimulus.
      stimulus_axi4_r_id,
      stimulus_axi4_r_data,
      stimulus_axi4_r_resp,
      stimulus_axi4_r_last,
      stimulus_axi4_r_user,
      stimulus_axi4_r_valid,
      // AXI write response channel stimulus.
      stimulus_axi4_b_id,
      stimulus_axi4_b_resp,
      stimulus_axi4_b_user,
      stimulus_axi4_b_valid,
      stimulus_ahb4_hsel,
      stimulus_ahb4_haddr,
      stimulus_ahb4_hwdata,
      stimulus_ahb4_hwrite,
      stimulus_ahb4_hsize,
      stimulus_ahb4_hburst,
      stimulus_ahb4_hprot,
      stimulus_ahb4_htrans,
      stimulus_ahb4_hmastlock,
      stimulus_ahb4_hreadyin
    };
    prediction.values = {
      // AXI write address channel reference values.
      reference_data_axi4_aw_id,
      reference_data_axi4_aw_addr,
      reference_data_axi4_aw_len,
      reference_data_axi4_aw_size,
      reference_data_axi4_aw_burst,
      reference_data_axi4_aw_lock,
      reference_data_axi4_aw_cache,
      reference_data_axi4_aw_prot,
      reference_data_axi4_aw_qos,
      reference_data_axi4_aw_region,
      reference_data_axi4_aw_user,
      reference_data_axi4_aw_valid,
      // AXI read address channel reference values.
      reference_data_axi4_ar_id,
      reference_data_axi4_ar_addr,
      reference_data_axi4_ar_len,
      reference_data_axi4_ar_size,
      reference_data_axi4_ar_burst,
      reference_data_axi4_ar_lock,
      reference_data_axi4_ar_cache,
      reference_data_axi4_ar_prot,
      reference_data_axi4_ar_qos,
      reference_data_axi4_ar_region,
      reference_data_axi4_ar_user,
      reference_data_axi4_ar_valid,
      // AXI write data channel reference values.
      reference_data_axi4_w_data,
      reference_data_axi4_w_strb,
      reference_data_axi4_w_last,
      reference_data_axi4_w_user,
      reference_data_axi4_w_valid,
      reference_data_axi4_r_ready,
      reference_data_axi4_b_ready,
      reference_data_ahb4_hrdata,
      reference_data_ahb4_hreadyout,
      reference_data_ahb4_hresp
    };
    prediction.mask = {
      // AXI write address channel comparison mask.
      compare_mask_axi4_aw_id,
      compare_mask_axi4_aw_addr,
      compare_mask_axi4_aw_len,
      compare_mask_axi4_aw_size,
      compare_mask_axi4_aw_burst,
      compare_mask_axi4_aw_lock,
      compare_mask_axi4_aw_cache,
      compare_mask_axi4_aw_prot,
      compare_mask_axi4_aw_qos,
      compare_mask_axi4_aw_region,
      compare_mask_axi4_aw_user,
      compare_mask_axi4_aw_valid,
      // AXI read address channel comparison mask.
      compare_mask_axi4_ar_id,
      compare_mask_axi4_ar_addr,
      compare_mask_axi4_ar_len,
      compare_mask_axi4_ar_size,
      compare_mask_axi4_ar_burst,
      compare_mask_axi4_ar_lock,
      compare_mask_axi4_ar_cache,
      compare_mask_axi4_ar_prot,
      compare_mask_axi4_ar_qos,
      compare_mask_axi4_ar_region,
      compare_mask_axi4_ar_user,
      compare_mask_axi4_ar_valid,
      // AXI write data channel comparison mask.
      compare_mask_axi4_w_data,
      compare_mask_axi4_w_strb,
      compare_mask_axi4_w_last,
      compare_mask_axi4_w_user,
      compare_mask_axi4_w_valid,
      compare_mask_axi4_r_ready,
      compare_mask_axi4_b_ready,
      compare_mask_ahb4_hrdata,
      compare_mask_ahb4_hreadyout,
      compare_mask_ahb4_hresp
    };
    predictions.write(prediction);
    stimulus_item.stimulus = prediction.inputs;
    finish_item(stimulus_item);
    clear_prediction();
  endtask

  task automatic transfer(input logic write_en,  // Set for writes and clear for reads.
                          input logic failed,  // Inject a downstream error response.
                          input logic partial);  // Select just the most significant byte lane.
    // Derive enabled bytes independently of the outgoing bus mask.
    logic [LANES - 1:0] mask;
    logic [ XLEN - 1:0] address;
    logic [        2:0] size_code;
    mask      = ALL_LANES;
    address   = TEST_ADDR;
    size_code = FULL_SIZE;
    if (partial) begin
      mask      = LAST_LANE;
      address   = LAST_ADDR;
      size_code = 3'd0;
    end
    // Issue the upstream request with a nonzero tag where supported.
    stimulus_ahb4_hsel            = 1'b1;
    stimulus_ahb4_haddr           = address;
    stimulus_ahb4_hwrite          = write_en;
    stimulus_ahb4_htrans          = 2'd2;
    stimulus_ahb4_hsize           = size_code;
    stimulus_ahb4_hprot           = 4'd1;
    reference_data_ahb4_hreadyout = 1'b1;
    compare_mask_ahb4_hreadyout   = '1;
    tick();
    stimulus_ahb4_hsel     = 1'b0;
    stimulus_ahb4_htrans   = 2'd0;
    stimulus_ahb4_hreadyin = 1'b0;
    if (write_en) begin
      stimulus_ahb4_hwdata = WRITE_DATA;
      tick();
    end
    // Check payload and control on consecutive cycles under backpressure.
    if (write_en) begin
      repeat (2) begin
        reference_data_ahb4_hreadyout = 1'b0;
        compare_mask_ahb4_hreadyout   = '1;
        reference_data_axi4_aw_valid  = 1'b1;
        compare_mask_axi4_aw_valid    = '1;
        reference_data_axi4_aw_id     = 10'd0;
        compare_mask_axi4_aw_id       = '1;
        reference_data_axi4_aw_len    = 8'd0;
        compare_mask_axi4_aw_len      = '1;
        reference_data_axi4_aw_addr   = address;
        compare_mask_axi4_aw_addr     = '1;
        reference_data_axi4_aw_size   = size_code;
        compare_mask_axi4_aw_size     = '1;
        reference_data_axi4_w_valid   = 1'b1;
        compare_mask_axi4_w_valid     = '1;
        reference_data_axi4_w_data    = WRITE_DATA;
        compare_mask_axi4_w_data      = '1;
        reference_data_axi4_w_strb    = mask;
        compare_mask_axi4_w_strb      = '1;
        reference_data_axi4_w_last    = 1'b1;
        compare_mask_axi4_w_last      = '1;
        reference_data_axi4_b_ready   = 1'b0;
        compare_mask_axi4_b_ready     = '1;
        tick();
      end
      stimulus_axi4_aw_ready = 1'b1;
      tick();
      stimulus_axi4_aw_ready       = 1'b0;
      reference_data_axi4_aw_valid = 1'b0;
      compare_mask_axi4_aw_valid   = '1;
      reference_data_axi4_w_valid  = 1'b1;
      compare_mask_axi4_w_valid    = '1;
      reference_data_axi4_w_data   = WRITE_DATA;
      compare_mask_axi4_w_data     = '1;
      reference_data_axi4_w_strb   = mask;
      compare_mask_axi4_w_strb     = '1;
      reference_data_axi4_b_ready  = 1'b0;
      compare_mask_axi4_b_ready    = '1;
      stimulus_axi4_w_ready        = 1'b1;
      tick();
      stimulus_axi4_w_ready       = 1'b0;
      reference_data_axi4_w_valid = 1'b0;
      compare_mask_axi4_w_valid   = '1;
      reference_data_axi4_b_ready = 1'b1;
      compare_mask_axi4_b_ready   = '1;
      stimulus_axi4_b_valid       = 1'b1;
      stimulus_axi4_b_resp        = (failed ? AXI4_DECERR : AXI4_OKAY);
      tick();
      stimulus_axi4_b_valid = 1'b0;
    end else begin
      repeat (2) begin
        reference_data_ahb4_hreadyout = 1'b0;
        compare_mask_ahb4_hreadyout   = '1;
        reference_data_axi4_ar_valid  = 1'b1;
        compare_mask_axi4_ar_valid    = '1;
        reference_data_axi4_ar_addr   = address;
        compare_mask_axi4_ar_addr     = '1;
        reference_data_axi4_ar_size   = size_code;
        compare_mask_axi4_ar_size     = '1;
        reference_data_axi4_ar_id     = 10'd0;
        compare_mask_axi4_ar_id       = '1;
        reference_data_axi4_ar_len    = 8'd0;
        compare_mask_axi4_ar_len      = '1;
        tick();
      end
      stimulus_axi4_ar_ready = 1'b1;
      tick();
      stimulus_axi4_ar_ready       = 1'b0;
      reference_data_axi4_ar_valid = 1'b0;
      compare_mask_axi4_ar_valid   = '1;
      reference_data_axi4_r_ready  = 1'b1;
      compare_mask_axi4_r_ready    = '1;
      stimulus_axi4_r_valid        = 1'b1;
      stimulus_axi4_r_data         = READ_DATA;
      stimulus_axi4_r_last         = 1'b1;
      stimulus_axi4_r_resp         = (failed ? AXI4_DECERR : AXI4_OKAY);
      tick();
      stimulus_axi4_r_valid = 1'b0;
    end
    // Check response identity, data and error propagation before consuming it.
    if (failed) begin
      reference_data_ahb4_hreadyout = 1'b0;
      compare_mask_ahb4_hreadyout   = '1;
      reference_data_ahb4_hresp     = 1'b1;
      compare_mask_ahb4_hresp       = '1;
      tick();
    end
    reference_data_ahb4_hreadyout = 1'b1;
    compare_mask_ahb4_hreadyout   = '1;
    reference_data_ahb4_hresp     = failed;
    compare_mask_ahb4_hresp       = '1;
    stimulus_ahb4_hreadyin        = 1'b1;
    if (!write_en && !failed) begin
      reference_data_ahb4_hrdata = READ_DATA;
      compare_mask_ahb4_hrdata   = '1;
    end
    tick();
    reference_data_ahb4_hreadyout = 1'b1;
    compare_mask_ahb4_hreadyout   = '1;
    reference_data_ahb4_hresp     = 1'b0;
    compare_mask_ahb4_hresp       = '1;
    reference_data_axi4_aw_valid  = 1'b0;
    compare_mask_axi4_aw_valid    = '1;
    reference_data_axi4_w_valid   = 1'b0;
    compare_mask_axi4_w_valid     = '1;
    reference_data_axi4_ar_valid  = 1'b0;
    compare_mask_axi4_ar_valid    = '1;
  endtask

  // All vectors are deterministic. Do not initialize predictor state from DUT outputs.
  virtual task body();
    {stimulus_rst_l, stimulus_scan_mode, stimulus_bus_clk_en, stimulus_axi4_aw_ready, stimulus_axi4_ar_ready,
     stimulus_axi4_w_ready,
    // AXI read response channel stimulus.
    stimulus_axi4_r_id, stimulus_axi4_r_data, stimulus_axi4_r_resp, stimulus_axi4_r_last, stimulus_axi4_r_user,
      stimulus_axi4_r_valid,
    // AXI write response channel stimulus.
    stimulus_axi4_b_id, stimulus_axi4_b_resp, stimulus_axi4_b_user, stimulus_axi4_b_valid, stimulus_ahb4_hsel,
      stimulus_ahb4_haddr, stimulus_ahb4_hwdata, stimulus_ahb4_hwrite, stimulus_ahb4_hsize, stimulus_ahb4_hburst,
      stimulus_ahb4_hprot, stimulus_ahb4_htrans, stimulus_ahb4_hmastlock, stimulus_ahb4_hreadyin} = '0;
    clear_prediction();
    stimulus_bus_clk_en    = 1'b1;
    stimulus_ahb4_hreadyin = 1'b1;
    // Keep active-low reset asserted across both edges.
    tick();
    tick();
    stimulus_rst_l = 1'b1;
    tick();
    // Full read and write, top byte write, failed read and failed write.
    transfer(1'b0, 1'b0, 1'b0);
    transfer(1'b1, 1'b0, 1'b0);
    transfer(1'b1, 1'b0, 1'b1);
    transfer(1'b0, 1'b1, 1'b0);
    transfer(1'b1, 1'b1, 1'b0);
    tick();
  endtask
endclass

// Apply new inputs only while the clock is low and acknowledge after the sample edge.
class riscv_ahb2axi_driver extends uvm_driver #(riscv_ahb2axi_item);
  `uvm_component_utils(riscv_ahb2axi_driver)
  // Drive the virtual interface obtained during build.
  pins_t vif;

  //////////////////////////////////////////////////////////////////////////////
  // Functions
  //////////////////////////////////////////////////////////////////////////////
  // Construct the UVM object using its factory name.
  function new(input string name,  // Factory instance name.
               input uvm_component parent  // Hierarchy owner.
                 );
    super.new(name, parent);
  endfunction

  // Resolve component bindings during the UVM build phase.
  virtual function void build_phase(uvm_phase phase);  // Current UVM scheduler phase.
    super.build_phase(phase);
    if (!uvm_config_db#(pins_t)::get(this, "", "pins", vif)) begin
      `uvm_fatal("CONFIG", "Missing driver interface")
    end
  endfunction

  //////////////////////////////////////////////////////////////////////////////
  // Tasks
  //////////////////////////////////////////////////////////////////////////////
  // Execute the component throughout the UVM run phase.
  virtual task run_phase(uvm_phase phase);
    riscv_ahb2axi_item transfer;
    forever begin
      seq_item_port.get_next_item(transfer);
      vif.drive = transfer.stimulus;
      @(negedge vif.clk);
      seq_item_port.item_done();
    end
  endtask
endclass

// Sample every active edge, including reset, idle, wait cycles and response drain.
class riscv_ahb2axi_monitor extends uvm_monitor;
  `uvm_component_utils(riscv_ahb2axi_monitor)
  // Publish sampled pin data through the analysis port.
  uvm_analysis_port #(riscv_ahb2axi_record) observations;
  pins_t vif;
  int unsigned observed_cycles;

  //////////////////////////////////////////////////////////////////////////////
  // Functions
  //////////////////////////////////////////////////////////////////////////////
  // Construct the UVM object using its factory name.
  function new(input string name,  // Factory instance name.
               input uvm_component parent  // Hierarchy owner.
                 );
    super.new(name, parent);
    observations = new("observations", this);
  endfunction

  // Resolve component bindings during the UVM build phase.
  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(pins_t)::get(this, "", "pins", vif)) begin
      `uvm_fatal("CONFIG", "Missing monitor interface")
    end
  endfunction

  //////////////////////////////////////////////////////////////////////////////
  // Tasks
  //////////////////////////////////////////////////////////////////////////////
  // Execute the component throughout the UVM run phase.
  virtual task run_phase(uvm_phase phase);
    riscv_ahb2axi_record snapshot;
    forever begin
      @(posedge vif.clk);

      snapshot = riscv_ahb2axi_record::type_id::create("snapshot");
      observed_cycles++;
      snapshot.cycle_id = observed_cycles;
      snapshot.inputs   = vif.drive;
      snapshot.values   = vif.observed;
      observations.write(snapshot);
    end
  endtask
endclass

// Consume each prediction once. A missing, extra or reordered cycle cannot pass.
class riscv_ahb2axi_scoreboard extends uvm_scoreboard;
  `uvm_component_utils(riscv_ahb2axi_scoreboard)
  // Compare observed cycles against the predicted transaction stream.
  uvm_analysis_imp #(riscv_ahb2axi_record, riscv_ahb2axi_scoreboard) observed;
  uvm_tlm_analysis_fifo #(riscv_ahb2axi_record) predictions;
  int unsigned checked_cycles;
  int unsigned completed;
  bit outstanding;
  //////////////////////////////////////////////////////////////////////////////
  // Functions
  //////////////////////////////////////////////////////////////////////////////
  // Construct the UVM object using its factory name.
  function new(input string name,  // Factory instance name.
               input uvm_component parent  // Hierarchy owner.
                 );
    super.new(name, parent);
    observed    = new("observed", this);
    predictions = new("predictions", this);
  endfunction

  // Consume the next expected cycle and compare the selected outputs.
  virtual function void write(riscv_ahb2axi_record snap);
    riscv_ahb2axi_record prediction;
    if (!predictions.try_get(prediction)) begin
      `uvm_fatal("EXTRA", "Unexpected pin sample")
      return;
    end
    checked_cycles++;
    if (prediction.cycle_id != snap.cycle_id || snap.inputs !== prediction.inputs || $isunknown(snap.inputs)) begin
      `uvm_fatal("REPLAY", $sformatf("Input mismatch on cycle %0d", snap.cycle_id))
    end
    // Count only completed source-side transfers, including rejected requests.
    if (outstanding && snap.values.ahb4_hreadyout) begin
      completed++;
      outstanding = 1'b0;
    end
    // Address acknowledgement and the response are separate AHB phases.
    if (snap.inputs.ahb4_hsel && snap.inputs.ahb4_htrans[1] && snap.inputs.ahb4_hreadyin &&
        snap.values.ahb4_hreadyout) begin
      outstanding = 1'b1;
    end
    if ((snap.values & prediction.mask) !== (prediction.values & prediction.mask)) begin
      `uvm_fatal("PINS", $sformatf("Cycle %0d observed=%h expected=%h mask=%h", snap.cycle_id, snap.values,
                                   prediction.values, prediction.mask))
    end
  endfunction
endclass

// A passive agent contains no sequencer or pin driver.
class riscv_ahb2axi_agent extends uvm_agent;
  `uvm_component_utils(riscv_ahb2axi_agent)
  // Keep the driver and sequencer optional in passive mode.
  riscv_ahb2axi_driver driver;
  riscv_ahb2axi_monitor observer;
  uvm_sequencer #(riscv_ahb2axi_item) sequencer;

  //////////////////////////////////////////////////////////////////////////////
  // Functions
  //////////////////////////////////////////////////////////////////////////////
  // Construct the UVM object using its factory name.
  function new(input string name,  // Factory instance name.
               input uvm_component parent  // Hierarchy owner.
                 );
    super.new(name, parent);
  endfunction

  // Resolve component bindings during the UVM build phase.
  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    observer = riscv_ahb2axi_monitor::type_id::create("observer", this);
    if (get_is_active() == UVM_ACTIVE) begin
      driver    = riscv_ahb2axi_driver::type_id::create("driver", this);
      sequencer = uvm_sequencer#(riscv_ahb2axi_item)::type_id::create("sequencer", this);
    end
  endfunction

  // Connect the transaction paths after building the child components.
  virtual function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    if (get_is_active() == UVM_ACTIVE) begin
      driver.seq_item_port.connect(sequencer.seq_item_export);
    end
  endfunction
endclass

// Route the monitor's analysis stream directly into the scoreboard.
class riscv_ahb2axi_env extends uvm_env;
  `uvm_component_utils(riscv_ahb2axi_env)
  // Connect the local agent to its scoreboard.
  riscv_ahb2axi_agent agent;
  riscv_ahb2axi_scoreboard scoreboard;

  //////////////////////////////////////////////////////////////////////////////
  // Functions
  //////////////////////////////////////////////////////////////////////////////
  // Construct the UVM object using its factory name.
  function new(input string name,  // Factory instance name.
               input uvm_component parent  // Hierarchy owner.
                 );
    super.new(name, parent);
  endfunction

  // Resolve component bindings during the UVM build phase.
  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    agent      = riscv_ahb2axi_agent::type_id::create("agent", this);
    scoreboard = riscv_ahb2axi_scoreboard::type_id::create("scoreboard", this);
  endfunction

  // Connect the transaction paths after building the child components.
  virtual function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    agent.observer.observations.connect(scoreboard.observed);
  endfunction
endclass

// Hold the objection until all accepted observations have been compared.
class riscv_ahb2axi_test extends uvm_test;
  `uvm_component_utils(riscv_ahb2axi_test)
  // Own the component environment for this test.
  riscv_ahb2axi_env env;

  //////////////////////////////////////////////////////////////////////////////
  // Functions
  //////////////////////////////////////////////////////////////////////////////
  // Construct the UVM object using its factory name.
  function new(input string name,  // Factory instance name.
               input uvm_component parent  // Hierarchy owner.
                 );
    super.new(name, parent);
  endfunction

  // Resolve component bindings during the UVM build phase.
  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    env = riscv_ahb2axi_env::type_id::create("env", this);
  endfunction

  //////////////////////////////////////////////////////////////////////////////
  // Tasks
  //////////////////////////////////////////////////////////////////////////////
  // Execute the component throughout the UVM run phase.
  virtual task run_phase(uvm_phase phase);
    riscv_ahb2axi_sequence directed;
    phase.raise_objection(this);
    directed             = riscv_ahb2axi_sequence::type_id::create("directed");
    directed.predictions = env.scoreboard.predictions;

    directed.start(env.agent.sequencer);
    if (!env.scoreboard.predictions.is_empty() || env.scoreboard.checked_cycles != directed.issued ||
        env.scoreboard.completed != REQUIRED || directed.issued == 0) begin
      `uvm_fatal("DRAIN", $sformatf("Checked %0d of %0d cycles, completed %0d of %0d cases",
                                    env.scoreboard.checked_cycles, directed.issued, env.scoreboard.completed, REQUIRED))
    end
    phase.drop_objection(this);
  endtask

  //////////////////////////////////////////////////////////////////////////////
  // Functions
  //////////////////////////////////////////////////////////////////////////////
  // Report the final comparison count after traffic has stopped.
  virtual function void report_phase(uvm_phase phase);
    uvm_report_server reports;
    super.report_phase(phase);
    reports = uvm_report_server::get_server();
    if (reports.get_severity_count(
        UVM_ERROR
      ) == 0 && reports.get_severity_count(
        UVM_FATAL
      ) == 0 && env.scoreboard.completed == REQUIRED) begin
      $display("PASS riscv_ahb2axi_testbench XLEN=%0d transactions=%0d", XLEN, env.scoreboard.completed);
    end
  endfunction
endclass
