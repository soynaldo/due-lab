library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;
  use std.env.all;
  use work.instrument_pkg.all;
-- Prueba38: copia de 37_configuracion/restore_tb.vhd; al restaurar las salidas quedan apagadas.

entity restore_tb is
end;

architecture test of restore_tb is
  signal clk : std_logic := '0';
  signal rst, load : std_logic := '1';
  signal channels, saved : channels_t := DEFAULT_CHANNELS;
  signal ui : ui_t;
  signal action : action_t := NONE;
begin
  clk <= not clk after 20 ns;
  dut : entity work.instrument_controller
    port map (
      clk,
      rst,
      '0',
      '0',
      '0',
      '0',
      '0',
      '0',
      0,
      0,
      channels,
      ui,
      load,
      saved,
      2,
      1,
      3,
      action,
      open
    );

  process
    procedure cycle is
    begin
      wait until falling_edge(clk);
    end;
  begin
    saved(0).frequency <= 3456;
    saved(1).frequency <= 7890;
    saved(1).enabled <= '0';
    cycle;
    rst <= '0';
    cycle;
    load <= '0';
    cycle;
    assert channels(0).frequency = 3456 and channels(1).frequency = 7890 and channels(0).enabled = '0' and channels(1).enabled = '0'
  and channels(0).vpp_mv = saved(0).vpp_mv and channels(1).center_mv = saved(1).center_mv and channels(1).wave = saved(1).wave and ui.theme = 2 and ui.channel = 1 and ui.step_index = 3 and ui.settings = '0'
      report "Controller restore"
      severity failure;
    action <= PLUS;
    cycle;
    action <= NONE;
    cycle;
    assert channels(1).frequency = 8890 and channels(0).frequency = 3456
      report "Restored channel and step not used"
      severity failure;
    report "PASS: outputs off after restore; restore both channels and UI selection without affecting independent controls";
    finish;
    wait;
  end process;
end;
