library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;
  use work.instrument_pkg.all;
-- Prueba38: aviso del boton SD. 1 guardando; al terminar config_store, 2 guardado (error=0)
-- o 3 error, durante NOTICE_CYCLES; despues 0. Una peticion se atiende solo si el gestor
-- esta en reposo y ya termino el arranque (las demas las ignora tambien config_store).

entity save_notice is
  generic (
    NOTICE_CYCLES : positive := 50000000
  );
  port (
    clk, rst, request, busy, boot : in std_logic;
    error : in unsigned(7 downto 0);
    state : out sd_state_t
  );
end;

architecture rtl of save_notice is
  signal s : sd_state_t := 0;
  signal started : std_logic := '0';
  signal notice : natural range 0 to NOTICE_CYCLES := 0;
begin
  state <= s;

  process (clk)
  begin
    if rising_edge(clk) then
      if rst = '1' then
        s <= 0;
        started <= '0';
        notice <= 0;
      elsif s = 1 then
        -- config_store pasa a ocupado el ciclo siguiente a la peticion; al volver a reposo su
        -- codigo de error da el resultado de la escritura y la relectura.
        if busy = '1' then
          started <= '1';
        elsif started = '1' then
          started <= '0';
          notice <= NOTICE_CYCLES;
          if error = 0 then
            s <= 2;
          else
            s <= 3;
          end if;
        end if;
      elsif request = '1' and busy = '0' and boot = '1' then
        s <= 1;
        started <= '0';
      elsif notice > 0 then
        notice <= notice - 1;
      else
        s <= 0;
      end if;
    end if;
  end process;
end;
