library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;
-- Modelo de microSD en modo SPI, byte a byte, para simulacion.
-- MODE 0 SDSC v1 (CMD8 ilegal)  1 SDSC v2  2 SDHC v2  3 sin tarjeta  4 escritura rechazada
--      5 token de error en lectura  6 ACMD41 nunca listo  7 eco CMD8 incorrecto
--      8 sin token de lectura  9 ocupado sin fin tras escribir
-- Memoria: SECTORS sectores desde BASE, contenido inicial pattern(sector, i).

entity sd_card_model is
  generic (
    MODE : natural := 2;
    BASE : natural := 9216;
    SECTORS : natural := 4;
    READ_ONLY : boolean := false
  );
  port (
    sck, mosi, cs_n : in std_logic;
    miso : out std_logic;
    commands13, writes : out natural := 0;
    reads : out natural := 0
  );
end;

architecture model of sd_card_model is
  signal card_out : std_logic := '1';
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
begin
  miso <= 'H' when cs_n = '1' else

 card_out;
  -- Con CS alto, MOSI debe permanecer en 1.

  process (sck)
  begin
    if rising_edge(sck) and cs_n = '1' then
      assert mosi = '1'
        report "MOSI bajo con CS alto"
        severity failure;
    end if;
  end process;

  process
    type sector_t is
 array(0 to 511) of unsigned(7 downto 0);
    type disk_t is
 array(0 to SECTORS - 1) of sector_t;
    variable disk : disk_t;
    variable rx, tx : unsigned(7 downto 0);
    type q_t is
 array(0 to 600) of unsigned(7 downto 0);
    variable q : q_t;
    variable qh, qt : natural := 0;
    variable frame : unsigned(47 downto 0);
    variable fb : natural := 0;
    variable cmd : natural;
    variable arg : unsigned(31 downto 0);
    variable app, ready_card : boolean := false;
    variable acmd_count : natural := 0;
    variable receiving, busy : natural := 0;
    variable wsector : natural := SECTORS;
    variable sector : integer;
    variable c7 : unsigned(6 downto 0);
    variable n13, nw, nr : natural := 0;
    procedure push (
      b : unsigned(7 downto 0)
    ) is
    begin
      q(qt) := b;
      qt := qt + 1;
    end;
    impure function addr (
      a : unsigned(31 downto 0)
    ) return integer is
      variable s : natural;
    begin
      if MODE = 2 then
        s := to_integer(a);
      else
        assert a(8 downto 0) = 0
          report "Direccion SDSC no alineada"
          severity failure;
        s := to_integer(a(31 downto 9));
      end if;
      assert s >= BASE and s < BASE + SECTORS
        report "Sector fuera del modelo"
        severity failure;
      return s - BASE;
    end;
  begin
    for s in 0 to SECTORS - 1
    loop
      for i in 0 to 511
      loop
        disk(s)(i) := to_unsigned(((i * 37 + (BASE + s) * 11 + 5) mod 256), 8);
      end loop;
    end loop;
    card_out <= '1';
    loop
      -- un byte: MISO cambia tras el flanco de bajada, MOSI se toma en el de subida
      if qh < qt then
        tx := q(qh);
        qh := qh + 1;
      elsif busy > 0 then
        tx := x"00";
        busy := busy - 1;
      else
        tx := x"FF";
        qh := 0;
        qt := 0;
      end if;
      for i in 7 downto 0
      loop
        card_out <= tx(i);
        wait until rising_edge(sck);
        rx(i) := mosi;
        wait until falling_edge(sck);
      end loop;
      if cs_n = '0' and MODE /= 3 then
        if receiving > 0 then
          -- bloque de escritura: 512 datos + 2 CRC
          if receiving > 2 then
            disk(wsector)(514 - receiving) := rx;
          end if;
          receiving := receiving - 1;
          if receiving = 0 then
            nw := nw + 1;
            writes <= nw;
            wsector := SECTORS;
            if MODE = 4 then
              push(x"0B");
            else
              push(x"E5");
              if MODE = 9 then
                busy := 1000;
              else
                busy := 5;
              end if;
            end if;
          end if;
        elsif wsector < SECTORS and rx = x"FE" then
          receiving := 514;
        elsif fb > 0 or rx(7 downto 6) = "01" then
          frame := frame(39 downto 0) & rx;
          fb := fb + 1;
          if fb = 6 then
            fb := 0;
            cmd := to_integer(frame(45 downto 40));
            arg := frame(39 downto 8);
            if cmd = 0 or cmd = 8 then
              c7 := (others => '0');
              for k in 5 downto 1
              loop
                c7 := crc7_byte(c7, frame(k * 8 + 7 downto k * 8));
              end loop;
              assert frame(7 downto 0) = (c7 & '1')
                report "CRC7 incorrecto en CMD0/CMD8"
                severity failure;
            end if;
            push(x"FF");
            -- NCR de un byte
            case cmd is
              when 0 =>
                push(x"01");
                ready_card := false;
                wsector := SECTORS;
              when 8 =>
                if MODE = 0 then
                  push(x"05");
                else
                  push(x"01");
                  push(x"00");
                  push(x"00");
                  push(x"01");
                  if MODE = 7 then
                    push(x"AB");
                  else
                    push(x"AA");
                  end if;
                end if;
              when 55 =>
                if ready_card then
                  push(x"00");
                else
                  push(x"01");
                end if;
                app := true;
              when 41 =>
                assert app
                  report "ACMD41 sin CMD55"
                  severity failure;
                app := false;
                if MODE = 0 then
                  assert arg(30) = '0'
                    report "HCS en tarjeta v1"
                    severity failure;
                else
                  assert arg(30) = '1'
                    report "Falta HCS"
                    severity failure;
                end if;
                acmd_count := acmd_count + 1;
                if acmd_count >= 3 and MODE /= 6 then
                  ready_card := true;
                  push(x"00");
                else
                  push(x"01");
                end if;
              when 58 =>
                push(x"00");
                if MODE = 2 then
                  push(x"C0");
                else
                  push(x"80");
                end if;
                push(x"FF");
                push(x"80");
                push(x"00");
              when 16 =>
                assert MODE /= 2 and arg = 512
                  report "CMD16 inesperado"
                  severity failure;
                push(x"00");
              when 17 =>
                sector := addr(arg);
                nr := nr + 1;
                reads <= nr;
                push(x"00");
                push(x"FF");
                push(x"FF");
                if MODE = 5 then
                  push(x"08");
                elsif MODE /= 8 then
                  push(x"FE");
                  for i in 0 to 511
                  loop
                    push(disk(sector)(i));
                  end loop;
                  push(x"12");
                  push(x"34");
                end if;
              when 24 =>
                assert not READ_ONLY
                  report "Escritura en una prueba de solo lectura"
                  severity failure;
                wsector := addr(arg);
                push(x"00");
              when 13 =>
                n13 := n13 + 1;
                commands13 <= n13;
                push(x"00");
                push(x"00");
              when others =>
                assert false
                  report "Comando no esperado " & integer'image(cmd)
                  severity failure;
            end case;
          end if;
        end if;
      elsif cs_n = '1' then
        fb := 0;
        qh := 0;
        qt := 0;
      end if;
    end loop;
  end process;
