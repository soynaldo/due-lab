library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;
  use work.instrument_pkg.all;
-- Prueba38: copia de 28_interfaz_assets; +/- con un solo sumador y un solo clamp.
-- Salidas apagadas al arrancar y al restaurar; SAVE (boton SD) pide guardar.
-- Ensayo28: copia local de 17_touch_directo con repeticion al mantener - / +
-- y deteccion de toques robusta (reevaluar muestras, toque solo-levantar, rearme por silencio).

entity instrument_controller is
  generic (
    TOUCH_TIMEOUT : positive := 25000000;
    REPEAT_DELAY : positive := 10000000;
    -- 0.4 s a 25 MHz antes de repetir
    REPEAT_PERIOD : positive := 2500000;
    -- 0.1 s entre repeticiones
    REPEAT_FAST : positive := 1000000;
    -- 0.04 s tras REPEAT_RAMP repeticiones
    REPEAT_RAMP : positive := 8;
    REARM_GAP : positive := 1500000
  );
  -- 60 ms sin paquetes con el dedo apoyado = toque nuevo
  port (
    clk, rst, cw, ccw, click, long_press : in std_logic;
    touch_valid, touch_down : in std_logic;
    touch_x : in natural range 0 to 639;
    touch_y : in natural range 0 to 479;
    channels : out channels_t;
    ui : out ui_t;
    restore_valid : in std_logic := '0';
    restore_channels : in channels_t := DEFAULT_CHANNELS;
    restore_theme : in natural range 0 to 2 := 0;
    restore_channel : in natural range 0 to 1 := 0;
    restore_step : in natural range 0 to 3 := 1;
    remote_action : in action_t := NONE;
    -- Prueba38: pulso de un ciclo al tocar el boton SD.
    store_request : out std_logic
  );
end;

architecture rtl of instrument_controller is
  function off (
    c : channels_t
  ) return channels_t is
    variable r : channels_t := c;
  begin
    r(0).enabled := '0';
    r(1).enabled := '0';
    return r;
  end;
  constant BOOT_CHANNELS : channels_t := off(DEFAULT_CHANNELS);
  signal cs : channels_t := BOOT_CHANNELS;
  signal u : ui_t := DEFAULT_UI;
  signal previous_touch : std_logic := '0';
  signal age : natural range 0 to TOUCH_TIMEOUT := 0;
  signal pending : action_t := NONE;
  signal held : action_t := NONE;
  signal armed : std_logic := '0';
  signal hold_count : natural range 0 to REPEAT_DELAY := 0;
  signal repeats : natural range 0 to REPEAT_RAMP := 0;
  function increment (
    f,
    s : natural
  ) return positive is
  begin
    if f = 0 then
      case s is
        when 0 =>
          return 1;
        when 1 =>
          return 10;
        when 2 =>
          return 100;
        when others =>
          return 1000;
      end case;
    else
      case s is
        when 0 =>
          return 1;
        when 1 =>
          return 10;
        when others =>
          return 100;
      end case;
    end if;
  end;
