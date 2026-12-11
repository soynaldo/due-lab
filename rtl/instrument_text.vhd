library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;
  use work.instrument_pkg.all;
-- Prueba38: copia de 28_interfaz_assets; etiqueta SD con el color de su estado.

package instrument_text is
  -- descriptor: role23..21, quadrant20..19, big18, string17,
  -- string-id16..12, string-index11..6; literal glyph7..0.
  function make_cell (
    code,
    row,
    col : natural;
    cs : channels_t;
    u : ui_t;
    bc : bcd_array_t;
    configured,
    failed : std_logic;
    sd : sd_state_t := 0
  ) return unsigned;
end;

package body instrument_text is
  function number_position (
    idx : natural;
    voltage : boolean;
    freq : natural := 0
  ) return integer is
    variable d : integer range -1 to 7 := -1;
  begin
    if voltage then
      case idx is
        when 0 =>
          d := 3;
        when 1 =>
          return -2;
        when 2 =>
          d := 2;
        when 3 =>
          d := 1;
        when 4 =>
          d := 0;
        when others =>
          return -1;
      end case;
    elsif freq >= 1000 then
      if freq >= 10000 then
        case idx is
          when 0 =>
            d := 4;
          when 1 =>
            d := 3;
          when 2 =>
            return -2;
          when 3 =>
            d := 2;
          when 4 =>
            d := 1;
          when 5 =>
            d := 0;
          when others =>
            return -1;
        end case;
      else
        case idx is
          when 0 =>
            d := 3;
          when 1 =>
            return -2;
          when 2 =>
            d := 2;
          when 3 =>
            d := 1;
          when 4 =>
            d := 0;
          when others =>
            return -1;
        end case;
      end if;
    else
      if freq >= 100 then
        if idx < 3 then
          d := 2 - integer(idx);
        end if;
      elsif freq >= 10 then
        if idx < 2 then
          d := 1 - integer(idx);
        end if;
      elsif idx = 0 then
        d := 0;
      end if;
    end if;
    return d;
  end;
  function make_cell (
    code,
    row,
    col : natural;
    cs : channels_t;
    u : ui_t;
    bc : bcd_array_t;
    configured,
    failed : std_logic;
    sd : sd_state_t := 0
  ) return unsigned is
    variable role : natural range 0 to 7 := 0;
    variable k : natural range 0 to 127 := 0;
    variable sid : natural range 0 to 31 := 0;
    variable ch : natural range 0 to 1 := 0;
    variable idx : natural range 0 to 6 := 0;
    variable base : natural range 0 to 3 := 0;
    variable c : character := ' ';
    variable big, rom, num, volt : boolean := false;
    variable f : natural range 0 to 10000 := 0;
    variable quadrant : natural range 0 to 3 := 0;
    variable desc : unsigned(31 downto 0) := (others => '0');
    variable dp : integer range -2 to 7 := -1;
    variable h : natural range 0 to 79 := 0;
    variable dpos : natural range 0 to 15 := 15;
    variable qx : natural range 0 to 1 := 0;
  begin
    if code >= 32 then
      c := character'val(code);
      if row = 1 or row >= 28 then
        role := 1;
      end if;
      -- Modulos aun no disponibles en la barra lateral: etiqueta atenuada.
      if col < 6 and (row = 9 or row = 13) then
        role := 1;
      end if;
      if col < 6 and row = 17 then
        role := sd_role(sd);
      end if;
      if u.settings = '0' then
        if row = 11 or row = 16 or row = 20 or row = 27 then
          role := 1;
        end if;
        if row = 4 and col = 10 then
          role := 2;
        elsif row = 4 and col = 46 then
          role := 3;
        end if;
        if row = 23 and col >= 10 and col < 13 then
          role := 2;
        elsif row = 23 and col >= 16 and col < 19 then
          role := 3;
        end if;
      end if;
    else
      case code is
        when 1|2 =>
          ch := code - 1;
          base := ch * 3;
          role := 2 + ch;
          if ch = 0 then
            k := col - 11;
          else
            k := col - 47;
          end if;
          if k < 6 then
            idx := base;
            f := cs(ch).frequency;
            num := true;
          elsif k >= 7 and k < 10 then
            rom := true;
            sid := 1;
            if cs(ch).frequency >= 1000 then
              sid := 2;
            end if;
            k := k - 7;
          elsif k >= 11 and k < 16 then
            idx := base + 1;
            k := k - 11;
            num := true;
            volt := true;
          elsif k >= 17 and k < 20 then
            rom := true;
            sid := 3;
            k := k - 17;
          end if;
        when 3|4 =>
          ch := code - 3;
          k := col - 38;
          if ch = 1 then
            k := col - 74;
          end if;
          rom := true;
          if cs(ch).enabled = '1' then
            sid := 4;
            role := 4;
          else
            sid := 5;
            role := 5;
          end if;
        when 5|6|7 =>
          base := u.channel * 3;
          role := 0;
          big := true;
          h := col - 55;
          if code = 5 then
            idx := base;
            f := cs(u.channel).frequency;
            num := true;
          elsif code = 6 then
            idx := base + 1;
            num := true;
            volt := true;
          else
            idx := base + 2;
            num := true;
            volt := true;
          end if;
          -- El punto decimal ocupa media celda grande (8 px): mitad izquierda del glifo.
          if volt or (f >= 1000 and f < 10000) then
            dpos := 2;
          elsif f >= 10000 then
            dpos := 4;
          else
            dpos := 15;
          end if;
          if h < dpos then
            k := h / 2;
            qx := h mod 2;
          elsif h = dpos then
            k := dpos / 2;
            qx := 0;
          else
            k := (h + 1) / 2;
            qx := (h + 1) mod 2;
          end if;
          quadrant := ((row mod 2) * 2) + qx;
          if code = 6 or code = 7 then
            quadrant := (((row + 1) mod 2) * 2) + qx;
          end if;
        when 8 =>
          k := col - 10;
          role := 2 + u.channel;
          if k = 0 then
            c := 'C';
          elsif k = 1 then
            c := 'H';
          elsif k = 2 then
            if u.channel = 0 then
              c := '1';
            else
              c := '2';
            end if;
          elsif k >= 6 and u.focus < 3 then
            rom := true;
            sid := 6 + u.focus;
            k := k - 6;
          end if;
        when 9 =>
          k := col - 48;
          if k < 4 then
            case u.step_index is
              when 0 =>
                if k = 0 then
                  c := '1';
                end if;
              when 1 =>
                if k = 0 then
                  c := '1';
                elsif k = 1 then
                  c := '0';
                end if;
              when 2 =>
                if k = 0 then
                  c := '1';
                elsif k < 3 then
                  c := '0';
                end if;
              when others =>
                if k = 0 then
                  c := '1';
                else
                  c := '0';
                end if;
            end case;
          elsif k >= 5 then
            if u.focus = 0 then
              rom := true;
              sid := 1;
              k := k - 5;
            else
              if k = 5 then
                c := 'm';
              elsif k = 6 then
                c := 'V';
              end if;
            end if;
          end if;
        when 10 =>
          rom := true;
          k := col - 61;
          sid := 11;
          if cs(0).enabled = '1' and cs(1).enabled = '1' then
            sid := 10;
          end if;
        when 19 =>
          rom := true;
          k := col - 74;
          sid := 1;
          if cs(u.channel).frequency >= 1000 then
            sid := 2;
          end if;
        when 21|22 =>
          ch := code - 21;
          rom := true;
          sid := 16 + to_integer(cs(ch).wave);
          role := 2 + ch;
          if ch = 0 then
            k := col - 15;
          else
            k := col - 51;
          end if;
        when others =>
          null;
      end case;
    end if;
    if num then
      dp := number_position(k, volt, f);
    end if;
    if dp >= 0 then
      desc(31) := '1';
      desc(30 downto 28) := to_unsigned(dp, 3);
      desc(27 downto 24) := to_unsigned(idx, 4);
    elsif dp = -2 then
      c := '.';
    end if;
    desc(23 downto 21) := to_unsigned(role, 3);
    desc(20 downto 19) := to_unsigned(quadrant, 2);
    if big then
      desc(18) := '1';
    end if;
    if rom and k < 32 then
      desc(17) := '1';
      desc(16 downto 12) := to_unsigned(sid, 5);
      desc(11 downto 6) := to_unsigned(k, 6);
    else
      desc(7 downto 0) := to_unsigned(character'pos(c), 8);
    end if;
    return desc;
  end;
end;
