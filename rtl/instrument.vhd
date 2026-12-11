library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;
  use work.instrument_pkg.all;
  use work.config_format.all;

entity instrument is
  generic (
    UART_BIT_CYCLES : positive := 10417;
    AB_CYCLES : positive := 10000;
    SW_CYCLES : positive := 1500000;
    LONG_CYCLES : positive := 70000000;
    SD_POWER_CYCLES : positive := 2500000;
    SD_SLOW_HALF : positive := 32;
    SD_FAST_HALF : positive := 4;
    SAVE_QUIET_CYCLES : positive := 50000000;
    SAVE_NOTICE_CYCLES : positive := 50000000;
    DIAG_BIT_CYCLES : positive := 217;
    DIAG_PERIOD : positive := 25000000;
    DIAGNOSTIC : boolean := false
  );
  port (
    clk_100 : in std_logic;
    touch_rx : in std_logic;
    touch_tx : out std_logic;
    vga_r, vga_g, vga_b : out std_logic_vector(3 downto 0);
    vga_hsync_n, vga_vsync_n : out std_logic;
    dac0_cs_n, dac0_sck, dac0_sdi, dac1_cs_n, dac1_sck, dac1_sdi : out std_logic;
    sd_sck, sd_cmd, sd_dat3 : out std_logic;
    sd_dat0 : in std_logic;
    diag_rx : in std_logic;
    diag_tx : out std_logic
  );
end;

architecture rtl of instrument is
  signal reset_count : natural range 0 to 16 := 0;
  signal rst, cw, ccw, click, lp : std_logic;
  -- Reset propio del dominio ui_clk (sin camino desde clk_100, ver README: hold).
  signal ui_reset_count : natural range 0 to 4 := 0;
  signal rst_ui : std_logic;
  signal rdata, tdata : unsigned(7 downto 0);
  signal rv, re, ts, tr, ack, bad, configured, failed : std_logic;
  signal rx, ry : unsigned(13 downto 0);
  signal down, rawvalid, pressed, mappedvalid : std_logic;
  signal mx : natural range 0 to 639;
  signal my : natural range 0 to 479;
  signal ui_div : unsigned(1 downto 0) := (others => '0');
  signal ui_clk, events_clear : std_logic;
  signal events, event_inputs : std_logic_vector(4 downto 0) := (others => '0');
  signal ux : natural range 0 to 639 := 0;
  signal uy : natural range 0 to 479 := 0;
  signal ud : std_logic := '0';
  signal cs : channels_t;
  signal u : ui_t;
  signal tick, v0, v1, ready0, ready1 : std_logic;
  signal sample0, sample1 : unsigned(11 downto 0);
  signal restored_config : config_t := DEFAULT_CONFIG;
  signal present_config : config_t;
  signal load_config, config_boot, config_busy, config_valid, save_now, sd_req, sd_wr, sd_done, sd_rv, sd_ready, sd_init, sd_hc : std_logic;
  signal config_error, sd_error, sd_rd, sd_wd : unsigned(7 downto 0);
  signal config_seq, sd_lba : unsigned(31 downto 0);
  signal sd_index : unsigned(8 downto 0);
  signal diagnostic_action : action_t := NONE;
  signal button_save, save_request : std_logic;
  -- Aviso en el boton SD: 1 guardando, 2 guardado, 3 error; 2 y 3 durante SAVE_NOTICE_CYCLES (2 s).
  signal sd_state : sd_state_t;
begin
  -- Solo parametros: el estado encendido/apagado no se guarda (byte enable=0); al arrancar
  -- y al restaurar las salidas quedan apagadas. Se guarda al tocar el boton SD.

  process (all)
    variable c : config_t;
  begin
    c := capture(cs, u);
    c.channels(0).enabled := '0';
    c.channels(1).enabled := '0';
    present_config <= c;
  end process;
  save_request <= button_save or save_now;
  notice_unit : entity work.save_notice
    generic map (
      SAVE_NOTICE_CYCLES
    )
    port map (
      ui_clk,
      rst_ui,
      save_request,
      config_busy,
      config_boot,
      config_error,
      sd_state
    );
  persistence : entity work.config_store
    generic map (
      QUIET_CYCLES => SAVE_QUIET_CYCLES, AUTOSAVE => false
    )
    port map (
      ui_clk,
      rst_ui,
      present_config,
      save_request,
      restored_config,
      load_config,
      config_boot,
      config_busy,
      config_valid,
      config_error,
      config_seq,
      sd_req,
      sd_wr,
      sd_lba,
      sd_done,
      sd_error,
      sd_rv,
      sd_index,
      sd_rd,
      sd_index,
      sd_wd
    );
  sd : entity work.sd_spi
    generic map (
      POWER_CYCLES => SD_POWER_CYCLES, SLOW_HALF => SD_SLOW_HALF, FAST_HALF => SD_FAST_HALF
    )
    port map (
      ui_clk,
      rst_ui,
      sd_sck,
      sd_cmd,
      sd_dat3,
      sd_dat0,
      sd_req,
      sd_wr,
      sd_lba,
      sd_ready,
      sd_done,
      sd_error,
      sd_init,
      sd_hc,
      sd_rv,
      sd_rd,
      sd_index,
      sd_wd
    );
  -- DIAGNOSTIC=false excluye la consola UART de estado/acciones (diag_tx queda en reposo).
  diagnostics : if DIAGNOSTIC
