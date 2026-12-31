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
--              Bus interface unit                                            --
--              AMBA4 AHB-Lite Bus Interface                                  --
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
  use work.peripheral_ahb4_vhdl_pkg.all;
  use work.peripheral_biu_vhdl_pkg.all;
  use work.vhdl_pkg.all;

-- Translate processor BIU requests to AHB-Lite transfers and return completion status.

entity pu_riscv_biu2ahb4 is
  generic (
    -- Processor word width in bits.
    XLEN : integer := 64;
    PLEN : integer := 64
  );
  port (
    -- Rising bus clock and asynchronous active-low reset.
    hclk    : in    std_logic;
    hresetn : in    std_logic;

    -- AHB4 address and control.
    hsel      : out   std_logic;
    haddr     : out   std_logic_vector(PLEN - 1 downto 0);
    htrans    : out   std_logic_vector(1 downto 0);
    hwrite    : out   std_logic;
    hsize     : out   std_logic_vector(2 downto 0);
    hburst    : out   std_logic_vector(2 downto 0);
    hprot     : out   std_logic_vector(3 downto 0);
    hmastlock : out   std_logic;
    hready    : in    std_logic;
    -- AHB4 write data.
    hwdata : out   std_logic_vector(XLEN - 1 downto 0);
    -- AHB4 read data and response.
    hrdata : in    std_logic_vector(XLEN - 1 downto 0);
    hresp  : in    std_logic;

    -- BIU Bus (Core ports)
    biu_stb_i     : in    std_logic;                    -- strobe
    biu_stb_ack_o : out   std_logic;                    -- strobe acknowledge; can send new strobe
    biu_d_ack_o   : out   std_logic;                    -- data acknowledge (send new biu_d_i); for pipelined buses
    biu_adri_i    : in    std_logic_vector(PLEN - 1 downto 0);
    biu_adro_o    : out   std_logic_vector(PLEN - 1 downto 0);
    biu_size_i    : in    std_logic_vector(2 downto 0); -- transfer size
    biu_type_i    : in    std_logic_vector(2 downto 0); -- burst type
    biu_prot_i    : in    std_logic_vector(2 downto 0); -- protection
    -- Bus transfer attributes.
    biu_lock_i : in    std_logic;
    biu_we_i   : in    std_logic;
    biu_d_i    : in    std_logic_vector(XLEN - 1 downto 0);
    biu_q_o    : out   std_logic_vector(XLEN - 1 downto 0);
    biu_ack_o  : out   std_logic; -- transfer acknowledge
    biu_err_o  : out   std_logic  -- transfer error
  );
end entity pu_riscv_biu2ahb4;

-- Implement the bus handshake and retain the transfer state across wait cycles.

