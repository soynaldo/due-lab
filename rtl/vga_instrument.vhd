library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;
  use work.instrument_pkg.all;
  use work.instrument_assets.all;
  use work.instrument_surfaces.all;
-- Prueba38: copia de 28_interfaz_assets. La RAM de trazas guarda ya la fila escalada
-- (x37/32, hecho en instrument_preview) y cada traza se dibuja como intervalo [lo,hi];
-- mismos pixeles que la version original.

entity vga_instrument is
  port (
    clk, rst : in std_logic;
    cs : in channels_t;
    u : in ui_t;
    configured, failed : in std_logic;
    red, green, blue : out std_logic_vector(3 downto 0);
    hsync_n, vsync_n : out std_logic;
    -- Prueba38: estado del boton SD (al final: video_tb de la 28 conecta por posicion).
    sd_state : in sd_state_t := 0
  );
end;

architecture rtl of vga_instrument is
  signal x : natural range 0 to 799 := 0;
  signal y : natural range 0 to 524 := 0;
  signal start : std_logic;
  signal snap : ui_t := DEFAULT_UI;
  signal sd_snap : sd_state_t := 0;
  signal cfg : channels_t := DEFAULT_CHANNELS;
  type tile_ram_t is
 array(0 to 2399) of unsigned(11 downto 0);
  signal tiles : tile_ram_t := (others => to_unsigned(32, 12));
  type trace_ram_t is
 array(0 to 511) of unsigned(7 downto 0);
  signal traces : trace_ram_t := (others => to_unsigned(74, 8));
  signal font : font_t := FONT_ROM;
  signal masks : mask_t := MASK_ROM;
  signal tw, pw, tbusy, pbusy : std_logic;
  signal ta : natural range 0 to 4095;
  signal pa : natural range 0 to 511;
  signal td : unsigned(11 downto 0);
  signal pd : unsigned(7 downto 0);
  signal dense : std_logic_vector(1 downto 0);
  signal tile_q : unsigned(11 downto 0);
  signal font_q : unsigned(15 downto 0);
  signal mask_q : unsigned(7 downto 0);
  signal font_address : natural range 0 to 2239 := 0;
  signal mask_address : natural range 0 to 2047 := 0;
  signal mask_select : natural range 0 to 4 := 0;
  signal a0, b0, a1, b1 : unsigned(7 downto 0);
  signal mask_alpha0 : unsigned(2 downto 0) := (others => '0');
  signal mask_alpha1 : unsigned(1 downto 0) := (others => '0');
  signal p0, p1, p2 : std_logic := '0';
  signal x0, x1 : natural range 0 to 799 := 0;
  signal y0, y1 : natural range 0 to 524 := 0;
  signal role1 : natural range 0 to 15 := 0;
  signal color : rgb_t := (others => '0');
  signal hs, vs : std_logic := '1';
  signal graph_index : natural range 0 to 255 := 0;
  signal graph_error : natural range 0 to 38 := 0;
  signal previous_a, previous_b : unsigned(7 downto 0) := to_unsigned(74, 8);
  attribute ramstyle : string;
  attribute ramstyle of tiles, traces, font, masks : signal is
 "M9K";
  attribute multstyle : string;
  attribute multstyle of rtl : architecture is
 "logic";
  function between (
    v,
    a,
    b : integer
  ) return boolean is
  begin
    return (v >= a and v <= b) or (v >= b and v <= a);
  end;
