library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;

entity bcd_converter is
  generic (
    BITS : positive := 21;
    N_DIGITS : positive := 7
  );
  port (
    clk, rst, start : in std_logic;
    value : in unsigned(BITS - 1 downto 0);
    digits : out unsigned(N_DIGITS * 4 - 1 downto 0);
    done : out std_logic
  );
end;

architecture rtl of bcd_converter is
  signal binary : unsigned(BITS - 1 downto 0) := (others => '0');
  signal bcd : unsigned(N_DIGITS * 4 - 1 downto 0) := (others => '0');
  signal count : natural range 0 to BITS := 0;
begin

  process (clk)
    variable t : unsigned(N_DIGITS * 4 - 1 downto 0);
  begin
    if rising_edge(clk) then
      done <= '0';
      if rst = '1' then
        count <= 0;
        digits <= (others => '0');
      elsif start = '1' then
        binary <= value;
        bcd <= (others => '0');
        count <= BITS;
      elsif count > 0 then
        t := bcd;
        for i in 0 to N_DIGITS - 1
        loop
          if t(4 * i + 3 downto 4 * i) > 4 then
            t(4 * i + 3 downto 4 * i) := t(4 * i + 3 downto 4 * i) + 3;
          end if;
        end loop;
        t := t(t'high - 1 downto 0) & binary(BITS - 1);
        binary <= binary(BITS - 2 downto 0) & '0';
        bcd <= t;
        count <= count - 1;
        if count = 1 then
          digits <= t;
          done <= '1';
        end if;
      end if;
    end if;
  end process;
end;
