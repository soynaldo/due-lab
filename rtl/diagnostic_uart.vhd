library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;
-- UART 8N1; RX sincronizado, confirmacion de start a medio bit, stop verificado.

entity diagnostic_uart is
  generic (
    BIT_CYCLES : positive := 217
  );
  port (
    clk, rst, rx : in std_logic;
    tx : out std_logic;
    rx_data : out unsigned(7 downto 0);
    rx_valid, rx_error : out std_logic;
    tx_data : in unsigned(7 downto 0);
    tx_start : in std_logic;
    tx_ready : out std_logic
  );
end;

architecture rtl of diagnostic_uart is
  signal r1, r2 : std_logic := '1';
  signal state : natural range 0 to 3 := 0;
  signal rc, tc : natural range 0 to BIT_CYCLES - 1 := 0;
  signal rb : natural range 0 to 7 := 0;
  signal tb : natural range 0 to 9 := 0;
  signal rshift : unsigned(7 downto 0) := (others => '0');
  signal tshift : std_logic_vector(9 downto 0) := (others => '1');
  signal busy : std_logic := '0';
  attribute altera_attribute : string;
  attribute altera_attribute of r1, r2 : signal is
 "-name SYNCHRONIZER_IDENTIFICATION FORCED";
begin
  assert BIT_CYCLES >= 4
    severity failure;
  tx <= tshift(tb) when busy = '1' else

 '1';
  tx_ready <= not busy;

  process (clk)
  begin
    if rising_edge(clk) then
      r1 <= rx;
      r2 <= r1;
      rx_valid <= '0';
      rx_error <= '0';
      if rst = '1' then
        state <= 0;
        rc <= 0;
        rb <= 0;
        busy <= '0';
        tc <= 0;
        tb <= 0;
        rx_data <= (others => '0');
      else
        case state is
          when 0 =>
            if r2 = '0' then
              rc <= BIT_CYCLES / 2 - 1;
              state <= 1;
            end if;
          when 1 =>
            if rc = 0 then
              if r2 = '0' then
                rc <= BIT_CYCLES - 1;
                rb <= 0;
                state <= 2;
              else
                state <= 0;
              end if;
            else
              rc <= rc - 1;
            end if;
          when 2 =>
            if rc = 0 then
              rshift(rb) <= r2;
              rc <= BIT_CYCLES - 1;
              if rb = 7 then
                state <= 3;
              else
                rb <= rb + 1;
              end if;
            else
              rc <= rc - 1;
            end if;
          when others =>
            if rc = 0 then
              state <= 0;
              if r2 = '1' then
                rx_data <= rshift;
                rx_valid <= '1';
              else
                rx_error <= '1';
              end if;
            else
              rc <= rc - 1;
            end if;
        end case;
        if busy = '0' then
          if tx_start = '1' then
            tshift <= '1' & std_logic_vector(tx_data) & '0';
            busy <= '1';
            tb <= 0;
            tc <= BIT_CYCLES - 1;
          end if;
        elsif tc = 0 then
          if tb = 9 then
            busy <= '0';
          else
            tb <= tb + 1;
            tc <= BIT_CYCLES - 1;
          end if;
        else
          tc <= tc - 1;
        end if;
      end if;
    end if;
  end process;
end;
