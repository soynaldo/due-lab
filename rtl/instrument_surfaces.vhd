library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;
  use work.instrument_pkg.all;
  use work.instrument_assets.all;

package instrument_surfaces is
  function inside (
    x,
    y,
    l,
    t,
    w,
    h : natural
  ) return boolean;
  function rounded (
    x,
    y,
    l,
    t,
    w,
    h : natural
  ) return boolean;
  function blend (
    bg,
    fg : rgb_t;
    alpha : natural
  ) return rgb_t;
  function surface (
    x,
    y : natural;
    u : ui_t;
    cs : channels_t;
    sd : sd_state_t := 0
  ) return rgb_t;
  function icon_address (
    x,
    y : natural;
    u : ui_t;
    cs : channels_t
  ) return integer;
  function icon_color (
    x,
    y : natural;
    u : ui_t;
    t : theme_t;
    sd : sd_state_t := 0
  ) return rgb_t;
end;

package body instrument_surfaces is
  -- THIRD(s)=(s+1)/3 para s=0..63.
  type third_t is
 array(0 to 63) of unsigned(3 downto 0);
  function third_table return third_t is
    variable t : third_t;
  begin
    for s in 0 to 63
    loop
      t(s) := to_unsigned(((s + 1) / 3) mod 16, 4);
    end loop;
    return t;
  end;
  constant THIRD : third_t := third_table;
  function inside (
    x,
    y,
    l,
    t,
    w,
    h : natural
  ) return boolean is
  begin
    return x >= l and x < l + w and y >= t and y < t + h;
  end;
  function rounded (
    x,
    y,
    l,
    t,
    w,
    h : natural
  ) return boolean is
    variable dx, dy : natural range 0 to 639;
    variable cut : natural range 0 to 5;
  begin
    if not inside(x, y, l, t, w, h) then
      return false;
    end if;
    dx := x - l;
    dy := y - t;
    if dx > w - 1 - dx then
      dx := w - 1 - dx;
    end if;
    if dy > h - 1 - dy then
      dy := h - 1 - dy;
    end if;
    case dy is
      when 0 =>
        cut := 5;
      when 1 =>
        cut := 3;
      when 2 =>
        cut := 2;
      when 3|4 =>
        cut := 1;
      when others =>
        cut := 0;
    end case;
    return dx >= cut;
  end;
  function blend (
    bg,
    fg : rgb_t;
    alpha : natural
  ) return rgb_t is
    variable result : rgb_t;
    variable a, b : unsigned(3 downto 0);
    variable s : unsigned(5 downto 0);
  begin
    -- Prueba38: mismo resultado que (2a+b+1)/3 y (a+2b+1)/3, con una suma y una tabla
    -- de 6 bits por componente en lugar de dos divisores.
    for i in 0 to 2
    loop
      a := bg(i * 4 + 3 downto i * 4);
      b := fg(i * 4 + 3 downto i * 4);
      if alpha = 1 then
        s := resize(a, 6) + resize(a, 6) + resize(b, 6);
      else
        s := resize(a, 6) + resize(b, 6) + resize(b, 6);
      end if;
      case alpha is
        when 0 =>
          result(i * 4 + 3 downto i * 4) := a;
        when 1|2 =>
          result(i * 4 + 3 downto i * 4) := THIRD(to_integer(s));
        when others =>
          result(i * 4 + 3 downto i * 4) := b;
      end case;
    end loop;
    return result;
  end;
  function cut_at (
    d : natural
  ) return natural is
  begin
    case d is
      when 0 =>
        return 5;
      when 1 =>
        return 3;
      when 2 =>
        return 2;
      when 3|4 =>
        return 1;
      when others =>
        return 0;
    end case;
  end;
  function button (
    base : rgb_t;
    x,
    y,
    l,
    t,
    w,
    h : natural;
    border : rgb_t;
    theme : theme_t
  ) return rgb_t is
    variable dx, dy, row : natural range 0 to 639;
  begin
    -- Caller selected a bounding rectangle that contains this pixel.
    row := y - t;
    dx := x - l;
    dy := row;
    if dx > w - 1 - dx then
      dx := w - 1 - dx;
    end if;
    if dy > h - 1 - dy then
      dy := h - 1 - dy;
    end if;
    if dx < cut_at(dy) then
      return base;
    end if;
    if dy = 0 then
      return border;
    end if;
    if dx < 1 + cut_at(dy - 1) then
      return border;
    end if;
    if row < 8 then
      return theme.elevated;
    elsif row < 24 then
      if theme.card = x"FFF" then
        return x"EFF";
      elsif theme.card = x"112" then
        return x"113";
      else
        return x"123";
      end if;
    else
      return theme.card;
    end if;
  end;
  function surface (
    x,
    y : natural;
    u : ui_t;
    cs : channels_t;
    sd : sd_state_t := 0
  ) return rgb_t is
    variable t : theme_t;
    variable bg, b, active, border : rgb_t;
    variable left, top : natural range 0 to 639 := 0;
    variable width : natural range 0 to 640 := 0;
    variable height : natural range 0 to 480 := 0;
    variable found : boolean := false;
    -- Compartir UNA unidad de esquinas/sombreado entre todos los rectángulos.
    procedure select_box (
      l,
      tt,
      w,
      h : natural;
      edge : rgb_t
    ) is
    begin
      if inside(x, y, l, tt, w, h) then
        left := l;
        top := tt;
        width := w;
        height := h;
        border := edge;
        found := true;
      end if;
    end;
  begin
    t := THEMES(u.theme);
    bg := t.bg;
    active := t.ch1;
    if u.channel = 1 then
      active := t.ch2;
    end if;
    if y = 44 or x = 55 then
      bg := t.border;
    end if;
    b := t.border;
    if u.settings = '0' then
      b := t.accent;
    end if;
    select_box(6, 46, 44, 54, b);
    b := t.border;
    if u.settings = '1' then
      b := t.accent;
    end if;
    select_box(6, 410, 44, 54, b);
    -- LOG y PRO: modulos no disponibles (sin borde). SD: boton de guardado, color segun estado.
    for i in 0 to 1
    loop
      select_box(6, 110 + i * 64, 44, 54, t.card);
    end loop;
    select_box(6, 238, 44, 54, sd_border(sd,t));
    if u.settings = '1' then
      for i in 0 to 2
      loop
        b := t.border;
        if u.theme = i then
          b := t.accent;
        end if;
        select_box(78, 122 + i * 70, 532, 54, b);
      end loop;
      select_box(78, 395, 532, 44, t.border);
    else
      select_box(480, 4, 152, 36, t.border);
      for i in 0 to 1
      loop
        b := t.border;
        if u.channel = i then
          b := t.ch1;
          if i = 1 then
            b := t.ch2;
          end if;
        end if;
        select_box(66 + i * 287, 54, 222, 54, b);
        select_box(290 + i * 287, 54, 53, 54, t.border);
      end loop;
      for i in 0 to 3
      loop
        b := t.border;
        if to_integer(cs(u.channel).wave) = i then
          b := active;
        end if;
        select_box(66 + i * 144, 116, 134, 44, b);
      end loop;
      select_box(66, 168, 354, 218, t.border);
      for i in 0 to 2
      loop
        b := t.border;
        if u.focus = i then
          b := active;
        end if;
        select_box(430, 168 + i * 76, 202, 66, b);
      end loop;
      select_box(66, 394, 566, 58, t.border);
      -- Fondo de la tarjeta exterior bajo las esquinas de sus botones hijos.
      if inside(x, y, 332, 401, 292, 44) then
        bg := t.card;
      end if;
      select_box(332, 401, 136, 44, t.border);
      select_box(476, 401, 70, 44, t.border);
      select_box(554, 401, 70, 44, t.border);
    end if;
    if found then
      bg := button(bg, x, y, left, top, width, height, border, t);
    end if;
    if u.settings = '0' then
      if inside(x, y, 96, 201, 312, 149) then
        bg := t.bg;
      end if;
      for i in 0 to 1
      loop
        if inside(x, y, 75 + i * 287, 64, 3, 33) then
          bg := t.ch1;
          if i = 1 then
            bg := t.ch2;
          end if;
        end if;
      end loop;
      -- Simbolos - y + grandes como barras, centrados en sus botones.
      if inside(x, y, 501, 422, 20, 3) or inside(x, y, 579, 422, 20, 3) or inside(x, y, 588, 413, 3, 20) then
        bg := t.ink;
      end if;
    else
      for i in 0 to 2
      loop
        if inside(x, y, 450, 137 + i * 70, 140, 24) then
          if x < 485 then
            bg := THEMES(i).bg;
          elsif x < 520 then
            bg := THEMES(i).ch1;
          elsif x < 555 then
            bg := THEMES(i).ch2;
          else
            bg := THEMES(i).accent;
          end if;
        end if;
      end loop;
    end if;
    return bg;
  end;
  function mask_at (
    x,
    y,
    l,
    t,
    offset : natural
  ) return integer is
  begin
    if inside(x, y, l, t, 32, 32) then
      return integer(offset * 2 + (y - t) * 32 + x - l);
    else
      return -1;
    end if;
  end;
  function icon_address (
    x,
    y : natural;
    u : ui_t;
    cs : channels_t
  ) return integer is
    variable left, top : natural range 0 to 639 := 0;
    variable offset : natural range 0 to 4095 := 0;
    variable dx, dy : natural range 0 to 31;
    variable found : boolean := false;
    procedure choose (
      l,
      tt,
      o : natural
    ) is
    begin
      if inside(x, y, l, tt, 32, 32) then
        left := l;
        top := tt;
        offset := o;
        found := true;
      end if;
    end;
    variable shape_offset : natural;
  begin
    choose(12, 48, ICON_SINE);
    choose(12, 112, ICON_LOGIC);
    choose(12, 176, ICON_PROTO);
    choose(12, 240, ICON_SD);
    choose(12, 412, ICON_SETTINGS);
    if u.settings = '0' then
      choose(72, 122, ICON_SINE);
      choose(216, 122, ICON_SQUARE);
      choose(360, 122, ICON_TRIANGLE);
      choose(504, 122, ICON_SAW);
      for i in 0 to 1
      loop
        case to_integer(cs(i).wave) is
          when 0 =>
            shape_offset := ICON_SINE;
          when 1 =>
            shape_offset := ICON_SQUARE;
          when 2 =>
            shape_offset := ICON_TRIANGLE;
          when others =>
            shape_offset := ICON_SAW;
        end case;
        choose(244 + i * 287, 58, shape_offset);
      end loop;
    end if;
    if not found then
      return -1;
    end if;
    dx := x - left;
    dy := y - top;
    return offset * 2 + dy * 32 + dx;
  end;
  function icon_color (
    x,
    y : natural;
    u : ui_t;
    t : theme_t;
    sd : sd_state_t := 0
  ) return rgb_t is
  begin
    if x < 56 then
      if (y < 104 and u.settings = '0') or (y >= 404 and u.settings = '1') then
        return t.accent;
      end if;
      if y >= 238 and y < 292 then
        return sd_ink(sd, t);
      end if;
      if t.bg = x"EEF" then
        return x"BBC";
      elsif t.bg = x"001" then
        return x"334";
      else
        return x"345";
      end if;
    end if;
    if y < 110 then
      if x < 353 then
        return t.ch1;
      else
        return t.ch2;
      end if;
    end if;
    if u.channel = 0 then
      return t.ch1;
    else
      return t.ch2;
    end if;
  end;
end;
