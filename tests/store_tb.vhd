library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;
  use std.env.all;
  use work.instrument_pkg.all;
  use work.sd_types.all;
  use work.config_format.all;
-- Prueba38: copia de 37_configuracion/store_tb.vhd. CHANGE=true prueba el modo
-- CHANGE_INPUT: 'changed' se activa el mismo ciclo en que cambia la configuracion,
-- como lo hace instrument_controller.

entity store_tb is
  generic (
    MODE : natural := 0;
    CHANGE : boolean := false
  );
end;

architecture test of store_tb is
  signal clk : std_logic := '0';
  signal rst : std_logic := '1';
  signal cur, restored : config_t := DEFAULT_CONFIG;
  signal save, loaded, boot, busy, valid, request, wr, done, rv : std_logic := '0';
  signal error, sd_error, rd, wd : unsigned(7 downto 0) := (others => '0');
  signal seq, lba : unsigned(31 downto 0);
  signal ri, wi : unsigned(8 downto 0) := (others => '0');
  signal previous : config_t := DEFAULT_CONFIG;
  signal changed : std_logic;
  signal fault : natural := 0;
  signal writes : natural := 0;
  function other_config return config_t is
    variable c : config_t := DEFAULT_CONFIG;
  begin
    c.channels(0) := (2345, 1200, 1700, "11", '0');
    c.channels(1) := (6789, 800, 1800, "01", '1');
    c.theme := 2;
    c.channel := 1;
    c.step_index := 3;
    return c;
  end;
  type block_t is
 array(0 to 511) of unsigned(7 downto 0);
  type disk_t is
 array(0 to 1) of block_t;
  function sector (
    c : config_t;
    s : unsigned(31 downto 0)
  ) return block_t is
    variable b : block_t;
    variable crc : unsigned(15 downto 0) := (others => '0');
  begin
    for i in 0 to 509
    loop
      b(i) := config_byte(i, c, s);
      crc := crc16_byte(crc, b(i));
    end loop;
    b(510) := crc(7 downto 0);
    b(511) := crc(15 downto 8);
    return b;
  end;