architecture rtl of pu_riscv_biu2ahb4 is

  ------------------------------------------------------------------------------
  -- Functions
  ------------------------------------------------------------------------------
  -- Encode the BIU transfer size on AHB.
  function biu_size2hsize (
    -- Transfer size and byte address.
    size : std_logic_vector(2 downto 0)
  ) return std_logic_vector is
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Accumulate the result of biu_size2hsize.
    variable biu_size2hsize_return : std_logic_vector(2 downto 0);
  begin
    case ((size)) is
      when "000" =>
        biu_size2hsize_return := HSIZE_BYTE;
      when "001" =>
        biu_size2hsize_return := HSIZE_HWORD;
      when "010" =>
        biu_size2hsize_return := HSIZE_WORD;
      when "011" =>
        biu_size2hsize_return := HSIZE_DWORD;
      when others =>
        -- OOPSS
        biu_size2hsize_return := "XXX";
    end case;
    return biu_size2hsize_return;
  end biu_size2hsize;

  -- convert burst type to counter length (actually length -1)

  function biu_type2cnt (
    -- Encoded bus transfer type.
    biu_type : std_logic_vector(2 downto 0)
  ) return std_logic_vector is
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Accumulate the result of biu_type2cnt.
    variable biu_type2cnt_return : std_logic_vector(3 downto 0);
  begin
    case ((biu_type)) is
      when SINGLE =>
        biu_type2cnt_return := "0000";
      when INCR =>
        biu_type2cnt_return := "0000";
      when WRAP4 =>
        biu_type2cnt_return := "0011";
      when INCR4 =>
        biu_type2cnt_return := "0011";
      when WRAP8 =>
        biu_type2cnt_return := "0111";
      when INCR8 =>
        biu_type2cnt_return := "0111";
      when WRAP16 =>
        biu_type2cnt_return := "1111";
      when INCR16 =>
        biu_type2cnt_return := "1111";
      when others =>
        -- OOPS
        biu_type2cnt_return := "XXXX";
    end case;
    return biu_type2cnt_return;
  end biu_type2cnt;

  -- convert burst type to counter length (actually length -1)

  function biu_type2hburst (
    -- Encoded bus transfer type.
    biu_type : std_logic_vector(2 downto 0)
  ) return std_logic_vector is
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Accumulate the result of biu_type2hburst.
    variable biu_type2hburst_return : std_logic_vector(2 downto 0);
  begin
    case ((biu_type)) is
      when SINGLE =>
        biu_type2hburst_return := HBURST_SINGLE;
      when INCR =>
        biu_type2hburst_return := HBURST_INCR;
      when WRAP4 =>
        biu_type2hburst_return := HBURST_WRAP4;
      when INCR4 =>
        biu_type2hburst_return := HBURST_INCR4;
      when WRAP8 =>
        biu_type2hburst_return := HBURST_WRAP8;
      when INCR8 =>
        biu_type2hburst_return := HBURST_INCR8;
      when WRAP16 =>
        biu_type2hburst_return := HBURST_WRAP16;
      when INCR16 =>
        biu_type2hburst_return := HBURST_INCR16;
      when others =>
        -- OOPS
        biu_type2hburst_return := "XXX";
    end case;
    return biu_type2hburst_return;
  end biu_type2hburst;

  -- convert burst type to counter length (actually length -1)

  function biu_prot2hprot (
    -- Bus protection attributes.
    biu_prot : std_logic_vector(2 downto 0)
  ) return std_logic_vector is
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Accumulate the result of biu_prot2hprot.
    variable biu_prot2hprot_return     : std_logic_vector(3 downto 0);
    variable biu_prot2hprot_privileged : std_logic_vector(3 downto 0);
    variable biu_prot2hprot_cacheable  : std_logic_vector(3 downto 0);
  begin
    if ((biu_prot and PROT_DATA) = PROT_DATA) then
      biu_prot2hprot_return := HPROT_DATA;
    else
      biu_prot2hprot_return := HPROT_OPCODE;
    end if;

    if ((biu_prot and PROT_PRIVILEGED) = PROT_PRIVILEGED) then
      biu_prot2hprot_privileged := HPROT_PRIVILEGED;
    else
      biu_prot2hprot_privileged := HPROT_USER;
    end if;

    biu_prot2hprot_return := biu_prot2hprot_return or biu_prot2hprot_privileged;

    if ((biu_prot and PROT_CACHEABLE) = PROT_CACHEABLE) then
      biu_prot2hprot_cacheable := HPROT_CACHEABLE;
    else
      biu_prot2hprot_cacheable := HPROT_NON_CACHEABLE;
    end if;

    biu_prot2hprot_return := biu_prot2hprot_return or biu_prot2hprot_cacheable;

    return biu_prot2hprot_return;
  end biu_prot2hprot;

  -- Advance the current word address and wrap at the selected burst boundary.
  function nxt_addr (
    addr       : std_logic_vector(PLEN - 1 downto 0); -- Current byte address.
    burst_code : std_logic_vector(2 downto 0)         -- AHB burst encoding.
  ) return std_logic_vector is
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Accumulate the result of nxt_addr.
    variable nxt_addr_return : std_logic_vector(PLEN - 1 downto 0);
  begin
    -- next linear address
    if (XLEN = 32) then
      nxt_addr_return := std_logic_vector(unsigned(addr) + to_unsigned(4, PLEN)) and not std_logic_vector(to_unsigned(3, PLEN));
    else
      nxt_addr_return := std_logic_vector(unsigned(addr) + to_unsigned(8, PLEN)) and not std_logic_vector(to_unsigned(7, PLEN));
    end if;

    -- wrap?
    case (burst_code) is
      when HBURST_WRAP4 =>
        if (XLEN = 32) then
          nxt_addr_return := (addr(PLEN - 1 downto 4) & nxt_addr_return(3 downto 0));
        else
          nxt_addr_return := (addr(PLEN - 1 downto 5) & nxt_addr_return(4 downto 0));
        end if;
      when HBURST_WRAP8 =>
        if (XLEN = 32) then
          nxt_addr_return := (addr(PLEN - 1 downto 5) & nxt_addr_return(4 downto 0));
        else
          nxt_addr_return := (addr(PLEN - 1 downto 6) & nxt_addr_return(5 downto 0));
        end if;
      when HBURST_WRAP16 =>
        if (XLEN = 32) then
          nxt_addr_return := (addr(PLEN - 1 downto 6) & nxt_addr_return(5 downto 0));
        else
          nxt_addr_return := (addr(PLEN - 1 downto 7) & nxt_addr_return(6 downto 0));
        end if;
      when others =>
        null;
    end case;
    return nxt_addr_return;
  end nxt_addr;

  ------------------------------------------------------------------------------
  -- Signals
  ------------------------------------------------------------------------------
  -- Burst progress tracking.
  signal burst_cnt  : std_logic_vector(3 downto 0);
  signal data_ena   : std_logic;
  signal data_ena_d : std_logic;
  signal biu_di_dly : std_logic_vector(XLEN - 1 downto 0);

  -- Bus completion and error status.
  signal biu_err : std_logic;

  -- Registered AHB request signals.
  signal haddr_o  : std_logic_vector(PLEN - 1 downto 0);
  signal hburst_o : std_logic_vector(2 downto 0);

begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  -- State Machine
  p_address_phase : process (hclk, hresetn)
  begin
    if (hresetn = '0') then
      data_ena  <= '0';
      biu_err   <= '0';
      burst_cnt <= (others => '0');

      hsel      <= '0';
      haddr_o   <= (others => '0');
      hwrite    <= '0';
      hsize     <= (others => '0'); -- don't care
      hburst_o  <= (others => '0'); -- don't care
      hprot     <= HPROT_DATA or HPROT_PRIVILEGED or HPROT_NON_BUFFERABLE or HPROT_NON_CACHEABLE;
      htrans    <= HTRANS_IDLE;
      hmastlock <= '0';
    elsif rising_edge(hclk) then
      -- strobe/ack signals
      biu_err <= '0';

      if (hready = '1') then
        if (reduce_nor(burst_cnt) = '1') then -- burst complete
          if (biu_stb_i = '1' and biu_err = '0') then
            data_ena  <= '1';
            burst_cnt <= biu_type2cnt(biu_type_i);

            hsel      <= '1';
            htrans    <= HTRANS_NONSEQ; -- start of burst
            haddr_o   <= biu_adri_i;
            hwrite    <= biu_we_i;
            hsize     <= biu_size2hsize(biu_size_i);
            hburst_o  <= biu_type2hburst(biu_type_i);
            hprot     <= biu_prot2hprot(biu_prot_i);
            hmastlock <= biu_lock_i;
          else
            data_ena  <= '0';
            hsel      <= '0';
            htrans    <= HTRANS_IDLE;   -- no new transfer
            hmastlock <= biu_lock_i;
          end if;
        else                            -- continue burst
          data_ena  <= '1';
          burst_cnt <= std_logic_vector(unsigned(burst_cnt) - to_unsigned(1, 4));

          htrans  <= HTRANS_SEQ;                  -- continue burst
          haddr_o <= nxt_addr(haddr_o, hburst_o); -- next address
        end if;
      -- error response
      elsif (hresp = HRESP_ERROR) then
        burst_cnt <= (others => '0'); -- burst done (interrupted)

        hsel   <= '0';
        htrans <= HTRANS_IDLE;

        data_ena <= '0';
        biu_err  <= '1';
      end if;
    end if;
  end process p_address_phase;

  hburst <= hburst_o;
  haddr  <= haddr_o;

  biu_err_o <= biu_err;

  -- Data section
  p_delay_write_data : process (hclk)
  begin
    if (rising_edge(hclk)) then
      if (hready = '1') then
        biu_di_dly <= biu_d_i;
      end if;
    end if;
  end process p_delay_write_data;

  -- On the rising edge of hclk, update data phase.
  p_data_phase : process (hclk)
  begin
    if (rising_edge(hclk)) then
      if (hready = '1') then
        hwdata     <= biu_di_dly;
        biu_adro_o <= haddr_o;
      end if;
    end if;
  end process p_data_phase;

  -- Keep the response associated with the accepted address phase.
  p_delay_data_enable : process (hclk, hresetn)
  begin
    if (hresetn = '0') then
      data_ena_d <= '0';
    elsif rising_edge(hclk) then
      if (hready = '1') then
        data_ena_d <= data_ena;
      end if;
    end if;
  end process p_delay_data_enable;

  biu_q_o       <= hrdata;
  biu_ack_o     <= hready and data_ena_d;
  biu_d_ack_o   <= hready and data_ena;
  biu_stb_ack_o <= hready and reduce_nor(burst_cnt) and biu_stb_i and not biu_err;

end architecture rtl;
