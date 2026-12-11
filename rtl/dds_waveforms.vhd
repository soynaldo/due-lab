library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;
  use work.sine_lut_pkg.all;
-- wave_request: 00 seno, 01 cuadrada 50%, 10 triangular 50%, 11 sierra ascendente.
-- La seleccion se aplica al desbordar fase: el siguiente tick usa la nueva forma.
-- Una sola fase y fs comun; salida fija de prueba, centro 2048 y amplitud 1024.

entity dds_waveforms is
  port (
    clk, rst, sample_tick : in std_logic;
    phase_step : in unsigned(31 downto 0);
    wave_request : in unsigned(1 downto 0);
    wave_active : out unsigned(1 downto 0);
    sample_data : out unsigned(11 downto 0);
    sample_valid : out std_logic
  );
end entity;

architecture rtl of dds_waveforms is
  signal phase : unsigned(31 downto 0) := (others => '0');
  signal active, selected : unsigned(1 downto 0) := "00";
  signal rom : sine_lut_t := SINE_LUT;
  attribute romstyle : string;
  attribute romstyle of rom : signal is
 "M9K";
  signal sine_sample : unsigned(11 downto 0);
  signal arithmetic_sample : unsigned(11 downto 0) := to_unsigned(2048, 12);
  signal reset_sample : std_logic := '1';
begin
  wave_active <= active;
  sample_data <= to_unsigned(2048, 12) when reset_sample = '1' else

                   sine_sample when selected = "00" else

 arithmetic_sample;
  -- ROM sincronica sin reset para conservar implementacion en M9K.

  process (clk)
  begin
    if rising_edge(clk) then
      if sample_tick = '1' and rst = '0' then
        sine_sample <= rom(to_integer(phase(31 downto 22)));
      end if;
    end if;
  end process;

  process (clk)
    variable sum_phase : unsigned(32 downto 0);
    variable ramp : natural range 0 to 2047;
  begin
    if rising_edge(clk) then
      sample_valid <= '0';
      if rst = '1' then
        phase <= (others => '0');
        active <= wave_request;
        selected <= wave_request;
        reset_sample <= '1';
        arithmetic_sample <= to_unsigned(2048, 12);
      elsif sample_tick = '1' then
        selected <= active;
        reset_sample <= '0';
        sample_valid <= '1';
        case active is
          when "01" =>
            if phase(31) = '0' then
              arithmetic_sample <= to_unsigned(3072, 12);
            else
              arithmetic_sample <= to_unsigned(1024, 12);
            end if;
          when "10" =>
            ramp := to_integer(phase(30 downto 20));
            if phase(31) = '0' then
              arithmetic_sample <= to_unsigned(1024 + ramp, 12);
            else
              arithmetic_sample <= to_unsigned(3072 - ramp, 12);
            end if;
          when "11" =>
            arithmetic_sample <= to_unsigned(1024 + to_integer(phase(31 downto 21)), 12);
          when others =>
            arithmetic_sample <= to_unsigned(2048, 12);
        end case;
        sum_phase := resize(phase, 33) + resize(phase_step, 33);
        phase <= sum_phase(31 downto 0);
        if sum_phase(32) = '1' then
          active <= wave_request;
        end if;
      end if;
    end if;
  end process;
end architecture;
