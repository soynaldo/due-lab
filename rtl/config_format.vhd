library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;
  use work.instrument_pkg.all;

package config_format is
  constant CONFIG_LBA : natural := 9234;
  type config_t is record

    channels : channels_t;
    theme : natural range 0 to 2;
    channel : natural range 0 to 1;
    step_index : natural range 0 to 3;
  end record;
  constant DEFAULT_CONFIG : config_t := (DEFAULT_CHANNELS, 0, 0, 1);
  type header_t is
 array(0 to 31) of unsigned(7 downto 0);
  function capture (
    cs : channels_t;
    u : ui_t
  ) return config_t;
  function config_byte (
    index : natural;
    c : config_t;
    seq : unsigned(31 downto 0)
  ) return unsigned;
  function header_valid (
    h : header_t
  ) return boolean;
  function decode (
    h : header_t
  ) return config_t;
  function newer (
    a,
    b : unsigned(31 downto 0)
  ) return boolean;
end;

package body config_format is
  function capture (
    cs : channels_t;
    u : ui_t
  ) return config_t is
  begin
    return (cs, u.theme, u.channel, u.step_index);
  end;
  function config_byte (
    index : natural;
    c : config_t;
    seq : unsigned(31 downto 0)
  ) return unsigned is
    constant magic : string := "DPLCFG01";
    variable n, k : natural;
    variable w : unsigned(15 downto 0);
  begin
    if index < 8 then
      return to_unsigned(character'pos(magic(index + 1)), 8);
    elsif index < 12 then
      return resize(shift_right(seq, 8 * (index - 8)), 8);
    elsif index = 12 then
      return to_unsigned(c.theme, 8);
    elsif index = 13 then
      return to_unsigned(c.channel, 8);
    elsif index = 14 then
      return to_unsigned(c.step_index, 8);
    elsif index >= 16 and index < 32 then
      n := (index - 16) / 8;
      k := (index - 16) mod 8;
      if k < 6 then
        case k / 2 is
          when 0 =>
            w := to_unsigned(c.channels(n).frequency, 16);
          when 1 =>
            w := to_unsigned(c.channels(n).vpp_mv, 16);
          when others =>
            w := to_unsigned(c.channels(n).center_mv, 16);
        end case;
        if k mod 2 = 0 then
          return w(7 downto 0);
        else
          return w(15 downto 8);
        end if;
      elsif k = 6 then
        return resize(c.channels(n).wave, 8);
      else
        return "0000000" & c.channels(n).enabled;
      end if;
    else
      return x"00";
    end if;
  end;
  function word (
    h : header_t;
    i : natural
  ) return natural is
  begin
    return to_integer(h(i + 1) & h(i));
  end;
  function header_valid (
    h : header_t
  ) return boolean is
    constant magic : string := "DPLCFG01";
    variable f, a, c : natural;
  begin
    for i in 0 to 7
    loop
      if h(i) /= character'pos(magic(i + 1)) then
        return false;
      end if;
    end loop;
    if h(12) > 2 or h(13) > 1 or h(14) > 3 then
      return false;
    end if;
    for n in 0 to 1
    loop
      f := word(h, 16 + 8 * n);
      a := word(h, 18 + 8 * n);
      c := word(h, 20 + 8 * n);
      if f < 1 or f > 10000 or a > 3300 or c > 3300 or h(22 + 8 * n) > 3 or h(23 + 8 * n) > 1 then
        return false;
      end if;
      if a > 2 * c or a > 2 * (3300 - c) then
        return false;
      end if;
    end loop;
    return true;
  end;
  function decode (
    h : header_t
  ) return config_t is
    variable c : config_t := DEFAULT_CONFIG;
  begin
    -- Precondition: header_valid(h), checked by the transaction state machine.
    c.theme := to_integer(h(12));
    c.channel := to_integer(h(13));
    c.step_index := to_integer(h(14));
    for n in 0 to 1
    loop
      c.channels(n) := (word(h, 16 + 8 * n), word(h, 18 + 8 * n), word(h, 20 + 8 * n), resize(h(22 + 8 * n), 2), h(23 + 8 * n)(0));
    end loop;
    return c;
  end;
  function newer (
    a,
    b : unsigned(31 downto 0)
  ) return boolean is
    variable delta : unsigned(31 downto 0);
  begin
    delta := a - b;
    return delta /= 0 and delta(31) = '0';
  end;
end;