begin
  start <= '1' when x = 16 and y = 480 else

 '0';
  text_builder : entity work.instrument_tiles
    port map (
      clk,
      rst,
      start,
      cs,
      u,
      configured,
      failed,
      sd_state,
      tw,
      ta,
      td,
      tbusy
    );
  preview : entity work.instrument_preview
    port map (
      clk,
      rst,
      start,
      cs,
      u.channel,
      pw,
      pa,
      pd,
      pbusy,
      dense
    );

  process (all)
    variable ma : integer;
    variable glyph : natural;
  begin
    glyph := to_integer(tile_q(7 downto 0));
    font_address <= 0;
    if glyph >= 32 and glyph <= 171 then
      font_address <= (glyph - 32) * 16 + y0 mod 16;
    end if;
    ma := icon_address(x, y, snap, cfg);
    mask_address <= 0;
    mask_select <= 0;
    if ma >= 0 then
      mask_address <= ma / 4;
      mask_select <= 1 + (ma mod 4);
    end if;
  end process;
  -- Lecturas registradas sin mux ni reset en la salida de cada ROM.

  process (clk)
  begin
    if rising_edge(clk) then
      font_q <= font(font_address);
      mask_q <= masks(mask_address);
    end if;
  end process;

  process (clk)
    variable addr, n : natural;
  begin
    if rising_edge(clk) then
      if tw = '1' then
        assert y >= 480 or rst = '1'
          report "Tiles escritos durante visible"
          severity failure;
        tiles(ta) <= td;
      end if;
      if pw = '1' then
        assert y >= 480 or rst = '1'
          report "Traza escrita durante visible"
          severity failure;
        traces(pa) <= pd;
      else
        n := 0;
        if x >= 96 and x < 408 then
          n := graph_index;
        end if;
        a0 <= traces(n);
      end if;
      n := 0;
      if x >= 96 and x < 408 then
        n := graph_index;
      end if;
      b0 <= traces(256 + n);
      addr := 0;
      if x < 640 and y < 480 then
        addr := (y / 16) * 80 + x / 8;
      end if;
      tile_q <= tiles(addr);
      mask_alpha0 <= to_unsigned(mask_select, 3);
      if p0 = '1' then
        role1 <= to_integer(tile_q(11 downto 8));
        a1 <= a0;
        b1 <= b0;
        case to_integer(mask_alpha0) is
          when 1 =>
            mask_alpha1 <= mask_q(7 downto 6);
          when 2 =>
            mask_alpha1 <= mask_q(5 downto 4);
          when 3 =>
            mask_alpha1 <= mask_q(3 downto 2);
          when 4 =>
            mask_alpha1 <= mask_q(1 downto 0);
          when others =>
            mask_alpha1 <= (others => '0');
        end case;
      end if;
    end if;
  end process;

  process (clk)
    variable t : theme_t;
    variable bg, fg : rgb_t;
    variable coverage : natural range 0 to 3;
    variable xx : natural range 0 to 799;
    variable yy : natural range 0 to 524;
    variable v, v1, lo_a, hi_a, lo_b, hi_b : unsigned(7 downto 0);
    variable alpha : natural range 0 to 3;
    variable tracea, traceb, haloa, halob : boolean;
  begin
    if rising_edge(clk) then
      p0 <= '1';
      p1 <= p0;
      p2 <= p1;
      if start = '1' then
        snap <= u;
        cfg <= cs;
        sd_snap <= sd_state;
      end if;
      x0 <= x;
      y0 <= y;
      if x = 95 then
        graph_index <= 0;
        graph_error <= 0;
      elsif x >= 96 and x < 407 then
        if graph_error >= 7 then
          graph_index <= graph_index + 1;
          graph_error <= graph_error - 7;
        else
          graph_error <= graph_error + 32;
        end if;
      end if;
      if x = 799 then
        x <= 0;
        if y = 524 then
          y <= 0;
        else
          y <= y + 1;
        end if;
      else
        x <= x + 1;
      end if;
      if x = 0 and y = 0 and rst = '0' then
        assert tbusy = '0' and pbusy = '0'
          report "UI excede blanking"
          severity failure;
      end if;
      if p0 = '1' then
        x1 <= x0;
        y1 <= y0;
      end if;
      if p1 = '1' then
        t := THEMES(snap.theme);
        xx := x1;
        yy := y1;
        bg := surface(xx, yy, snap, cfg, sd_snap);
        fg := bg;
        coverage := 0;
        if snap.settings = '0' and inside(xx, yy, 96, 201, 312, 149) then
          if xx = 96 or xx = 174 or xx = 252 or xx = 330 or yy = 201 or yy = 238 or yy = 275 or yy = 312 or yy = 349 then
            bg := t.border;
          end if;
          -- v: fila dentro de la grafica (0..148). Trazo: v en [lo,hi]. Halo: v en [lo-1,hi+1];
          -- solo importa fuera del trazo, donde equivale a la definicion original.
          v := resize(to_unsigned(yy, 10) - 201, 8);
          v1 := v + 1;
          if xx = 96 then
            lo_a := a1;
            hi_a := a1;
            lo_b := b1;
            hi_b := b1;
          else
            if a1 < previous_a then
              lo_a := a1;
              hi_a := previous_a;
            else
              lo_a := previous_a;
              hi_a := a1;
            end if;
            if b1 < previous_b then
              lo_b := b1;
              hi_b := previous_b;
            else
              lo_b := previous_b;
              hi_b := b1;
            end if;
          end if;
          tracea := v >= lo_a and v <= hi_a;
          traceb := v >= lo_b and v <= hi_b;
          haloa := v1 >= lo_a and v <= hi_a + 1;
          halob := v1 >= lo_b and v <= hi_b + 1;
          previous_a <= a1;
          previous_b <= b1;
          if dense(0) = '1' then
            tracea := tracea and xx mod 4 < 2;
            haloa := haloa and xx mod 4 < 2;
          end if;
          if dense(1) = '1' then
            traceb := traceb and xx mod 4 < 2;
            halob := halob and xx mod 4 < 2;
          end if;
          if haloa then
            fg := t.ch1;
            coverage := 1;
          end if;
          if halob then
            fg := t.ch2;
            coverage := 1;
          end if;
          if tracea then
            fg := t.ch1;
            coverage := 3;
          end if;
          if traceb then
            fg := t.ch2;
            coverage := 3;
          end if;
        end if;
        alpha := to_integer(mask_alpha1);
        if alpha > 0 then
          fg := icon_color(xx, yy, snap, t, sd_snap);
          coverage := alpha;
        end if;
        alpha := to_integer(font_q(15 - 2 * (xx mod 8) downto 14 - 2 * (xx mod 8)));
        if alpha > 0 then
          fg := ink(role1, t);
          coverage := alpha;
        end if;
        bg := blend(bg, fg, coverage);
        color <= bg;
        if xx >= 640 or yy >= 480 then
          color <= (others => '0');
        end if;
        hs <= '1';
        vs <= '1';
        if xx >= 656 and xx < 752 then
          hs <= '0';
        end if;
        if yy >= 490 and yy < 492 then
          vs <= '0';
        end if;
      end if;
      if p2 = '1' then
        red <= std_logic_vector(color(11 downto 8));
        green <= std_logic_vector(color(7 downto 4));
        blue <= std_logic_vector(color(3 downto 0));
        hsync_n <= hs;
        vsync_n <= vs;
      end if;
      if rst = '1' then
        graph_index <= 0;
        graph_error <= 0;
        x <= 0;
        y <= 0;
        p0 <= '0';
        p1 <= '0';
        p2 <= '0';
        red <= "0000";
        green <= "0000";
        blue <= "0000";
        hsync_n <= '1';
        vsync_n <= '1';
        snap <= DEFAULT_UI;
        cfg <= DEFAULT_CHANNELS;
      end if;
    end if;
  end process;
end;