generate
    diagnostic : entity work.config_diagnostic
      generic map (
        DIAG_BIT_CYCLES, DIAG_PERIOD
      )
      port map (
        ui_clk,
        rst_ui,
        diag_rx,
        diag_tx,
        present_config,
        config_boot,
        config_valid,
        config_busy,
        sd_init,
        config_error,
        config_seq,
        diagnostic_action,
        save_now
      );
  end generate;
  no_diagnostics : if not DIAGNOSTIC
generate
    diag_tx <= '1';
    diagnostic_action <= NONE;
    save_now <= '0';
  end generate;
  ui_clk <= ui_div(1);
  events_clear <= '1' when ui_div = 2 else

 '0';
  event_inputs <= cw & ccw & click & lp & mappedvalid;
  rst <= '1' when reset_count < 16 else

 '0';
  rst_ui <= '1' when ui_reset_count < 4 else

 '0';

  process (ui_clk)
  begin
    if rising_edge(ui_clk) then
      if ui_reset_count < 4 then
        ui_reset_count <= ui_reset_count + 1;
      end if;
    end if;
  end process;

  process (clk_100)
  begin
    if rising_edge(clk_100) then
      ui_div <= ui_div + 1;
      if reset_count < 16 then
        reset_count <= reset_count + 1;
      end if;
      if rst = '0' then
        if v0 = '1' then
          assert ready0 = '1'
            report "DAC0 ocupado"
            severity failure;
        end if;
        if v1 = '1' then
          assert ready1 = '1'
            report "DAC1 ocupado"
            severity failure;
        end if;
      end if;
    end if;
  end process;
  bridge : entity work.ui_events
    port map (
      clk_100,
      rst,
      events_clear,
      event_inputs,
      mx,
      my,
      pressed,
      events,
      ux,
      uy,
      ud
    );
  cw <= '0';
  ccw <= '0';
  click <= '0';
  lp <= '0';
  uart : entity work.touch_uart
    generic map (
      UART_BIT_CYCLES
    )
    port map (
      clk_100,
      rst,
      touch_rx,
      touch_tx,
      rdata,
      rv,
      re,
      tdata,
      ts,
      tr
    );
  parser : entity work.microtouch_parser
    port map (
      clk_100,
      rst,
      rdata,
      rv,
      re,
      rx,
      ry,
      down,
      rawvalid,
      ack,
      bad,
      open
    );
  init : entity work.touch_init
    port map (
      clk_100,
      rst,
      tr,
      ack,
      bad,
      tdata,
      ts,
      configured,
      failed
    );
  mapper : entity work.touch_mapper
    port map (
      clk_100,
      rst,
      rx,
      ry,
      down,
      rawvalid,
      mx,
      my,
      pressed,
      mappedvalid
    );
  controls : entity work.instrument_controller
    generic map (
      6250000
    )
    port map (
      ui_clk,
      rst_ui,
      events(4),
      events(3),
      events(2),
      events(1),
      events(0),
      ud,
      ux,
      uy,
      cs,
      u,
      load_config,
      restored_config.channels,
      restored_config.theme,
      restored_config.channel,
      restored_config.step_index,
      diagnostic_action,
      button_save
    );
  rate : entity work.sample_enable
    generic map (
      1000
    )
    port map (
      clk_100,
      rst,
      tick
    );
  ch0 : entity work.channel_engine
    port map (
      clk_100,
      rst,
      tick,
      cs(0),
      sample0,
      v0,
      open
    );
  ch1 : entity work.channel_engine
    port map (
      clk_100,
      rst,
      tick,
      cs(1),
      sample1,
      v1,
      open
    );
  video : entity work.vga_instrument
    port map (
      ui_clk,
      rst_ui,
      cs,
      u,
      configured,
      failed,
      vga_r,
      vga_g,
      vga_b,
      vga_hsync_n,
      vga_vsync_n,
      sd_state
    );
  dac0 : entity work.mcp4921_spi
    port map (
      clk_100,
      rst,
      std_logic_vector(sample0),
      v0,
      ready0,
      open,
      dac0_cs_n,
      dac0_sck,
      dac0_sdi
    );
  dac1 : entity work.mcp4921_spi
    port map (
      clk_100,
      rst,
      std_logic_vector(sample1),
      v1,
      ready1,
      open,
      dac1_cs_n,
      dac1_sck,
      dac1_sdi
    );
end;
