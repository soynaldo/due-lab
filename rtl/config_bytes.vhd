library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;
  use work.instrument_pkg.all;
  use work.config_format.all;
-- Prueba38: mismo resultado que config_format.config_byte para índices 0..511,
-- seleccionado con los bits del índice en lugar de aritmética entera.

package config_bytes is
  function header_byte (
    index : unsigned(8 downto 0);
    c : config_t;
    seq : unsigned(31 downto 0)
  ) return unsigned;
end;

package body config_bytes is
  function header_byte (
    index : unsigned(8 downto 0);
    c : config_t;
    seq : unsigned(31 downto 0)
  ) return unsigned is
    variable n : natural range 0 to 1;
    variable f, a, m : unsigned(15 downto 0);
  begin
    if index(8 downto 5) /= 0 then
      return x"00";
    end if;
    n := to_integer(index(3 downto 3));
    f := to_unsigned(c.channels(n).frequency, 16);
    a := to_unsigned(c.channels(n).vpp_mv, 16);
    m := to_unsigned(c.channels(n).center_mv, 16);
    if index(4) = '1' then
      case to_integer(index(2 downto 0)) is
        when 0 =>
          return f(7 downto 0);
        when 1 =>
          return f(15 downto 8);
        when 2 =>
          return a(7 downto 0);
        when 3 =>
          return a(15 downto 8);
        when 4 =>
          return m(7 downto 0);
        when 5 =>
          return m(15 downto 8);
        when 6 =>
          return "000000" & c.channels(n).wave;
        when others =>
          return "0000000" & c.channels(n).enabled;
      end case;
    end if;
    case to_integer(index(3 downto 0)) is
      when 0 =>
        return x"44";
      when 1 =>
        return x"50";
      when 2 =>
        return x"4C";
      when 3 =>
        return x"43";
      -- DPLC
      when 4 =>
        return x"46";
      when 5 =>
        return x"47";
      when 6 =>
        return x"30";
      when 7 =>
        return x"31";
      -- FG01
      when 8 =>
        return seq(7 downto 0);
      when 9 =>
        return seq(15 downto 8);
      when 10 =>
        return seq(23 downto 16);
      when 11 =>
        return seq(31 downto 24);
      when 12 =>
        return to_unsigned(c.theme, 8);
      when 13 =>
        return to_unsigned(c.channel, 8);
      when 14 =>
        return to_unsigned(c.step_index, 8);
      when others =>
        return x"00";
    end case;
  end;
end;
