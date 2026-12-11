library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;
  use work.instrument_pkg.all;
  use work.sd_types.all;
  use work.config_format.all;
  use work.config_bytes.all;
-- Prueba38: copia de 37_configuracion con header_byte (mismo resultado que config_byte).

entity config_diagnostic is
  generic (
    BIT_CYCLES : positive := 217;
    PERIOD : positive := 25000000
  );
  port (
    clk, rst, rx : in std_logic;
    tx : out std_logic;
    c : in config_t;
    boot, valid, busy, initialized : in std_logic;
    error : in unsigned(7 downto 0);
    seq : in unsigned(31 downto 0);
    action : out action_t;
    save : out std_logic
  );
end;

architecture rtl of config_diagnostic is
  signal snap : config_t := DEFAULT_CONFIG;
  signal snap_seq : unsigned(31 downto 0) := (others => '0');
  signal snap_flags, snap_error : unsigned(7 downto 0) := (others => '0');
  signal counter : natural range 0 to PERIOD := 0;
  signal state : natural range 0 to 3 := 0;
  signal index : natural range 0 to 41 := 0;
  signal crc : unsigned(15 downto 0) := (others => '0');
  signal rd, td : unsigned(7 downto 0);
  signal rv, re, ts, tr : std_logic;
  signal rxstate : natural range 0 to 3 := 0;
  signal op, crc_lo : unsigned(7 downto 0);
  signal rxage : natural range 0 to BIT_CYCLES * 100 := 0;
begin
  uart : entity work.diagnostic_uart
    generic map (
      BIT_CYCLES
    )
    port map (
      clk,
      rst,
      rx,
      tx,
      rd,
      rv,
      re,
      td,
      ts,
      tr
    );

  process (clk)
    variable b : unsigned(7 downto 0);
  begin
    if rising_edge(clk) then
      ts <= '0';
      action <= NONE;
      save <= '0';
      if rst = '1' then
        state <= 0;
        counter <= 0;
        rxstate <= 0;
        rxage <= 0;
      else
        if rxage < BIT_CYCLES * 100 then
          rxage <= rxage + 1;
        else
          rxstate <= 0;
        end if;
        if re = '1' then
          rxstate <= 0;
        elsif rv = '1' then
          rxage <= 0;
          case rxstate is
            when 0 =>
              if rd = x"A5" then
                rxstate <= 1;
              end if;
            when 1 =>
              op <= rd;
              rxstate <= 2;
            when 2 =>
              crc_lo <= rd;
              rxstate <= 3;
            when others =>
              rxstate <= 0;
              if (rd & crc_lo) = crc16_byte(to_unsigned(0, 16), op) and boot = '1' then
                if op = x"FE" then
                  save <= '1';
                elsif op < action_t'pos(action_t'high) + 1 then
                  action <= action_t'val(to_integer(op));
                end if;
              end if;
          end case;
        end if;
        case state is
          when 0 =>
            if counter = PERIOD then
              counter <= 0;
              snap <= c;
              snap_seq <= seq;
              snap_flags <= "0000" & initialized & busy & valid & boot;
              snap_error <= error;
              crc <= (others => '0');
              index <= 0;
              state <= 1;
            else
              counter <= counter + 1;
            end if;
          when 1 =>
            if tr = '1' then
              case index is
                when 0 =>
                  b := x"55";
                when 1 =>
                  b := x"37";
                when 2 =>
                  b := snap_flags;
                when 3 =>
                  b := snap_error;
                when 4 to 7 =>
                  b := resize(shift_right(snap_seq, 8 * (index - 4)), 8);
                when 40 =>
                  b := crc(7 downto 0);
                when 41 =>
                  b := crc(15 downto 8);
                when others =>
                  b := header_byte(to_unsigned(index - 8, 9), snap, snap_seq);
              end case;
              td <= b;
              ts <= '1';
              if index < 40 then
                crc <= crc16_byte(crc, b);
              end if;
              state <= 2;
            end if;
          when 2 =>
            if tr = '0' then
              state <= 3;
            end if;
          when others =>
            if tr = '1' then
              if index = 41 then
                state <= 0;
              else
                index <= index + 1;
                state <= 1;
              end if;
            end if;
        end case;
      end if;
    end if;
  end process;
end;
