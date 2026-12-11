library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;
-- Z, MS, FT. Tres intentos por comando; tras fallo reintenta a los 2 s sin bloquear RX.

entity touch_init is
  generic (
    WAIT_CYCLES : positive := 50000000;
    ACK_CYCLES : positive := 25000000;
    RETRY_CYCLES : positive := 200000000
  );
  port (
    clk, rst, tx_ready, ack_ok, ack_bad : in std_logic;
    tx_data : out unsigned(7 downto 0);
    tx_start : out std_logic;
    configured, failed : out std_logic
  );
end;

architecture rtl of touch_init is
  signal state : natural range 0 to 5 := 0;
  signal command : natural range 0 to 2 := 0;
  signal pos : natural range 0 to 3 := 0;
  signal tries : natural range 0 to 2 := 0;
  signal timer : natural range 0 to WAIT_CYCLES + ACK_CYCLES + RETRY_CYCLES := 0;
  function octet (
    c,
    p : natural
  ) return unsigned is
  begin
    if p = 0 then
      return x"01";
    end if;
    if c = 0 then
      if p = 1 then
        return x"5A";
      else
        return x"0D";
      end if;
    end if;
    if p = 1 then
      if c = 1 then
        return x"4D";
      else
        return x"46";
      end if;
    end if;
    if p = 2 then
      if c = 1 then
        return x"53";
      else
        return x"54";
      end if;
    end if;
    return x"0D";
  end;
begin
  configured <= '1' when state = 4 else

 '0';
  failed <= '1' when state = 5 else

 '0';

  process (clk)
  begin
    if rising_edge(clk) then
      tx_start <= '0';
      if rst = '1' then
        state <= 0;
        timer <= 0;
        command <= 0;
        pos <= 0;
        tries <= 0;
        tx_data <= (others => '0');
      else
        case state is
          when 0 =>
            if timer = WAIT_CYCLES - 1 then
              timer <= 0;
              state <= 1;
            else
              timer <= timer + 1;
            end if;
          when 1 =>
            if tx_ready = '1' then
              tx_data <= octet(command, pos);
              tx_start <= '1';
              state <= 2;
            end if;
          when 2 =>
            if tx_ready = '0' then
              state <= 3;
            end if;
          when 3 =>
            if tx_ready = '1' then
              if (command = 0 and pos = 2) or pos = 3 then
                if ack_ok = '1' then
                  timer <= 0;
                  if command = 2 then
                    state <= 4;
                  else
                    command <= command + 1;
                    pos <= 0;
                    tries <= 0;
                    state <= 1;
                  end if;
                elsif ack_bad = '1' or timer = ACK_CYCLES - 1 then
                  timer <= 0;
                  pos <= 0;
                  if tries = 2 then
                    state <= 5;
                  else
                    tries <= tries + 1;
                    state <= 1;
                  end if;
                else
                  timer <= timer + 1;
                end if;
              else
                pos <= pos + 1;
                state <= 1;
              end if;
            end if;
          when 5 =>
            if timer = RETRY_CYCLES - 1 then
              timer <= 0;
              command <= 0;
              pos <= 0;
              tries <= 0;
              state <= 1;
            else
              timer <= timer + 1;
            end if;
          when others =>
            null;
        end case;
      end if;
    end if;
  end process;
end;
