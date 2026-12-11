library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;
  use work.instrument_pkg.all;
  use work.sine_lut_pkg.all;
-- Prueba38: copia de 17_touch_directo; escribe la fila ya escalada x37/32 para vga_instrument.

entity instrument_preview is
  port (
    clk, rst, start : in std_logic;
    cs : in channels_t;
    selected : in natural range 0 to 1;
    we : out std_logic;
    address : out natural range 0 to 511;
    data : out unsigned(7 downto 0);
    busy : out std_logic;
    dense : out std_logic_vector(1 downto 0)
  );
end;

architecture rtl of instrument_preview is
  attribute multstyle : string;
  attribute multstyle of rtl : architecture is
 "dsp";
  type state_t is
(
    IDLE, DIV_START, DIV_WAIT, LOOKUP, BASE_WAVE, SCALE, OFFSET_CODE, WRITE_POINT
  );
  signal state : state_t := IDLE;
  signal configs : channels_t := DEFAULT_CHANNELS;
  signal ch : natural range 0 to 1 := 0;
  signal col : natural range 0 to 255 := 0;
  signal phase, step : unsigned(31 downto 0) := (others => '0');
  signal ds, dd : std_logic := '0';
  signal numerator, dq : unsigned(39 downto 0);
  signal denominator : unsigned(13 downto 0);
  signal sine : sine_lut_t := SINE_LUT;
  signal sq : unsigned(11 downto 0);
  signal base : signed(12 downto 0) := (others => '0');
  signal mid, amp : natural range 0 to 4095 := 0;
  signal product : signed(25 downto 0) := (others => '0');
  signal code : natural range 0 to 4095 := 0;
  signal d : std_logic_vector(1 downto 0) := "00";
  attribute romstyle : string;
  attribute romstyle of sine : signal is
 "M9K";
begin
  busy <= '0' when state = IDLE else

 '1';
  dense <= d;
  divide : entity work.unsigned_divider
    port map (
      clk,
      rst,
      ds,
      numerator,
      denominator,
      dq,
      dd
    );

  process (clk)
    variable q, n : integer;
    variable cp : unsigned(28 downto 0);
    variable row : unsigned(7 downto 0);
    variable ap : unsigned(27 downto 0);
  begin
    if rising_edge(clk) then
      we <= '0';
      ds <= '0';
      if rst = '1' then
        state <= IDLE;
        d <= "00";
      else
        case state is
          when IDLE =>
            if start = '1' then
              configs <= cs;
              denominator <= to_unsigned(cs(selected).frequency, 14);
              phase <= (others => '0');
              ch <= 0;
              col <= 0;
              state <= DIV_START;
              for i in 0 to 1
              loop
                if cs(i).frequency > 16 * cs(selected).frequency then
                  d(i) <= '1';
                else
                  d(i) <= '0';
                end if;
              end loop;
            end if;
          when DIV_START =>
            numerator <= shift_left(to_unsigned(configs(ch).frequency, 40), 25);
            ds <= '1';
            state <= DIV_WAIT;
            cp := to_unsigned(configs(ch).center_mv, 12) * to_unsigned(81344, 17);
            ap := to_unsigned(configs(ch).vpp_mv, 12) * to_unsigned(40672, 16);
            mid <= clamp(to_integer(resize(shift_right(cp + 32768, 16), 13)), 0, 4095);
            amp <= clamp(to_integer(resize(shift_right(ap + 32768, 16), 13)), 0, 4095);
          when DIV_WAIT =>
            if dd = '1' then
              step <= resize(dq, 32);
              state <= LOOKUP;
            end if;
          when LOOKUP =>
            sq <= sine(to_integer(phase(31 downto 22)));
            state <= BASE_WAVE;
          when BASE_WAVE =>
            q := to_integer(phase(31 downto 21));
            n := 0;
            case to_integer(configs(ch).wave) is
              when 0 =>
                n := to_integer(sq) - 2048;
              when 1 =>
                if phase(31) = '0' then
                  n := 1024;
                else
                  n := -1024;
                end if;
              when 2 =>
                if q < 1024 then
                  n := -1024 + q * 2;
                else
                  n := 3072 - q * 2;
                end if;
              when others =>
                n := -1024 + q;
            end case;
            if d(ch) = '1' then
              if col mod 2 = 0 then
                n := -1024;
              else
                n := 1024;
              end if;
            end if;
            if configs(ch).enabled = '0' then
              n := 0;
            end if;
            base <= to_signed(n, 13);
            state <= SCALE;
          when SCALE =>
            product <= base * to_signed(amp, 13);
            state <= OFFSET_CODE;
          when OFFSET_CODE =>
            code <= clamp(mid + to_integer(shift_right(product, 10)), 0, 4095);
            state <= WRITE_POINT;
          when WRITE_POINT =>
            we <= '1';
            address <= ch * 256 + col;
            row := to_unsigned(128 - (code + 16) / 32, 8);
            data <= resize(shift_right(shift_left(resize(row, 14), 5) + shift_left(resize(row, 14), 2) + resize(row, 14), 5), 8);
            phase <= phase + step;
            -- fila*37/32
            if col = 255 then
              if ch = 0 then
                ch <= 1;
                col <= 0;
                phase <= (others => '0');
                state <= DIV_START;
              else
                state <= IDLE;
              end if;
            else
              col <= col + 1;
              state <= LOOKUP;
            end if;
        end case;
      end if;
    end if;
  end process;
end;
