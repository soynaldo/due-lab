library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;
  use work.instrument_pkg.all;
  use work.sd_types.all;
  use work.config_format.all;
  use work.config_bytes.all;
-- Prueba38: misma interfaz y formato DPLCFG01 que 37_configuracion/rtl/config_store.vhd,
-- con menos lógica:
--  * La cabecera no se guarda: cada byte leído se valida y decodifica al llegar.
--  * Un solo registro "work" sirve de destino de lectura al arrancar y de copia
--    pendiente al guardar (nunca a la vez).
--  * Un solo multiplexor config_byte y una sola unidad CRC16 para preparar,
--    escribir y verificar. La verificación compara los 512 bytes releídos con los
--    escritos, CRC incluido.
--  * CHANGE_INPUT=true: el reposo se mide desde el ultimo pulso 'changed' del
--    controlador, sin copia 'observed' ni comparacion completa de la configuracion.

entity config_store is
  generic (
    QUIET_CYCLES : positive := 50000000;
    AUTOSAVE : boolean := true;
    CHANGE_INPUT : boolean := false
  );
  port (
    clk, rst : in std_logic;
    current : in config_t;
    save_request : in std_logic;
    restored : out config_t;
    load_valid, boot_done, busy, valid : out std_logic;
    error : out unsigned(7 downto 0);
    generation : out unsigned(31 downto 0);
    sd_request, sd_write : out std_logic;
    sd_lba : out unsigned(31 downto 0);
    sd_done : in std_logic;
    sd_error : in unsigned(7 downto 0);
    rd_valid : in std_logic;
    rd_index : in unsigned(8 downto 0);
    rd_data : in unsigned(7 downto 0);
    wr_index : in unsigned(8 downto 0);
    wr_data : out unsigned(7 downto 0);
    changed : in std_logic := '0'
  );
end;

architecture rtl of config_store is
  type state_t is
(
    READ_A, WAIT_A, READ_B, WAIT_B, BOOT_FINISH, IDLE, PREPARE, WRITE_SECTOR, WAIT_WRITE, VERIFY, WAIT_VERIFY
  );
  signal state : state_t := READ_A;
  signal chosen, work, observed : config_t := DEFAULT_CONFIG;
  -- seq: generación vigente. cand: generación leída (arranque) o la que se escribe (guardado).
  signal seq, cand : unsigned(31 downto 0) := (others => '0');
  signal bank, target : std_logic := '0';
  signal have, boot : std_logic := '0';
  signal crc : unsigned(15 downto 0) := (others => '0');
  signal low : unsigned(7 downto 0) := (others => '0');
  signal ok, last : std_logic := '0';
  signal pos : unsigned(8 downto 0) := (others => '0');
  signal quiet : natural range 0 to QUIET_CYCLES := 0;
  signal err : unsigned(7 downto 0) := (others => '0');
  signal index : unsigned(8 downto 0);
  signal expected : unsigned(7 downto 0);
  signal reading, decoding, stable : boolean;
