library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;
-- MB1: D8/98 + cuatro bytes de 7 bits. Las respuestas se reconocen SOLO fuera del paquete.

entity microtouch_parser is
  generic (
    TIMEOUT_CYCLES : positive := 2000000
  );
  port (
    clk, rst : in std_logic;
    data : in unsigned(7 downto 0);
    valid, uart_error : in std_logic;
    raw_x, raw_y : out unsigned(13 downto 0);
    down, event_valid : out std_logic;
    ack_ok, ack_bad, packet_error : out std_logic
  );
end;

architecture rtl of microtouch_parser is
  signal index : natural range 0 to 4 := 0;
  signal reply : natural range 0 to 2 := 0;
  signal age : natural range 0 to TIMEOUT_CYCLES := 0;
  signal reply_ok : std_logic := '0';
  signal xlo, xhi, ylo : unsigned(6 downto 0) := (others => '0');
  signal pressed : std_logic := '0';
begin

  process (clk)
  begin
    if rising_edge(clk) then
      event_valid <= '0';
      ack_ok <= '0';
      ack_bad <= '0';
      packet_error <= '0';
      if rst = '1' then
        index <= 0;
        reply <= 0;
        age <= 0;
        down <= '0';
        raw_x <= (others => '0');
        raw_y <= (others => '0');
      elsif uart_error = '1' then
        index <= 0;
        reply <= 0;
        age <= 0;
        packet_error <= '1';
      elsif valid = '1' then
        age <= 0;
        if data(7) = '1' then
          if index /= 0 then
            packet_error <= '1';
          end if;
          reply <= 0;
          if data = x"D8" or data = x"98" then
            pressed <= data(6);
            index <= 1;
          else
            index <= 0;
            packet_error <= '1';
          end if;
        elsif index /= 0 then
          case index is
            when 1 =>
              xlo <= data(6 downto 0);
              index <= 2;
            when 2 =>
              xhi <= data(6 downto 0);
              index <= 3;
            when 3 =>
              ylo <= data(6 downto 0);
              index <= 4;
            when others =>
              raw_x <= xhi & xlo;
              raw_y <= data(6 downto 0) & ylo;
              down <= pressed;
              event_valid <= '1';
              index <= 0;
          end case;
        elsif reply = 0 then
          if data = x"01" then
            reply <= 1;
          end if;
        elsif reply = 1 then
          reply_ok <= '0';
          if data = x"30" then
            reply_ok <= '1';
          end if;
          reply <= 2;
        else
          if data = x"0D" then
            if reply_ok = '1' then
              ack_ok <= '1';
            else
              ack_bad <= '1';
            end if;
            reply <= 0;
          else
            reply <= 0;
            ack_bad <= '1';
          end if;
        end if;
      elsif index /= 0 or reply /= 0 then
        if age = TIMEOUT_CYCLES then
          index <= 0;
          reply <= 0;
          age <= 0;
          packet_error <= '1';
        else
          age <= age + 1;
        end if;
      end if;
    end if;
  end process;
end;