begin
  clk <= not clk after 20 ns;

  process (clk)
  begin
    if rising_edge(clk) then
      previous <= cur;
    end if;
  end process;
  changed <= '1' when cur /= previous else

 '0';
  dut : entity work.config_store
    generic map (
      QUIET_CYCLES => 20, AUTOSAVE => MODE = 8 or MODE = 9, CHANGE_INPUT => CHANGE
    )
    port map (
      clk,
      rst,
      cur,
      save,
      restored,
      loaded,
      boot,
      busy,
      valid,
      error,
      seq,
      request,
      wr,
      lba,
      done,
      sd_error,
      rv,
      ri,
      rd,
      wi,
      wd,
      changed
    );

  process
    variable disk : disk_t := (others => (others => x"FF"));
    variable target : natural;
    variable n : natural := 0;
    variable c : config_t;
    variable crc : unsigned(15 downto 0);
    procedure cycle is
    begin
      wait until rising_edge(clk);
      wait for 1 ns;
    end;
  begin
    if MODE = 1 then
      disk(0) := sector(DEFAULT_CONFIG, x"FFFFFFFE");
      disk(1) := sector(other_config, x"00000001");
    elsif MODE = 2 then
      disk(0) := sector(other_config, x"00000004");
      disk(1) := sector(DEFAULT_CONFIG, x"00000005");
      disk(1)(40) := x"01";
    elsif MODE = 3 then
      disk(0) := sector(DEFAULT_CONFIG, x"00000004");
      disk(1) := sector(other_config, x"00000005");
      -- CRC-valid header but impossible amplitude/center must be rejected.
      disk(1)(20) := x"00";
      disk(1)(21) := x"00";
      crc := (others => '0');
      for i in 0 to 509
      loop
        crc := crc16_byte(crc, disk(1)(i));
      end loop;
      disk(1)(510) := crc(7 downto 0);
      disk(1)(511) := crc(15 downto 8);
    end if;
    loop
      wait until rising_edge(clk);
      done <= '0';
      rv <= '0';
      if request = '1' then
        assert lba = CONFIG_LBA or lba = CONFIG_LBA + 1
          report "Configuration escaped its two sectors"
          severity failure;
        target := to_integer(lba) - CONFIG_LBA;
        sd_error <= x"00";
        if wr = '1' then
          n := n + 1;
          writes <= n;
          for i in 0 to 511
          loop
            wi <= to_unsigned(i, 9);
            cycle;
            cycle;
            if fault /= 1 or i < 32 then
              disk(target)(i) := wd;
            end if;
          end loop;
          if fault = 2 then
            sd_error <= x"0C";
          end if;
        else
          for i in 0 to 511
          loop
            if MODE /= 4 or i < 200 then
              ri <= to_unsigned(i, 9);
              rd <= disk(target)(i);
              rv <= '1';
            end if;
            cycle;
            rv <= '0';
          end loop;
          if MODE = 7 then
            sd_error <= x"01";
          end if;
        end if;
        cycle;
        cycle;
        done <= '1';
        cycle;
        done <= '0';
      end if;
    end loop;
  end process;

  process
    procedure cycles (
      n : natural
    ) is
    begin
      for i in 1 to n
      loop
        wait until falling_edge(clk);
      end loop;
    end;
    procedure reboot is
    begin
      rst <= '1';
      cycles(4);
      rst <= '0';
      wait until boot = '1';
      cycles(2);
    end;
    procedure store is
    begin
      save <= '1';
      cycles(1);
      save <= '0';
      wait until busy = '0';
      cycles(2);
    end;
  begin
    reboot;
    if MODE = 1 then
      assert valid = '1' and restored = other_config and seq = 1
        report "Sequence rollover"
        severity failure;
    elsif MODE = 2 then
      assert valid = '1' and restored = other_config and seq = 4
        report "CRC fallback"
        severity failure;
    elsif MODE = 3 then
      assert valid = '1' and restored = DEFAULT_CONFIG and seq = 4
        report "Range fallback"
        severity failure;
    elsif MODE = 4 or MODE = 7 then
      assert valid = '0'
        report "Short/error read accepted"
        severity failure;
    else
      assert valid = '0' and writes = 0
        report "Blank card"
        severity failure;
      if MODE = 8 or MODE = 9 then
        if MODE = 9 then
          wait until writes = 1;
          wait until busy = '0';
          cycles(30);
          cur <= other_config;
          cycles(19);
          assert writes = 1
            report "Change after long idle saved before quiet interval"
            severity failure;
          wait until writes = 2;
        else
          cur <= other_config;
          wait until writes = 1;
        end if;
        wait until busy = '0';
        cycles(30);
        if MODE = 9 then
          assert writes = 2
            report "Autosave duplicated after long idle"
            severity failure;
        else
          assert writes = 1
            report "Autosave duplicated"
            severity failure;
        end if;
        assert valid = '1' and restored = other_config
          report "Autosave config mismatch"
          severity failure;
      else
        cur <= other_config;
        cycles(2);
        store;
        assert error = 0 and valid = '1' and restored = other_config and seq = 1 and writes = 1
          report "First save"
          severity failure;
        reboot;
        assert valid = '1' and restored = other_config and seq = 1
          report "Boot restore"
          severity failure;
        cur <= DEFAULT_CONFIG;
        cycles(2);
        if MODE = 5 then
          fault <= 1;
        elsif MODE = 6 then
          fault <= 2;
        end if;
        cycles(1);
        store;
        if MODE = 5 or MODE = 6 then
          assert error /= 0 and restored = other_config and seq = 1
            report "Failed save committed"
            severity failure;
          reboot;
          if MODE = 5 then
            assert valid = '1' and restored = other_config and seq = 1
              report "Interrupted copy destroyed previous config"
              severity failure;
          else
            assert valid = '1' and restored = DEFAULT_CONFIG and seq = 2
              report "A fully written but unacknowledged copy remains recoverable"
              severity failure;
          end if;
        else
          assert error = 0 and restored = DEFAULT_CONFIG and seq = 2 and writes = 2
            report "Second save"
            severity failure;
          reboot;
          assert valid = '1' and restored = DEFAULT_CONFIG and seq = 2
            report "Newest config"
            severity failure;
        end if;
      end if;
    end if;
    report "PASS: single configuration, A/B, CRC/ranges, interrupted write, restore and autosave mode " & integer'image(MODE);
    finish;
    wait;
  end process;

  process
  begin
    wait for 5 ms;
    assert false
      report "Config timeout"
      severity failure;
  end process;
end;
