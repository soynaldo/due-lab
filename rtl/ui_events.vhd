library ieee;
  use ieee.std_logic_1164.all;
-- Related /4 clock bridge: hold one-cycle events until UI consumes them.
-- clear is asserted on the master edge immediately AFTER the UI rising edge.

entity ui_events is
  port (
    clk, rst, clear : in std_logic;
    incoming : in std_logic_vector(4 downto 0);
    x : in natural range 0 to 639;
    y : in natural range 0 to 479;
    down : in std_logic;
    pending : out std_logic_vector(4 downto 0);
    saved_x : out natural range 0 to 639;
    saved_y : out natural range 0 to 479;
    saved_down : out std_logic
  );
end;

architecture rtl of ui_events is
  signal events : std_logic_vector(4 downto 0) := (others => '0');
begin
  pending <= events;

  process (clk)
  begin
    if rising_edge(clk) then
      if clear = '1' then
        events <= incoming;
      else
        events <= events or incoming;
      end if;
      if incoming(0) = '1' then
        saved_x <= x;
        saved_y <= y;
        saved_down <= down;
      end if;
      if rst = '1' then
        events <= (others => '0');
        saved_x <= 0;
        saved_y <= 0;
        saved_down <= '0';
      end if;
    end if;
  end process;
end;
