library ieee;
  use ieee.std_logic_1164.all;

entity sample_enable is
  generic (
    PERIOD_CYCLES : positive := 1000
  );
  port (
    clk, rst : in std_logic;
    tick : out std_logic
  );
end entity;

architecture rtl of sample_enable is
  signal counter : natural range 0 to PERIOD_CYCLES - 1 := 0;
begin
  tick <= '1' when counter = PERIOD_CYCLES - 1 and rst = '0' else

 '0';

  process (clk)
  begin
    if rising_edge(clk) then
      if rst = '1' then
        counter <= 0;
      elsif counter = PERIOD_CYCLES - 1 then
        counter <= 0;
      else
        counter <= counter + 1;
      end if;
    end if;
  end process;
end architecture;
