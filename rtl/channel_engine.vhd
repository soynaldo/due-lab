library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;
  use work.instrument_pkg.all;
-- Prueba38: copia de 17_touch_directo con menos registros de pipeline en el calculo
-- del paso de fase y de los codigos de centro/amplitud (valores casi estaticos). Mismas
-- muestras; un cambio de configuracion se aplica 2 ciclos de 100 MHz antes.

entity channel_engine is
  port (
    clk, rst, tick : in std_logic;
    config : in channel_t;
    sample : out unsigned(11 downto 0);
    valid : out std_logic;
    wave_active : out unsigned(1 downto 0)
  );
end;

architecture rtl of channel_engine is
  attribute multstyle : string;
  attribute multstyle of rtl : architecture is
 "dsp";
  signal cq : channel_t := DEFAULT_CHANNELS(0);
  signal phase_lo, phase_hi : unsigned(29 downto 0) := (others => '0');
  signal phase_step : unsigned(31 downto 0) := (others => '0');
  signal center_product : unsigned(28 downto 0) := (others => '0');
  signal amp_product : unsigned(27 downto 0) := (others => '0');
  signal base : unsigned(11 downto 0);
  signal bv, v1, v2 : std_logic;
  signal centered : signed(12 downto 0) := (others => '0');
  signal amp1 : unsigned(12 downto 0) := (others => '0');
  signal mid1, mid2 : natural range 0 to 4095 := 2048;
  signal on1, on2 : std_logic;
  signal product : signed(25 downto 0) := (others => '0');
begin
  dds : entity work.dds_waveforms
    port map (
      clk,
      rst,
      tick,
      phase_step,
      cq.wave,
      wave_active,
      base,
      bv
    );

  process (clk)
    variable n : integer range -8192 to 8191;
  begin
    if rising_edge(clk) then
      cq <= config;
      phase_lo <= to_unsigned(cq.frequency, 14) * unsigned'(x"AC47");
      phase_hi <= to_unsigned(cq.frequency, 14) * unsigned'(x"A7C5");
      phase_step <= resize(shift_right(shift_left(resize(phase_hi, 48), 16) + resize(phase_lo, 48) + 32768, 16), 32);
      center_product <= to_unsigned(cq.center_mv, 12) * to_unsigned(81344, 17);
      amp_product <= to_unsigned(cq.vpp_mv, 12) * to_unsigned(40672, 16);
      v1 <= bv;
      v2 <= v1;
      valid <= v2;
      if bv = '1' then
        centered <= signed('0' & base) - to_signed(2048, 13);
        amp1 <= resize(shift_right(amp_product + 32768, 16), 13);
        mid1 <= clamp(to_integer(resize(shift_right(center_product + 32768, 16), 13)), 0, 4095);
        on1 <= cq.enabled;
      end if;
      if v1 = '1' then
        product <= centered * signed(amp1);
        mid2 <= mid1;
        on2 <= on1;
      end if;
      if v2 = '1' then
        n := mid2;
        if on2 = '1' then
          n := mid2 + to_integer(shift_right(product, 10));
        end if;
        sample <= to_unsigned(clamp(n, 0, 4095), 12);
      end if;
      if rst = '1' then
        v1 <= '0';
        v2 <= '0';
        valid <= '0';
        sample <= to_unsigned(2048, 12);
      end if;
    end if;
  end process;
end;