begin
  channels <= cs;
  ui <= u;

  process (clk)
    variable a : action_t;
    variable c : natural range 0 to 1;
    variable value : integer range -1000 to 12000;
    variable limit : natural range 0 to 6600;
    variable lo, hi : natural range 0 to 10000;
    variable half : natural range 0 to 1651;
    variable next_focus : natural range 0 to 11;
    variable target : action_t;
    variable new_touch : boolean;
  begin
    if rising_edge(clk) then
      a := pending;
      if remote_action /= NONE then
        a := remote_action;
      end if;
      pending <= NONE;
      c := u.channel;
      store_request <= '0';
      if rst = '1' then
        cs <= BOOT_CHANNELS;
        u <= DEFAULT_UI;
        previous_touch <= '0';
        age <= 0;
        pending <= NONE;
        held <= NONE;
        hold_count <= 0;
        repeats <= 0;
        armed <= '0';
      elsif restore_valid = '1' then
        cs <= off(restore_channels);
        u <= DEFAULT_UI;
        u.theme <= restore_theme;
        u.channel <= restore_channel;
        u.step_index <= restore_step;
        pending <= NONE;
        held <= NONE;
        armed <= '0';
        previous_touch <= '0';
        age <= 0;
      else
        target := hit(touch_x, touch_y, u);
        -- Toque nuevo: primer paquete apoyado, o paquetes que vuelven tras un silencio
        -- (el paquete de levantar pudo perderse por ruido en la linea serie).
        new_touch := previous_touch = '0' or age >= REARM_GAP;
        if touch_valid = '1' and touch_down = '1' and (new_touch or armed = '1') then
          -- La primera muestra de un panel resistivo puede ser imprecisa: se reevalua
          -- cada muestra hasta encontrar un objetivo; se dispara una sola vez por toque.
          if target /= NONE then
            pending <= target;
            held <= target;
            armed <= '0';
            hold_count <= REPEAT_DELAY;
            repeats <= 0;
          else
            armed <= '1';
            held <= NONE;
          end if;
        elsif touch_valid = '1' and touch_down = '0' and (previous_touch = '0' or armed = '1') then
          -- Toque tan breve que solo llego el paquete de levantar, o ninguna muestra
          -- apoyada acerto: usar la posicion de levantar.
          pending <= target;
          armed <= '0';
        elsif previous_touch = '1' and (held = PLUS or held = MINUS) then
          -- Dedo aun apoyado sobre - / +: repetir con aceleracion.
          if hold_count = 0 then
            pending <= held;
            if repeats < REPEAT_RAMP then
              repeats <= repeats + 1;
              hold_count <= REPEAT_PERIOD;
            else
              hold_count <= REPEAT_FAST;
            end if;
          else
            hold_count <= hold_count - 1;
          end if;
        end if;
        if touch_valid = '1' then
          age <= 0;
          previous_touch <= touch_down;
          if touch_down = '0' then
            held <= NONE;
            armed <= '0';
          end if;
        elsif age < TOUCH_TIMEOUT then
          age <= age + 1;
        else
          previous_touch <= '0';
          held <= NONE;
          armed <= '0';
        end if;
        if long_press = '1' then
          u.settings <= '0';
          u.editing <= '0';
          pending <= NONE;
        else
          -- Touch has priority. All functions are reachable with encoder disconnected.
          if a = NONE then
            if click = '1' then
              if u.settings = '1' then
                a := GENERATOR;
              else
                case u.focus is
                  when 0|1|2 =>
                    u.editing <= not u.editing;
                  when 3 =>
                    a := W0;
                  when 4 =>
                    a := W1;
                  when 5 =>
                    a := W2;
                  when 6 =>
                    a := W3;
                  when 7 =>
                    if c = 0 then
                      a := RUN0;
                    else
                      a := RUN1;
                    end if;
                  when 8 =>
                    a := STEP;
                  when 9 =>
                    if c = 0 then
                      a := CH1;
                    else
                      a := CH0;
                    end if;
                  when 10 =>
                    a := SETTINGS;
                  when others =>
                    a := ALL_RUN;
                end case;
              end if;
            elsif cw = '1' or ccw = '1' then
              if u.settings = '1' then
                if cw = '1' then
                  if u.theme = 2 then
                    u.theme <= 0;
                  else
                    u.theme <= u.theme + 1;
                  end if;
                else
                  if u.theme = 0 then
                    u.theme <= 2;
                  else
                    u.theme <= u.theme - 1;
                  end if;
                end if;
              elsif u.editing = '1' and u.focus <= 2 then
                if cw = '1' then
                  a := PLUS;
                else
                  a := MINUS;
                end if;
              else
                next_focus := u.focus;
                if cw = '1' then
                  if u.focus = 11 then
                    next_focus := 0;
                  else
                    next_focus := u.focus + 1;
                  end if;
                else
                  if u.focus = 0 then
                    next_focus := 11;
                  else
                    next_focus := u.focus - 1;
                  end if;
                end if;
                u.focus <= next_focus;
                if (next_focus = 1 or next_focus = 2) and u.step_index = 3 then
                  u.step_index <= 2;
                end if;
              end if;
            end if;
          end if;
          case a is
            when CH0 =>
              u.channel <= 0;
              u.editing <= '0';
            when CH1 =>
              u.channel <= 1;
              u.editing <= '0';
            when RUN0 =>
              cs(0).enabled <= not cs(0).enabled;
            when RUN1 =>
              cs(1).enabled <= not cs(1).enabled;
            when ALL_RUN =>
              if cs(0).enabled = '1' and cs(1).enabled = '1' then
                cs(0).enabled <= '0';
                cs(1).enabled <= '0';
              else
                cs(0).enabled <= '1';
                cs(1).enabled <= '1';
              end if;
            when W0|W1|W2|W3 =>
              cs(c).wave <= to_unsigned(action_t'pos(a) - action_t'pos(W0), 2);
            when SETTINGS =>
              u.settings <= '1';
              u.editing <= '0';
            when GENERATOR =>
              u.settings <= '0';
              u.editing <= '0';
            when SAVE =>
              store_request <= '1';
            when THEME0|THEME1|THEME2 =>
              u.theme <= action_t'pos(a) - action_t'pos(THEME0);
            when FREQ =>
              u.focus <= 0;
              u.editing <= '0';
            when VPP|CENTER =>
              if a = VPP then
                u.focus <= 1;
              else
                u.focus <= 2;
              end if;
              u.editing <= '0';
              if u.step_index = 3 then
                u.step_index <= 2;
              end if;
            when STEP =>
              if u.focus = 0 then
                u.step_index <= (u.step_index + 1) mod 4;
              else
                if u.step_index >= 2 then
                  u.step_index <= 0;
                else
                  u.step_index <= u.step_index + 1;
                end if;
              end if;
            when PLUS|MINUS =>
              if u.focus <= 2 then
                -- Mismos limites que la version 28: frecuencia 1..10000; Vpp 0..min(2c,2(3300-c));
                -- centro (Vpp+1)/2..3300-(Vpp+1)/2.
                half := (cs(c).vpp_mv + 1) / 2;
                case u.focus is
                  when 0 =>
                    value := cs(c).frequency;
                    lo := 1;
                    hi := 10000;
                  when 1 =>
                    value := cs(c).vpp_mv;
                    lo := 0;
                    if cs(c).center_mv <= 1650 then
                      hi := 2 * cs(c).center_mv;
                    else
                      hi := 2 * (3300 - cs(c).center_mv);
                    end if;
                  when others =>
                    value := cs(c).center_mv;
                    lo := half;
                    hi := 3300 - half;
                end case;
                if a = PLUS then
                  value := value + increment(u.focus, u.step_index);
                else
                  value := value - increment(u.focus, u.step_index);
                end if;
                value := clamp(value, lo, hi);
                case u.focus is
                  when 0 =>
                    cs(c).frequency <= value;
                  when 1 =>
                    cs(c).vpp_mv <= value;
                  when others =>
                    cs(c).center_mv <= value;
                end case;
              end if;
            when others =>
              null;
          end case;
        end if;
      end if;
    end if;
  end process;
end;