end;
library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;
  use std.env.all;
  use work.instrument_pkg.all;
  use work.config_format.all;

entity config_spi_tb is
  generic (
    MODE : natural := 2
  );
end;

architecture test of config_spi_tb is
  signal clk : std_logic := '0';
  signal rst : std_logic := '1';
  signal current, restored : config_t := DEFAULT_CONFIG;
  signal save, loaded, boot, busy, valid, req, wr, done, rv, ready, init, hc, sck, mosi, cs_n, miso : std_logic := '0';
  signal error, se, rd, wd : unsigned(7 downto 0);
  signal seq, lba : unsigned(31 downto 0);
  signal idx : unsigned(8 downto 0);
  signal n13, nw, nr : natural;
  function target_config return config_t is
    variable c : config_t := DEFAULT_CONFIG;
  begin
    c.channels(0).frequency := 2345;
    c.channels(1).frequency := 789;
    c.theme := 2;
    c.channel := 1;
    c.step_index := 2;
    return c;
  end;
begin
  clk <= not clk after 20 ns;
  model : entity work.sd_card_model
    generic map (
      MODE => MODE, BASE => CONFIG_LBA, SECTORS => 2
    )
    port map (
      sck,
      mosi,
      cs_n,
      miso,
      n13,
      nw,
      nr
    );
  store : entity work.config_store
    generic map (
      QUIET_CYCLES => 20, AUTOSAVE => false
    )
    port map (
      clk,
      rst,
      current,
      save,
      restored,
      loaded,
      boot,
      busy,
      valid,
      error,
      seq,
      req,
      wr,
      lba,
      done,
      se,
      rv,
      idx,
      rd,
      idx,
      wd
    );
  sd : entity work.sd_spi
    generic map (
      POWER_CYCLES => 5, SLOW_HALF => 8, FAST_HALF => 4
    )
    port map (
      clk,
      rst,
      sck,
      mosi,
      cs_n,
      to_x01(miso),
      req,
      wr,
      lba,
      ready,
      done,
      se,
      init,
      hc,
      rv,
      rd,
      idx,
      wd
    );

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
  begin
    reboot;
    assert valid = '0' and nw = 0
      severity failure;
    current <= target_config;
    save <= '1';
    cycles(1);
    save <= '0';
    wait until busy = '0';
    cycles(2);
    assert valid = '1' and restored = target_config and seq = 1 and error = 0 and nw = 1 and n13 = 1
      report "SPI save/readback"
      severity failure;
    current <= DEFAULT_CONFIG;
    reboot;
    assert valid = '1' and restored = target_config and seq = 1 and loaded = '0'
      report "SPI reboot restore"
      severity failure;
    assert nw = 1
      report "Boot must never write in explicit-save mode"
      severity failure;
    report "PASS: configuration over real SPI model, verified write and reboot restore";
    finish;
    wait;
  end process;

  process
  begin
    wait for 30 ms;
    assert false
      report "SPI config timeout"
      severity failure;
  end process;
end;