begin
  restored <= chosen;
  valid <= have;
  boot_done <= boot;
  generation <= seq;
  error <= err;
  busy <= '0' when state = IDLE else

 '1';
  reading <= state = WAIT_A or state = WAIT_B or state = WAIT_VERIFY;
  decoding <= state = WAIT_A or state = WAIT_B;
  index <= pos when state = PREPARE else

 rd_index when reading else

 wr_index;
  -- Byte esperado en la posición index: cabecera, ceros o CRC final.
  expected <= crc(7 downto 0) when index = 510 else

 crc(15 downto 8) when index = 511 else

 header_byte(index, work, cand);
  wr_data <= expected;
  stable <= changed = '0' when CHANGE_INPUT else

 current = observed;

  process (clk)
    variable i : natural range 0 to 511;
    variable w : natural range 0 to 65535;
    variable n : natural range 0 to 1;
    procedure read_start (
      b : std_logic;
      next_state : state_t
    ) is
    begin
      sd_lba <= to_unsigned(CONFIG_LBA, 32);
      if b = '1' then
        sd_lba <= to_unsigned(CONFIG_LBA + 1, 32);
      end if;
      sd_request <= '1';
      sd_write <= '0';
      crc <= (others => '0');
      ok <= '1';
      last <= '0';
      state <= next_state;
    end;
  begin
    if rising_edge(clk) then
      sd_request <= '0';
      load_valid <= '0';
      if CHANGE_INPUT and changed = '1' then
        quiet <= 0;
      elsif not CHANGE_INPUT and current /= observed then
        observed <= current;
        quiet <= 0;
      elsif state /= IDLE then
        quiet <= 0;
      elsif quiet < QUIET_CYCLES then
        quiet <= quiet + 1;
      end if;
      if rd_valid = '1' and reading then
        i := to_integer(rd_index);
        if i = 511 then
          last <= '1';
        end if;
        if i < 510 then
          if decoding then
            crc <= crc16_byte(crc, rd_data);
          end if;
        end if;
        if not decoding then
          -- Verificación: cada byte debe coincidir con el escrito (CRC final incluido).
          if rd_data /= expected then
            ok <= '0';
          end if;
        elsif i < 8 or i >= 510 then
          if rd_data /= expected then
            ok <= '0';
          end if;
        -- magia DPLCFG01 / CRC16 del sector
        elsif i < 12 then
          cand <= rd_data & cand(31 downto 8);
        elsif i = 12 then
          if rd_data > 2 then
            ok <= '0';
          else
            work.theme <= to_integer(rd_data);
          end if;
        elsif i = 13 then
          if rd_data > 1 then
            ok <= '0';
          else
            work.channel <= to_integer(rd_data);
          end if;
        elsif i = 14 then
          if rd_data > 3 then
            ok <= '0';
          else
            work.step_index <= to_integer(rd_data);
          end if;
        elsif i >= 16 and i < 32 then
          n := to_integer(rd_index(3 downto 3));
          w := to_integer(rd_data & low);
          case to_integer(rd_index(2 downto 0)) is
            when 1 =>
              if w < 1 or w > 10000 then
                ok <= '0';
              else
                work.channels(n).frequency <= w;
              end if;
            when 3 =>
              if w > 3300 then
                ok <= '0';
              else
                work.channels(n).vpp_mv <= w;
              end if;
            when 5 =>
              if w > 3300 or work.channels(n).vpp_mv > 2 * w or work.channels(n).vpp_mv > 2 * (3300 - w) then
                ok <= '0';
              else
                work.channels(n).center_mv <= w;
              end if;
            when 6 =>
              if rd_data > 3 then
                ok <= '0';
              else
                work.channels(n).wave <= rd_data(1 downto 0);
              end if;
            when 7 =>
              if rd_data > 1 then
                ok <= '0';
              else
                work.channels(n).enabled <= rd_data(0);
              end if;
            when others =>
              low <= rd_data;
          end case;
        end if;
      end if;
      if rst = '1' then
        state <= READ_A;
        boot <= '0';
        have <= '0';
        seq <= (others => '0');
        chosen <= DEFAULT_CONFIG;
        err <= x"00";
        quiet <= 0;
        observed <= DEFAULT_CONFIG;
      else
        case state is
          when READ_A =>
            read_start('0', WAIT_A);
          when WAIT_A =>
            if sd_done = '1' then
              if sd_error = 0 and ok = '1' and last = '1' then
                chosen <= work;
                seq <= cand;
                bank <= '0';
                have <= '1';
              end if;
              if sd_error /= 0 then
                err <= sd_error;
              end if;
              state <= READ_B;
            end if;
          when READ_B =>
            read_start('1', WAIT_B);
          when WAIT_B =>
            if sd_done = '1' then
              if sd_error = 0 and ok = '1' and last = '1' and (have = '0' or newer(cand, seq)) then
                chosen <= work;
                seq <= cand;
                bank <= '1';
                have <= '1';
              end if;
              if sd_error /= 0 then
                err <= sd_error;
              end if;
              state <= BOOT_FINISH;
            end if;
          when BOOT_FINISH =>
            load_valid <= have;
            boot <= '1';
            state <= IDLE;
          when IDLE =>
            if save_request = '1' or (AUTOSAVE and quiet = QUIET_CYCLES and stable and (have = '0' or current /= chosen)) then
              work <= current;
              cand <= seq + 1;
              if have = '1' then
                target <= not bank;
              else
                target <= '0';
              end if;
              crc <= (others => '0');
              pos <= (others => '0');
              err <= x"00";
              state <= PREPARE;
            end if;
          when PREPARE =>
            crc <= crc16_byte(crc, expected);
            if pos = 509 then
              state <= WRITE_SECTOR;
            else
              pos <= pos + 1;
            end if;
          when WRITE_SECTOR =>
            sd_lba <= to_unsigned(CONFIG_LBA, 32);
            if target = '1' then
              sd_lba <= to_unsigned(CONFIG_LBA + 1, 32);
            end if;
            sd_write <= '1';
            sd_request <= '1';
            state <= WAIT_WRITE;
          when WAIT_WRITE =>
            if sd_done = '1' then
              if sd_error /= 0 then
                err <= sd_error;
                state <= IDLE;
              else
                state <= VERIFY;
              end if;
            end if;
          when VERIFY =>
            sd_lba <= to_unsigned(CONFIG_LBA, 32);
            if target = '1' then
              sd_lba <= to_unsigned(CONFIG_LBA + 1, 32);
            end if;
            sd_request <= '1';
            sd_write <= '0';
            ok <= '1';
            last <= '0';
            state <= WAIT_VERIFY;
          when WAIT_VERIFY =>
            if sd_done = '1' then
              if sd_error /= 0 then
                err <= sd_error;
              elsif ok = '0' or last = '0' then
                err <= x"C1";
              else
                chosen <= work;
                seq <= cand;
                bank <= target;
                have <= '1';
                err <= x"00";
              end if;
              state <= IDLE;
            end if;
        end case;
      end if;
    end if;
  end process;
end;
