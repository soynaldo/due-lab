library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;
  use work.instrument_pkg.all;
  use work.instrument_assets.all;
  use work.instrument_text.all;
  use work.instrument_strings.all;
-- Prueba38: copia de 28_interfaz_assets. Valores mostrados <=10000: conversion BCD de
-- 14 bits a 5 digitos (los dos digitos superiores eran siempre cero).

entity instrument_tiles is
  port (
    clk, rst, start : in std_logic;
    cs : in channels_t;
    u : in ui_t;
    configured, failed : in std_logic;
    sd : in sd_state_t := 0;
    we : out std_logic;
    address : out natural range 0 to 4095;
    data : out unsigned(11 downto 0);
    busy : out std_logic
  );
end;

architecture rtl of instrument_tiles is
  type state_t is
(
    IDLE, BCD_START, BCD_WAIT, READ_TILE, CELL_TILE, READ_STRING, STRING_TILE, GLYPH_TILE, WRITE_TILE
  );
  signal state : state_t := IDLE;
  signal configs : channels_t := DEFAULT_CHANNELS;
  signal us : ui_t := DEFAULT_UI;
  signal tc, tf : std_logic;
  signal sds : sd_state_t := 0;
  signal rom : template_t := TEMPLATES;
  signal template_q : unsigned(7 downto 0);
  signal descriptor : unsigned(31 downto 0) := (others => '0');
  signal selected_bcd : bcd_t;
  signal glyph : unsigned(7 downto 0);
  signal strings_rom : strings_t := STRINGS;
  signal strings_q : unsigned(7 downto 0);
  signal row : natural range 0 to 29 := 0;
  signal col : natural range 0 to 79 := 0;
  signal addr : natural range 0 to 2399 := 0;
  signal page : natural range 0 to 1 := 0;
  signal bc : bcd_array_t := (others => (others => '0'));
  signal idx : natural range 0 to 5 := 0;
  signal bstart, bdone : std_logic := '0';
  signal bvalue : unsigned(13 downto 0);
  signal bdigits : unsigned(19 downto 0);
  attribute romstyle : string;
  attribute romstyle of strings_rom : signal is
 "M9K";
  attribute romstyle of rom : signal is
 "M9K";
begin
  busy <= '0' when state = IDLE else

 '1';
  converter : entity work.bcd_converter
    generic map (
      BITS => 14, N_DIGITS => 5
    )
    port map (
      clk,
      rst,
      bstart,
      bvalue,
      bdigits,
      bdone
    );

  process (clk)
  begin
    if rising_edge(clk) then
      strings_q <= strings_rom(to_integer(descriptor(16 downto 12) & descriptor(10 downto 6)));
    end if;
  end process;

  process (clk)
    variable n : natural range 0 to 10000;
  begin
    if rising_edge(clk) then
      we <= '0';
      bstart <= '0';
      if rst = '1' then
        state <= IDLE;
      else
        case state is
          when IDLE =>
            if start = '1' then
              configs <= cs;
              us <= u;
              tc <= configured;
              tf <= failed;
              sds <= sd;
              idx <= 0;
              if u.settings = '1' then
                page <= 1;
              else
                page <= 0;
              end if;
              state <= BCD_START;
            end if;
          when BCD_START =>
            case idx is
              when 0 =>
                n := configs(0).frequency;
              when 1 =>
                n := configs(0).vpp_mv;
              when 2 =>
                n := configs(0).center_mv;
              when 3 =>
                n := configs(1).frequency;
              when 4 =>
                n := configs(1).vpp_mv;
              when 5 =>
                n := configs(1).center_mv;
              when others =>
                n := 0;
            end case;
            bvalue <= to_unsigned(n, 14);
            bstart <= '1';
            state <= BCD_WAIT;
          when BCD_WAIT =>
            if bdone = '1' then
              bc(idx) <= resize(bdigits, 28);
              if idx = 5 then
                addr <= 0;
                row <= 0;
                col <= 0;
                state <= READ_TILE;
              else
                idx <= idx + 1;
                state <= BCD_START;
              end if;
            end if;
          when READ_TILE =>
            template_q <= rom(page * 2400 + addr);
            state <= CELL_TILE;
          when CELL_TILE =>
            descriptor <= make_cell(to_integer(template_q), row, col, configs, us, bc, tc, tf, sds);
            state <= READ_STRING;
          when READ_STRING =>
            selected_bcd <= bc(to_integer(descriptor(27 downto 24)));
            state <= STRING_TILE;
          when STRING_TILE =>
            if descriptor(31) = '1' then
              glyph <= unsigned'("0011") & selected_bcd(4 * to_integer(descriptor(30 downto 28)) + 3 downto 4 * to_integer(descriptor(30 downto 28)));
            elsif descriptor(17) = '1' then
              glyph <= strings_q;
            else
              glyph <= descriptor(7 downto 0);
            end if;
            state <= GLYPH_TILE;
          when GLYPH_TILE =>
            data <= ('0' & descriptor(23 downto 21) & glyph);
            if descriptor(18) = '1' then
              if glyph >= 48 and glyph <= 57 then
                data <= to_unsigned(to_integer(descriptor(23 downto 21)) * 256 + 128 + (to_integer(glyph) - 48) * 4 + to_integer(descriptor(20 downto 19)), 12);
              elsif glyph = 46 then
                data <= to_unsigned(to_integer(descriptor(23 downto 21)) * 256 + 168 + to_integer(descriptor(20 downto 19)), 12);
              else
                data <= to_unsigned(to_integer(descriptor(23 downto 21)) * 256 + 32, 12);
              end if;
            end if;
            address <= addr;
            state <= WRITE_TILE;
          when WRITE_TILE =>
            we <= '1';
            if addr = 2399 then
              state <= IDLE;
            else
              addr <= addr + 1;
              if col = 79 then
                col <= 0;
                row <= row + 1;
              else
                col <= col + 1;
              end if;
              state <= READ_TILE;
            end if;
        end case;
      end if;
    end if;
  end process;
end;
