library ieee;use ieee.std_logic_1164.all;use ieee.numeric_std.all;
use std.textio.all;use ieee.std_logic_textio.all;use std.env.all;use work.instrument_pkg.all;
entity evidencia_ui_tb is end;
architecture test of evidencia_ui_tb is
 signal clk:std_logic:='0';signal rst:std_logic:='1';signal r,g,b:std_logic_vector(3 downto 0);signal hs,vs:std_logic;
 signal cs:channels_t:=DEFAULT_CHANNELS;signal u:ui_t:=DEFAULT_UI;
begin
 clk<=not clk after 20 ns;
 dut:entity work.vga_instrument port map(clk,rst,cs,u,'1','0',r,g,b,hs,vs,2);
 process
 file f:text open write_mode is "figuras/interfaz-final.hex";
 variable l:line;variable pixel:std_logic_vector(11 downto 0);
 begin
 wait until rising_edge(clk);wait until falling_edge(clk);rst<='0';
 for i in 1 to 4 loop wait until rising_edge(clk);wait for 1 ns;end loop;
 for frame in 1 to 2 loop
  for yy in 0 to 524 loop for xx in 0 to 799 loop
   pixel:=r&g&b;
   if xx<640 and yy<480 then if frame=2 then hwrite(l,pixel);writeline(f,l);end if;
   else assert pixel=x"000" report "Blanking" severity failure;end if;
   assert (hs='0')=(xx>=656 and xx<752) severity failure;
   assert (vs='0')=(yy>=490 and yy<492) severity failure;
   wait until rising_edge(clk);wait for 1 ns;
  end loop;end loop;
 end loop;
 file_close(f);report "PASS: evidencia de interfaz final obtenida del VHDL";finish;wait;
 end process;
end;
