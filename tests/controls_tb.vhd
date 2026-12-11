library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;
  use std.env.all;
  use work.instrument_pkg.all;
-- Prueba38: copia de 28_interfaz_assets/controls_tb.vhd. Salidas apagadas al arrancar y
-- boton SD (barra lateral) que pide guardar en ambas vistas.

entity controls_tb is
end;

architecture test of controls_tb is
  signal clk : std_logic := '0';
  signal rst, v, down : std_logic := '0';
  signal x : natural range 0 to 639 := 0;
  signal y : natural range 0 to 479 := 0;
  signal cs : channels_t;
  signal u : ui_t;
  signal store_req : std_logic;
  signal saves : natural := 0;
begin
  clk <= not clk after 20 ns;
  dut : entity work.instrument_controller
    generic map (
      10000, 200, 50, 20, 2, 30
    )
    port map (
      clk,
      rst,
      '0',
      '0',
      '0',
      '0',
      v,
      down,
      x,
      y,
      cs,
      u,
      '0',
      DEFAULT_CHANNELS,
      0,
      0,
      1,
      NONE,
      store_req
    );

  process (clk)
  begin
    if rising_edge(clk) then
      if store_req = '1' then
        saves <= saves + 1;
      end if;
    end if;
  end process;

  process
    variable released : natural;
    procedure packet (
      xx,
      yy : natural;
      d : std_logic
    ) is
    begin
      wait until falling_edge(clk);
      x <= xx;
      y <= yy;
      down <= d;
      v <= '1';
      wait until falling_edge(clk);
      v <= '0';
      for i in 1 to 9
      loop
        wait until falling_edge(clk);
      end loop;
    end;
    procedure tap (
      xx,
      yy : natural
    ) is
    begin
      wait until falling_edge(clk);
      x <= xx;
      y <= yy;
      v <= '1';
      down <= '1';
      wait until falling_edge(clk);
      v <= '0';
      for i in 1 to 4
      loop
        wait until falling_edge(clk);
      end loop;
      v <= '1';
      down <= '0';
      wait until falling_edge(clk);
      v <= '0';
      wait until falling_edge(clk);
    end;
  begin
    rst <= '1';
    wait until falling_edge(clk);
    rst <= '0';
    wait until falling_edge(clk);
    assert cs(0).enabled = '0' and cs(1).enabled = '0'
      report "Salidas encendidas al arrancar"
      severity failure;
    tap(28, 265);
    assert saves = 1 and cs(0).enabled = '0'
      report "Boton SD no pide guardar"
      severity failure;
    tap(28, 237);
    tap(28, 292);
    assert saves = 1
      report "Guardado fuera del boton SD"
      severity failure;
    tap(150, 80);
    tap(300, 80);
    assert cs(0).enabled = '1'
      report "RUN0"
      severity failure;
    tap(400, 80);
    assert u.channel = 1
      severity failure;
    tap(500, 190);
    tap(590, 420);
    assert cs(1).frequency = 760 and cs(0).frequency = 1000
      severity failure;
    tap(245, 135);
    assert cs(1).wave = 1 and cs(0).wave = 0
      severity failure;
    tap(600, 80);
    assert cs(1).enabled = '1' and cs(0).enabled = '1'
      severity failure;
    tap(450, 270);
    tap(590, 420);
    assert cs(1).vpp_mv = 1010 and cs(0).vpp_mv = 1650
      severity failure;
    tap(28, 425);
    assert u.settings = '1'
      severity failure;
    tap(150, 285);
    assert u.theme = 2
      severity failure;
    tap(28, 265);
    assert saves = 2 and u.settings = '1'
      report "Boton SD en ajustes"
      severity failure;
    tap(150, 415);
    assert u.settings = '0'
      severity failure;
    assert hit(205, 135, u) = NONE and hit(345, 80, u) = NONE
      severity failure;
    -- Mantener + sobre la frecuencia de CH2: una pulsacion inmediata y repeticiones
    -- tras REPEAT_DELAY; al soltar se detiene.
    tap(500, 190);
    assert cs(1).frequency = 760
      severity failure;
    wait until falling_edge(clk);
    x <= 590;
    y <= 420;
    down <= '1';
    for i in 1 to 60
    loop
      v <= '1';
      wait until falling_edge(clk);
      v <= '0';
      for j in 1 to 9
      loop
        wait until falling_edge(clk);
      end loop;
    end loop;
    v <= '1';
    down <= '0';
    wait until falling_edge(clk);
    v <= '0';
    for i in 1 to 5
    loop
      wait until falling_edge(clk);
    end loop;
    -- 600 ciclos: 1 + (600-200)/... >= 1+2+10 repeticiones de 10 Hz.
    assert cs(1).frequency >= 760 + 130
      report "Sin repeticion al mantener +"
      severity failure;
    released := cs(1).frequency;
    for i in 1 to 400
    loop
      wait until falling_edge(clk);
    end loop;
    assert cs(1).frequency = released
      report "Repeticion continua tras soltar"
      severity failure;
    assert cs(0).frequency = 1000
      severity failure;
    -- Toque tan breve que solo llega el paquete de levantar: cuenta en su posicion.
    packet(560, 135, '0');
    assert cs(1).wave = 3
      report "Toque solo-levantar perdido"
      severity failure;
    -- Primera muestra en el hueco entre botones; la siguiente acierta en Seno.
    packet(205, 135, '1');
    assert cs(1).wave = 3
      severity failure;
    packet(130, 135, '1');
    packet(130, 135, '1');
    packet(130, 135, '0');
    assert cs(1).wave = 0
      report "Toque con primera muestra imprecisa perdido"
      severity failure;
    -- Paquete de levantar perdido: tras un silencio con el dedo 'apoyado', el
    -- siguiente toque se reconoce como nuevo.
    packet(150, 80, '1');
    assert u.channel = 0
      severity failure;
    for i in 1 to 40
    loop
      wait until falling_edge(clk);
    end loop;
    packet(400, 80, '1');
    packet(400, 80, '0');
    assert u.channel = 1
      report "Toque tras levantar perdido"
      severity failure;
    -- Muchas muestras del mismo toque (sin llegar a repetir) suman un solo paso.
    released := cs(1).frequency;
    for i in 1 to 8
    loop
      packet(590, 420, '1');
    end loop;
    packet(590, 420, '0');
    assert cs(1).frequency = released + 10
      report "Toque contado mas de una vez"
      severity failure;
    report "PASS: salidas apagadas al arrancar, boton SD guarda (2 pulsos), touch layout v4, independent CH2, gaps, wave, DC, amplitude, themes and hold-to-repeat, robust taps";
    finish;
    wait;
  end process;
end;
