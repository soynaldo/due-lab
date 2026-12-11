library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;
-- Calibracion provisional MB1. Ganancias Q16: redondeo, saturacion y Y invertida.

entity touch_mapper is
  port (
    clk, rst : in std_logic;
    raw_x, raw_y : in unsigned(13 downto 0);
    down, valid : in std_logic;
    pixel_x : out natural range 0 to 639;
    pixel_y : out natural range 0 to 479;
    pressed, event_valid : out std_logic
  );
end;

architecture rtl of touch_mapper is
  signal dx, dy : unsigned(15 downto 0) := (others => '0');
  signal px, py : unsigned(31 downto 0) := (others => '0');
  signal v1, v2, d1, d2 : std_logic := '0';
  function clamp (
    v,
    lo,
    hi : integer
  ) return integer is
  begin
    if v < lo then
      return lo;
    elsif v > hi then
      return hi;
    else
      return v;
    end if;
  end;
begin

  process (clk)
  begin
    if rising_edge(clk) then
      event_valid <= v2;
      v2 <= v1;
      v1 <= valid;
      d1 <= down;
      d2 <= d1;
      if valid = '1' then
        dx <= to_unsigned(clamp(to_integer(raw_x), 240, 16328) - 240, 16);
        dy <= to_unsigned(16000 - clamp(to_integer(raw_y), 104, 16000), 16);
      end if;
      if v1 = '1' then
        px <= dx * to_unsigned(2603, 16);
        py <= dy * to_unsigned(1975, 16);
      end if;
      if v2 = '1' then
        pixel_x <= clamp(to_integer(shift_right(px + 32768, 16)), 0, 639);
        pixel_y <= clamp(to_integer(shift_right(py + 32768, 16)), 0, 479);
        pressed <= d2;
      end if;
      if rst = '1' then
        v1 <= '0';
        v2 <= '0';
        event_valid <= '0';
        pressed <= '0';
        pixel_x <= 0;
        pixel_y <= 0;
      end if;
    end if;
  end process;
end;
