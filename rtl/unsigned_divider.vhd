library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;

entity unsigned_divider is
  port (
    clk, rst, start : in std_logic;
    numerator : in unsigned(39 downto 0);
    denominator : in unsigned(13 downto 0);
    quotient : out unsigned(39 downto 0);
    done : out std_logic
  );
end;

architecture rtl of unsigned_divider is
  signal n, q : unsigned(39 downto 0) := (others => '0');
  signal remv : unsigned(14 downto 0) := (others => '0');
  signal den : unsigned(13 downto 0) := (others => '0');
  signal count : natural range 0 to 40 := 0;
begin

  process (clk)
    variable r : unsigned(14 downto 0);
    variable nq : unsigned(39 downto 0);
  begin
    if rising_edge(clk) then
      done <= '0';
      if rst = '1' then
        count <= 0;
        quotient <= (others => '0');
      elsif start = '1' then
        assert denominator /= 0
          severity failure;
        n <= numerator;
        den <= denominator;
        remv <= (others => '0');
        q <= (others => '0');
        count <= 40;
      elsif count > 0 then
        r := remv(13 downto 0) & n(39);
        n <= n(38 downto 0) & '0';
        nq := q(38 downto 0) & '0';
        if r >= resize(den, 15) then
          r := r - resize(den, 15);
          nq(0) := '1';
        end if;
        remv <= r;
        q <= nq;
        count <= count - 1;
        if count = 1 then
          quotient <= nq;
          done <= '1';
        end if;
      end if;
    end if;
  end process;
end;
