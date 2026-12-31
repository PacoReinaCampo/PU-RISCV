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
--              MPSoC-RISCV CPU                                               --
--              Core - Correlating Branch Prediction Unit                     --
--                                                                            --
--------------------------------------------------------------------------------

-- Copyright (c) 2017-2018 by the author(s)
--
-- Permission is hereby granted, free of charge, to any person obtaining a copy
-- of this software and associated documentation files (the "Software"), to deal
-- in the Software without restriction, including without limitation the rights
-- to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
-- copies of the Software, and to permit persons to whom the Software is
-- furnished to do so, subject to the following conditions:
--
-- The above copyright notice and this permission notice shall be included in
-- all copies or substantial portions of the Software.
--
-- THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
-- IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
-- FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
-- AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
-- LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
-- OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
-- THE SOFTWARE.
--
--------------------------------------------------------------------------------
-- Author(s):
--   Paco Reina Campo <pacoreinacampo@queenfield.tech>

library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;

-- Branch prediction storage and update logic.
entity pu_riscv_bp is
  generic (
    -- Processor word size and interface dimensions.
    XLEN : integer := 64;

    -- Branch prediction configuration.
    HAS_BPU : std_logic := '1';

    -- Branch history and prediction table dimensions.
    BP_GLOBAL_BITS    : integer := 2;
    BP_LOCAL_BITS     : integer := 10;
    BP_LOCAL_BITS_LSB : integer := 2;

    -- Implementation technology selection.
    TECHNOLOGY : string := "GENERIC";

    -- Simulation handling for unknown values.
    AVOID_X : std_logic := '0';

    -- Startup addresses and processor configuration.
    PC_INIT  : std_logic_vector(63 downto 0) := X"0000000080000000";
    KEY_BITS : natural                       := 0
  );
  port (
    -- Reset and clock connections.
    rst_ni : in    std_logic;
    clk_i  : in    std_logic;

    -- Read side
    id_stall_i      : in    std_logic;
    if_parcel_pc_i  : in    std_logic_vector(XLEN - 1 downto 0);
    bp_bp_predict_o : out   std_logic_vector(KEY_BITS + 1 downto 0);

    -- Write side
    ex_pc_i         : in    std_logic_vector(XLEN - 1 downto 0);
    bu_bp_history_i : in    std_logic_vector(BP_GLOBAL_BITS - 1 downto 0); -- branch history
    bu_bp_predict_i : in    std_logic_vector(KEY_BITS + 1 downto 0);       -- prediction bits for branch
    bu_bp_btaken_i  : in    std_logic;
    bu_bp_update_i  : in    std_logic
  );
end pu_riscv_bp;

-- Align the delayed fetch address with prediction table data.
architecture rtl of pu_riscv_bp is
  ------------------------------------------------------------------------------
  -- Components
  ------------------------------------------------------------------------------
  component pu_riscv_ram_1r1w
    generic (
      -- Address and data widths.
      ABITS      : integer := 10;
      DBITS      : integer := 32;
      TECHNOLOGY : string  := "GENERIC"
    );
    port (
      -- Reset and clock connections.
      rst_ni : in    std_logic;
      clk_i  : in    std_logic;

      -- Write address and payload.
      waddr_i : in    std_logic_vector(ABITS - 1 downto 0);
      din_i   : in    std_logic_vector(DBITS - 1 downto 0);
      we_i    : in    std_logic;
      be_i    : in    std_logic_vector((DBITS + 7) / 8 - 1 downto 0);

      -- Read address and data.
      raddr_i : in    std_logic_vector(ABITS - 1 downto 0);
      re_i    : in    std_logic;
      dout_o  : out   std_logic_vector(DBITS - 1 downto 0)
    );
  end component;

  ------------------------------------------------------------------------------
  -- Constants
  ------------------------------------------------------------------------------
  -- Address field width.
  constant ADR_BITS     : integer := BP_GLOBAL_BITS + BP_LOCAL_BITS;
  constant MEMORY_DEPTH : integer := 2 ** ADR_BITS;

  ------------------------------------------------------------------------------
  -- Signals
  ------------------------------------------------------------------------------
  -- Prediction table address and data.
  signal radr : std_logic_vector(ADR_BITS - 1 downto 0);
  signal wadr : std_logic_vector(ADR_BITS - 1 downto 0);

  -- Fetch address aligned with prediction data.
  signal if_parcel_pc_dly : std_logic_vector(XLEN - 1 downto 0);

  -- Updated branch prediction.
  signal new_prediction : std_logic_vector(1 downto 0);
  signal old_prediction : std_logic_vector(1 downto 0);

  -- A newly reset predictor defaults to strongly not taken until trained.
  signal trained          : std_logic_vector(MEMORY_DEPTH - 1 downto 0);
  signal prediction_valid : std_logic;

begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  -- Align validity with the synchronous prediction RAM and mark updated entries.
  p_track_prediction : process (clk_i, rst_ni)
  begin
    if rst_ni = '0' then
      trained          <= (others => '0');
      prediction_valid <= '0';
    elsif rising_edge(clk_i) then
      -- An unresolved fetch address cannot select a trained entry.
      if is_x(radr) then
        prediction_valid <= '0';
      else
        prediction_valid <= trained(to_integer(unsigned(radr)));
      end if;
      if bu_bp_update_i = '1' then
        trained(to_integer(unsigned(wadr))) <= '1';
      end if;
    end if;
  end process p_track_prediction;

  -- On the rising edge of clk_i, delay parcel pc.
  p_delay_parcel_pc : process (clk_i, rst_ni)
  begin
    if (rst_ni = '0') then
      if_parcel_pc_dly <= PC_INIT(XLEN - 1 downto 0);
    elsif (rising_edge(clk_i)) then
      if (id_stall_i = '0') then
        if_parcel_pc_dly <= if_parcel_pc_i;
      end if;
    end if;
  end process p_delay_parcel_pc;

  radr <= (bu_bp_history_i & if_parcel_pc_dly(BP_LOCAL_BITS_LSB + BP_LOCAL_BITS - 1 downto BP_LOCAL_BITS_LSB))
          when (id_stall_i = '1') else (bu_bp_history_i & if_parcel_pc_i(BP_LOCAL_BITS_LSB + BP_LOCAL_BITS - 1 downto BP_LOCAL_BITS_LSB));
  -- Keep the lookup index aligned with the synchronous prediction RAM.
  gen_tagged_prediction : if gen_use_tag : KEY_BITS = ADR_BITS generate
    -- Capture the same lookup index as the prediction RAM.
    p_prediction_key : process (clk_i)
    begin
      if rising_edge(clk_i) then
        bp_bp_predict_o(KEY_BITS + 1 downto 2) <= radr;
      end if;
    end process p_prediction_key;

    wadr <= bu_bp_predict_i(KEY_BITS + 1 downto 2);
  -- Untagged callers reconstruct the write address from the resolved PC.
  else gen_reconstruct_index : generate
    wadr <= bu_bp_history_i & ex_pc_i(BP_LOCAL_BITS_LSB + BP_LOCAL_BITS - 1 downto BP_LOCAL_BITS_LSB);
  end generate gen_tagged_prediction;

  --  *  Calculate new prediction bits
  --  *
  --  *  00<-- >01<-- >11<-- >10

  new_prediction(0) <= bu_bp_predict_i(1) xor bu_bp_btaken_i;
  new_prediction(1) <= (bu_bp_predict_i(1) and not bu_bp_predict_i(0)) or (bu_bp_btaken_i and bu_bp_predict_i(0));

  -- Hookup 1R1W memory
  u_ram_1r1w : pu_riscv_ram_1r1w
    generic map (
      ABITS      => ADR_BITS,
      DBITS      => 2,
      TECHNOLOGY => TECHNOLOGY
    )
    port map (
      rst_ni => rst_ni,
      clk_i  => clk_i,

      -- Write side
      waddr_i => wadr,
      din_i   => new_prediction,
      we_i    => bu_bp_update_i,
      be_i    => std_logic_vector(to_unsigned(1, (2 + 7) / 8)),

      -- Read side
      raddr_i => radr,
      re_i    => '1',
      dout_o  => old_prediction
    );

  bp_bp_predict_o(1 downto 0) <= old_prediction when prediction_valid = '1' else "00";
end rtl;
