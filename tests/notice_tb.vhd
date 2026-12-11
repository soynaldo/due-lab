library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;
  use std.env.all;
  use work.instrument_pkg.all;
  use work.sd_types.all;
  use work.config_format.all;
-- Prueba38: aviso del boton SD con el config_store real (AUTOSAVE=false) y un modelo de
-- sectores como el de store_tb. FAULT=false: guardado correcto (estado 2); FAULT=true:
-- la tarjeta informa error al escribir (estado 3). Ambos avisos vuelven a 0 tras NOTICE.

entity notice_tb is
  generic (
    FAULT : boolean := false
  );
end;

architecture test of notice_tb is
  constant NOTICE : positive := 300;
  signal clk : std_logic := '0';
  signal rst : std_logic := '1';
  signal cur, restored : config_t := DEFAULT_CONFIG;
  signal save, loaded, boot, busy, valid, request, wr, done, rv : std_logic := '0';
  signal error, sd_error, rd, wd : unsigned(7 downto 0) := (others => '0');
  signal seq, lba : unsigned(31 downto 0);
  signal ri, wi : unsigned(8 downto 0) := (others => '0');
  signal state : sd_state_t;
  signal writes : natural := 0;
  type block_t is
 array(0 to 511) of unsigned(7 downto 0);
  type disk_t is
 array(0 to 1) of block_t;
begin
  clk <= not clk after 20 ns;
  store : entity work.config_store
    generic map (
      QUIET_CYCLES => 20, AUTOSAVE => false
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
      wd
    );
  dut : entity work.save_notice
    generic map (
      NOTICE
    )
    port map (
      clk,
      rst,
      save,
      busy,
      boot,
      error,
      state
    );

  process
    variable disk : disk_t := (others => (others => x"FF"));
    variable target : natural;
    procedure cycle is
    begin
      wait until rising_edge(clk);
      wait for 1 ns;
    end;
  begin
    loop
      wait until rising_edge(clk);
      done <= '0';
      rv <= '0';
      if request = '1' then
        target := to_integer(lba) - CONFIG_LBA;
        sd_error <= x"00";
        if wr = '1' then
          writes <= writes + 1;
          for i in 0 to 511
          loop
            wi <= to_unsigned(i, 9);
            cycle;
            cycle;
            disk(target)(i) := wd;
          end loop;
          if FAULT then
            sd_error <= x"0C";
          end if;
        else
          for i in 0 to 511
          loop
            ri <= to_unsigned(i, 9);
            rd <= disk(target)(i);
            rv <= '1';
            cycle;
            rv <= '0';
          end loop;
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
    variable n : natural;
  begin
    cycles(2);
    save <= '1';
    cycles(1);
    save <= '0';
    rst <= '0';
    cycles(1);
    -- Peticion durante el arranque: ignorada por el gestor y por el aviso.
    save <= '1';
    cycles(1);
    save <= '0';
    assert state = 0
      report "Aviso durante el arranque"
      severity failure;
    wait until boot = '1';
    cycles(2);
    assert writes = 0 and state = 0
      severity failure;
    cur.theme <= 2;
    save <= '1';
    cycles(1);
    save <= '0';
    cycles(1);
    assert state = 1
      report "Sin estado guardando"
      severity failure;
    -- Una segunda peticion mientras guarda no reinicia nada.
    save <= '1';
    cycles(1);
    save <= '0';
    wait until state /= 1;
    if FAULT then
      assert state = 3 and error /= 0
        report "Error de escritura sin aviso rojo"
        severity failure;
    else
      assert state = 2 and error = 0 and valid = '1' and restored.theme = 2
        report "Guardado sin aviso verde"
        severity failure;
    end if;
    assert writes = 1
      report "Peticion repetida durante el guardado"
      severity failure;
    n := 0;
    while state /= 0
    loop
      cycles(1);
      n := n + 1;
    end loop;
    assert n >= NOTICE and n <= NOTICE + 2
      report "Duracion del aviso " & integer'image(n)
      severity failure;
    report "PASS: aviso SD " & sd_state_t'image(2 + boolean'pos(FAULT)) & " durante " & integer'image(n) & " ciclos; arranque y peticion repetida ignorados";
    finish;
    wait;
  end process;

  process
  begin
    wait for 20 ms;
    assert false
      report "Timeout"
      severity failure;
  end process;
end;
