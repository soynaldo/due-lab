library ieee;
  use ieee.std_logic_1164.all;
-- MCP4921, SPI modo 0, MSB primero, VREF sin buffer, ganancia x1.
-- LDAC se mantiene fisicamente a GND: la actualizacion ocurre al subir CS.
-- Contrato valid/ready: una muestra se acepta en el flanco con ambos a '1'.

entity mcp4921_spi is
  generic (
    HALF_SCK_CYCLES : positive := 10
  );
  port (
    clk : in std_logic;
    rst : in std_logic;
    sample_data : in std_logic_vector(11 downto 0);
    sample_valid : in std_logic;
    sample_ready : out std_logic;
    sample_done : out std_logic;
    dac_cs_n : out std_logic;
    dac_sck : out std_logic;
    dac_sdi : out std_logic
  );
end entity;

architecture rtl of mcp4921_spi is
  type state_t is
 (
    IDLE, TRANSFER, HOLD_CS, GAP
  );
  signal state : state_t := IDLE;
  signal divider : natural range 0 to HALF_SCK_CYCLES - 1 := 0;
  signal bit_index : natural range 0 to 15 := 15;
  signal word_data : std_logic_vector(15 downto 0) := (others => '0');
  signal sck : std_logic := '0';
begin
  sample_ready <= '1' when state = IDLE and rst = '0' else

 '0';
  dac_sck <= sck;

  process (clk)
  begin
    if rising_edge(clk) then
      sample_done <= '0';
      if rst = '1' then
        state <= IDLE;
        divider <= 0;
        bit_index <= 15;
        word_data <= (others => '0');
        dac_cs_n <= '1';
        sck <= '0';
        dac_sdi <= '0';
      else
        case state is
          when IDLE =>
            dac_cs_n <= '1';
            sck <= '0';
            divider <= 0;
            if sample_valid = '1' then
              -- 0: canal A, 0: VREF sin buffer, 1: x1, 1: activo.
              word_data <= "0011" & sample_data;
              bit_index <= 15;
              dac_sdi <= '0';
              -- MSB de configuracion.
              dac_cs_n <= '0';
              state <= TRANSFER;
            end if;
          when TRANSFER =>
            if divider = HALF_SCK_CYCLES - 1 then
              divider <= 0;
              if sck = '0' then
                sck <= '1';
              -- El DAC captura SDI aqui.
              else
                sck <= '0';
                if bit_index = 0 then
                  state <= HOLD_CS;
                else
                  bit_index <= bit_index - 1;
                  dac_sdi <= word_data(bit_index - 1);
                end if;
              end if;
            else
              divider <= divider + 1;
            end if;
          when HOLD_CS =>
            if divider = HALF_SCK_CYCLES - 1 then
              divider <= 0;
              dac_cs_n <= '1';
              sample_done <= '1';
              state <= GAP;
            else
              divider <= divider + 1;
            end if;
          when GAP =>
            if divider = HALF_SCK_CYCLES - 1 then
              divider <= 0;
              state <= IDLE;
            else
              divider <= divider + 1;
            end if;
        end case;
      end if;
    end if;
  end process;
end architecture;
