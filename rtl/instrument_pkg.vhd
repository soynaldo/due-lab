library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;
-- Prueba38: copia de 28_interfaz_assets con la accion SAVE (boton SD de la barra lateral).

package instrument_pkg is
  subtype rgb_t is
 unsigned(11 downto 0);
  type channel_t is record

    frequency : natural range 1 to 10000;
    vpp_mv : natural range 0 to 3300;
    center_mv : natural range 0 to 3300;
    wave : unsigned(1 downto 0);
    enabled : std_logic;
  end record;
  type channels_t is
 array(0 to 1) of channel_t;
  constant DEFAULT_CHANNELS : channels_t := ((1000, 1650, 1650, "00", '1'), (750, 1000, 1650, "10", '1'));
  type ui_t is record

    channel : natural range 0 to 1;
    focus : natural range 0 to 11;
    theme : natural range 0 to 2;
    settings, editing : std_logic;
    step_index : natural range 0 to 3;
  end record;
  constant DEFAULT_UI : ui_t := (0, 0, 0, '0', '0', 1);
  type action_t is
 (
    NONE, CH0, CH1, RUN0, RUN1, ALL_RUN, W0, W1, W2, W3, FREQ, VPP, CENTER, STEP, MINUS, PLUS, SETTINGS, GENERATOR, THEME0, THEME1, THEME2, SAVE
  );
  subtype bcd_t is
 unsigned(27 downto 0);
  type bcd_array_t is
 array(0 to 6) of bcd_t;
  type theme_t is record

    bg, card, elevated, border, ch1, ch2, accent, on_color, off_color, ink, muted : rgb_t;
  end record;
  type themes_t is
 array(0 to 2) of theme_t;
  -- Valores RGB444 sugeridos por Reynaldo en docs/paletas.md.
  constant THEMES : themes_t :=
 (
  (
 x"012",
 x"123",
 x"234",
 x"345",
 x"FC6",
 x"4DF",
 x"4DF",
 x"6DA",
 x"E44",
 x"EFF",
 x"9AB"
 ),
  (
 x"EEF",
 x"FFF",
 x"DEF",
 x"BCD",
 x"D70",
 x"08C",
 x"08C",
 x"096",
 x"C33",
 x"112",
 x"456"
 ),
  (
 x"001",
 x"112",
 x"124",
 x"335",
 x"F93",
 x"2DF",
 x"88F",
 x"1C8",
 x"E45",
 x"FFF",
 x"9AB"
 )
 );
  function ink (
    role : natural;
    t : theme_t
  ) return rgb_t;
  -- Prueba38: boton SD. Estado 0 normal, 1 guardando, 2 guardado, 3 error.
  subtype sd_state_t is
 natural range 0 to 3;
  function sd_ink (
    sd : sd_state_t;
    t : theme_t
  ) return rgb_t;
  function sd_border (
    sd : sd_state_t;
    t : theme_t
  ) return rgb_t;
  function sd_role (
    sd : sd_state_t
  ) return natural;
  function hit (
    x,
    y : natural;
    u : ui_t
  ) return action_t;
  function clamp (
    v,
    lo,
    hi : integer
  ) return integer;
  function digit (
    v : unsigned(3 downto 0)
  ) return character;
end;

package body instrument_pkg is
  function sd_ink (
    sd : sd_state_t;
    t : theme_t
  ) return rgb_t is
  begin
    case sd is
      when 0 =>
        return t.ink;
      when 1 =>
        return t.accent;
      when 2 =>
        return t.on_color;
      when others =>
        return t.off_color;
    end case;
  end;
  function sd_border (
    sd : sd_state_t;
    t : theme_t
  ) return rgb_t is
  begin
    if sd = 0 then
      return t.border;
    else
      return sd_ink(sd, t);
    end if;
  end;
  function sd_role (
    sd : sd_state_t
  ) return natural is
  begin
    case sd is
      when 0 =>
        return 0;
      when 1 =>
        return 6;
      when 2 =>
        return 4;
      when others =>
        return 5;
    end case;
  end;
  function ink (
    role : natural;
    t : theme_t
  ) return rgb_t is
  begin
    case role is
      when 0 =>
        return t.ink;
      when 1 =>
        return t.muted;
      when 2 =>
        return t.ch1;
      when 3 =>
        return t.ch2;
      when 4 =>
        return t.on_color;
      when 5 =>
        return t.off_color;
      when 6 =>
        return t.accent;
      when others =>
        return t.border;
    end case;
  end;
  function clamp (
    v,
    lo,
    hi : integer
  ) return integer is
  begin
    if v < lo then
      return lo;
    elsif v > hi then
      return hi;
    else
      return v;
    end if;
  end;
  function digit (
    v : unsigned(3 downto 0)
  ) return character is
  begin
    return character'val(48 + to_integer(v));
  end;
  function hit (
    x,
    y : natural;
    u : ui_t
  ) return action_t is
  begin
    if x >= 6 and x < 50 then
      if y >= 46 and y < 100 then
        return GENERATOR;
      elsif y >= 238 and y < 292 then
        return SAVE;
      elsif y >= 410 and y < 464 then
        return SETTINGS;
      end if;
    end if;
    if u.settings = '1' then
      if x >= 78 and x < 610 then
        if y >= 122 and y < 176 then
          return THEME0;
        elsif y >= 192 and y < 246 then
          return THEME1;
        elsif y >= 262 and y < 316 then
          return THEME2;
        elsif y >= 395 and y < 439 then
          return GENERATOR;
        end if;
      end if;
      return NONE;
    end if;
    if x >= 480 and x < 632 and y >= 4 and y < 40 then
      return ALL_RUN;
    end if;
    if y >= 54 and y < 108 then
      if x >= 66 and x < 288 then
        return CH0;
      elsif x >= 290 and x < 343 then
        return RUN0;
      elsif x >= 353 and x < 575 then
        return CH1;
      elsif x >= 577 and x < 630 then
        return RUN1;
      end if;
    end if;
    if y >= 116 and y < 160 then
      if x >= 66 and x < 200 then
        return W0;
      elsif x >= 210 and x < 344 then
        return W1;
      elsif x >= 354 and x < 488 then
        return W2;
      elsif x >= 498 and x < 632 then
        return W3;
      end if;
    end if;
    if x >= 430 and x < 632 then
      if y >= 168 and y < 234 then
        return FREQ;
      elsif y >= 244 and y < 310 then
        return VPP;
      elsif y >= 320 and y < 386 then
        return CENTER;
      end if;
    end if;
    if y >= 401 and y < 445 then
      if x >= 332 and x < 468 then
        return STEP;
      elsif x >= 476 and x < 546 then
        return MINUS;
      elsif x >= 554 and x < 624 then
        return PLUS;
      end if;
    end if;
    return NONE;
  end;
end;
