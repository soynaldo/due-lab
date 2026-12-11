library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;
  use ieee.math_real.all;
  use std.env.all;
  use work.instrument_pkg.all;
  use work.sine_lut_pkg.all;

entity engines_tb is
end;

architecture test of engines_tb is
  signal clk : std_logic := '0';
  signal rst : std_logic := '1';
  signal tick : std_logic;
  signal cs : channels_t := DEFAULT_CHANNELS;
  type samples_t is
 array(0 to 1) of unsigned(11 downto 0);
  signal samples : samples_t;
  signal valid, ready, ss, sck, sdi : std_logic_vector(0 to 1);
  type counts_t is
 array(0 to 1) of natural;
  signal counts : counts_t := (0, 0);
  signal sample_number : natural := 0;
begin
  clk <= not clk after 5 ns;
  rate : entity work.sample_enable
    generic map (
      1000
    )
    port map (
      clk,
      rst,
      tick
    );
  gen : for i in 0 to 1
generate
    engine : entity work.channel_engine
      port map (
        clk,
        rst,
        tick,
        cs(i),
        samples(i),
        valid(i),
        open
      );
    spi : entity work.mcp4921_spi
      port map (
        clk,
        rst,
        std_logic_vector(samples(i)),
        valid(i),
        ready(i),
        open,
        ss(i),
        sck(i),
        sdi(i)
      );

    process
      variable word : std_logic_vector(15 downto 0);
      variable expected : unsigned(11 downto 0);
      variable last_start : time := 0 ns;
    begin
      wait until falling_edge(ss(i));
      expected := samples(i);
      if last_start /= 0 ns then
        assert now - last_start = 10 us
          report "Muestreo SPI no uniforme"
          severity failure;
      end if;
      last_start := now;
      for b in 15 downto 0
      loop
        wait until rising_edge(sck(i));
        assert ss(i) = '0'
          severity failure;
        word(b) := sdi(i);
      end loop;
      wait until rising_edge(ss(i));
      assert word = "0011" & std_logic_vector(expected)
        report "SPI no conserva muestra/configuracion"
        severity failure;
      counts(i) <= counts(i) + 1;
    end process;
  end generate;

  process
    type phases_t is
 array(0 to 1) of unsigned(31 downto 0);
    variable phase : phases_t := (others => (others => '0'));
    variable step : unsigned(31 downto 0);
    variable base, amp, mid, expected, n : integer;
  begin
    wait until rising_edge(clk);
    if rst = '0' and valid(0) = '1' then
      assert valid(1) = '1' and ready = "11"
        severity failure;
      for i in 0 to 1
      loop
        -- CH0 se edita tras 600 muestras; CH1 debe seguir exacto y continuo.
        if sample_number < 600 or i = 1 then
          if i = 0 then
            base := to_integer(SINE_LUT(to_integer(phase(i)(31 downto 22)))) - 2048;
          else
            n := to_integer(phase(i)(30 downto 20));
            if phase(i)(31) = '0' then
              base := -1024 + n;
            else
              base := 1024 - n;
            end if;
          end if;
          amp := integer(floor(real(cs(i).vpp_mv) * 4096.0 / 6600.0 + 0.5));
          mid := integer(floor(real(cs(i).center_mv) * 4096.0 / 3300.0 + 0.5));
          expected := mid;
          if cs(i).enabled = '1' then
            expected := mid + integer(floor(real(base * amp) / 1024.0));
          end if;
          assert to_integer(samples(i)) = clamp(expected, 0, 4095)
            report "DDS/escalado incorrecto canal " & integer'image(i) & " muestra " & integer'image(sample_number)
            severity failure;
        end if;
        step := to_unsigned(integer(floor(real(cs(i).frequency) * 4294967296.0 / 100000.0 + 0.5)), 32);
        phase(i) := phase(i) + step;
      end loop;
      sample_number <= sample_number + 1;
    end if;
  end process;

  process
  begin
    wait for 100 ns;
    wait until falling_edge(clk);
    rst <= '0';
    wait until sample_number = 600;
    wait for 1 us;
    cs(0).frequency <= 3456;
    cs(0).vpp_mv <= 500;
    cs(0).wave <= "11";
    wait until sample_number = 800;
    wait for 1 us;
    cs(1).enabled <= '0';
    wait until sample_number = 1000;
    wait for 4 us;
    assert counts(0) = 1000 and counts(1) = 1000
      severity failure;
    report "PASS: dos DDS independientes, 2000 tramas SPI, 100kS/s, escalado y DC"
      severity note;
    finish;
    wait;
  end process;
end;
