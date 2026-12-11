library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;

package sd_types is
  type sd_info_t is record

    phase : unsigned(3 downto 0);
    -- 0 power, 1 init, 2 CSD, 3 reading, 4 verified, F error
    command : unsigned(5 downto 0);
    r1, error : unsigned(7 downto 0);
    completed : unsigned(2 downto 0);
    high_capacity : std_logic;
    capacity_mib : unsigned(20 downto 0);
    crc16 : unsigned(15 downto 0);
  end record;
  constant SD_IDLE : sd_info_t := (x"0", to_unsigned(0, 6), x"FF", x"00", "000", '0', to_unsigned(0, 21), x"0000");
  function test_pattern (
    addr : natural;
    which : unsigned(1 downto 0)
  ) return unsigned;
  function crc7_byte (
    c : unsigned(6 downto 0);
    b : unsigned(7 downto 0)
  ) return unsigned;
  function crc16_byte (
    c : unsigned(15 downto 0);
    b : unsigned(7 downto 0)
  ) return unsigned;
end;

package body sd_types is
  function test_pattern (
    addr : natural;
    which : unsigned(1 downto 0)
  ) return unsigned is
    variable b : unsigned(7 downto 0);
  begin
    b := to_unsigned((addr * 37 + 83) mod 256, 8);
    if which = 2 then
      b := not b;
    end if;
    return b;
  end;
  function crc7_byte (
    c : unsigned(6 downto 0);
    b : unsigned(7 downto 0)
  ) return unsigned is
    variable r : unsigned(6 downto 0) := c;
    variable f : std_logic;
  begin
    for i in 7 downto 0
    loop
      f := r(6) xor b(i);
      r := r(5 downto 0) & '0';
      if f = '1' then
        r := r xor to_unsigned(9, 7);
      end if;
    end loop;
    return r;
  end;
  function crc16_byte (
    c : unsigned(15 downto 0);
    b : unsigned(7 downto 0)
  ) return unsigned is
    variable r : unsigned(15 downto 0) := c;
    variable f : std_logic;
  begin
    for i in 7 downto 0
    loop
      f := r(15) xor b(i);
      r := r(14 downto 0) & '0';
      if f = '1' then
        r := r xor x"1021";
      end if;
    end loop;
    return r;
  end;
end;
