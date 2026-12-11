library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;
-- Controlador microSD en modo SPI (modo 0, MSB primero), pensado para ocupar poca logica.
-- Inicializa SD v1/v2, SDSC/SDHC; lee (CMD17) y escribe (CMD24) sectores de 512 bytes.
-- Sin bufer interno:
--   lectura:   cada byte sale con rd_valid='1', rd_data y su posicion en index.
--   escritura: index indica el byte que se enviara; wr_data debe ser valido 2 ciclos despues
--              de cada cambio de index (permite una RAM con salida registrada).
-- No calcula CRC16 de datos (en SPI la tarjeta no lo exige): la integridad la dan los
-- formatos de nivel superior (CRC de recursos y de presets).

entity sd_spi is
  generic (
    POWER_CYCLES : positive := 2500000;
    -- 100 ms a 25 MHz antes de los clocks iniciales
    SLOW_HALF : positive := 32;
    -- 390 kHz durante la inicializacion
    FAST_HALF : positive := 4;
    -- 3,125 MHz despues
    INIT_TRIES : positive := 4000;
    -- pares CMD55/ACMD41, ~1,6 s a 390 kHz
    TOKEN_TRIES : positive := 65535;
    -- bytes esperando el token de lectura, ~170 ms
    BUSY_TRIES : positive := 262143
  );
  -- bytes de ocupado tras escribir, ~670 ms
  port (
    clk, rst : in std_logic;
    sck, mosi, cs_n : out std_logic;
    miso : in std_logic;
    request, write : in std_logic;
    lba : in unsigned(31 downto 0);
    ready, done : out std_logic;
    error : out unsigned(7 downto 0);
    initialized, high_capacity : out std_logic;
    rd_valid : out std_logic;
    rd_data : out unsigned(7 downto 0);
    index : out unsigned(8 downto 0);
    wr_data : in unsigned(7 downto 0)
  );
end;

architecture rtl of sd_spi is
  type state_t is
(
    S_POWER, S_CLOCKS, S_CMD, S_R1, S_EXTRA, S_END,
    D_CMD0, D_CMD8, D_CMD8X, D_CMD55, D_CMD41, D_CMD58, D_CMD58X, D_CMD16,
    S_IDLE, D_RW, S_TOKEN, S_DATA_IN, S_CRC_IN, S_WGAP, S_WTOKEN, S_DATA_OUT, S_CRC_OUT, S_DRESP, S_BUSY, D_CMD13, D_CMD13X,
    S_FAIL
  );
  signal state, ret, nxt : state_t := S_POWER;
  -- motor de bytes
  signal start, bdone, active, clock_q, fast : std_logic := '0';
  signal m1, m2 : std_logic := '1';
  signal tx, txq, rxq, rx : unsigned(7 downto 0) := (others => '1');
  signal bitno : natural range 0 to 7 := 7;
  signal half : natural range 0 to SLOW_HALF - 1 := 0;
  -- secuenciador
  signal inflight : std_logic := '0';
  signal settle : natural range 0 to 2 := 0;
  signal frame : unsigned(47 downto 0) := (others => '1');
  signal cmd_no : natural range 0 to 63 := 0;
  signal n : natural range 0 to 2500000 := 0;
  signal tries : natural range 0 to INIT_TRIES + 15 := 0;
  signal r1 : unsigned(7 downto 0) := (others => '1');
  signal extra : unsigned(31 downto 0) := (others => '1');
  signal v2, hc, cs_q, pending, writing, init_ok, op : std_logic := '0';
  signal pending_lba : unsigned(31 downto 0) := (others => '0');
  signal pending_write : std_logic := '0';
  signal err : unsigned(7 downto 0) := (others => '0');
  attribute altera_attribute : string;
  attribute altera_attribute of m1, m2 : signal is
 "-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS";
begin
  sck <= clock_q;
  cs_n <= not cs_q;
  error <= err;
  high_capacity <= hc;
  initialized <= init_ok;
  ready <= '1' when state = S_IDLE else

 '0';
  -- SPI modo 0: MOSI cambia con SCK bajo; MISO (sincronizado) se toma al subir SCK.

  process (clk)
  begin
    if rising_edge(clk) then
      m1 <= miso;
      m2 <= m1;
      bdone <= '0';
      if rst = '1' then
        active <= '0';
        clock_q <= '0';
        mosi <= '1';
        half <= 0;
        bitno <= 7;
      elsif active = '0' then
        clock_q <= '0';
        mosi <= '1';
        if start = '1' then
          txq <= tx;
          rxq <= (others => '1');
          mosi <= tx(7);
          bitno <= 7;
          half <= 0;
          active <= '1';
        end if;
      elsif (fast = '1' and half = FAST_HALF - 1) or (fast = '0' and half = SLOW_HALF - 1) then
        half <= 0;
        if clock_q = '0' then
          clock_q <= '1';
          rxq <= rxq(6 downto 0) & m2;
        else
          clock_q <= '0';
          if bitno = 0 then
            rx <= rxq;
            bdone <= '1';
            active <= '0';
            mosi <= '1';
          else
            bitno <= bitno - 1;
            txq <= txq(6 downto 0) & '1';
            mosi <= txq(6);
          end if;
        end if;
      else
        half <= half + 1;
      end if;
    end if;
  end process;

  process (clk)
    procedure xfer (
      b : unsigned(7 downto 0)
    ) is
    begin
      tx <= b;
      start <= '1';
      inflight <= '1';
    end;
    -- Envia un comando completo (precedido de un byte de separacion) y espera R1.
    procedure command (
      c : natural;
      arg : unsigned(31 downto 0);
      crc : unsigned(7 downto 0);
      then_go : state_t
    ) is
    begin
      frame <= to_unsigned(64 + c, 8) & arg & crc;
      cmd_no <= c;
      ret <= then_go;
      n <= 0;
      cs_q <= '1';
      state <= S_CMD;
    end;
    -- Fin de transaccion: CS alto y 8 clocks; luego nxt.
    procedure finish (
      go : state_t
    ) is
    begin
      nxt <= go;
      state <= S_END;
    end;
    -- Un fallo termina la operacion en curso (si la hay) con un unico done.
    procedure fail (
      code : natural
    ) is
    begin
      err <= to_unsigned(code, 8);
      if op = '1' or pending = '1' then
        done <= '1';
      end if;
      op <= '0';
      pending <= '0';
      finish(S_FAIL);
    end;
    variable got : boolean;
    variable b : unsigned(7 downto 0);
    variable block_lba : unsigned(31 downto 0);
  begin
    if rising_edge(clk) then
      start <= '0';
      done <= '0';
      rd_valid <= '0';
      got := inflight = '1' and bdone = '1';
      if got then
        inflight <= '0';
      end if;
      b := rx;
      if n < 512 then
        index <= to_unsigned(n, 9);
      end if;
      if rst = '1' then
        state <= S_POWER;
        n <= 0;
        inflight <= '0';
        cs_q <= '0';
        fast <= '0';
        err <= (others => '0');
        hc <= '0';
        v2 <= '0';
        init_ok <= '0';
        pending <= '0';
        op <= '0';
        pending_write <= '0';
        pending_lba <= (others => '0');
        writing <= '0';
      else
        -- Una peticion nunca se pierde: si llega fuera de S_IDLE queda pendiente. En S_FAIL provoca
        -- un reintento de inicializacion. Se admite una sola peticion en curso; cada una da un done.
        if request = '1' and state /= S_IDLE and pending = '0' then
          pending <= '1';
          pending_write <= write;
          pending_lba <= lba;
        end if;
        case state is
          when S_POWER =>
            cs_q <= '0';
            if n = POWER_CYCLES - 1 then
              n <= 0;
              state <= S_CLOCKS;
            else
              n <= n + 1;
            end if;
          when S_CLOCKS => -- 80 clocks con CS y MOSI altos
            if got then
              if n = 9 then
                tries <= 0;
                command(0, x"00000000", x"95", D_CMD0);
              else
                n <= n + 1;
              end if;
            elsif inflight = '0' then
              xfer(x"FF");
            end if;
          when S_CMD => -- byte 0: separacion FF; bytes 1..6: trama
            if got then
              if n = 6 then
                n <= 0;
                state <= S_R1;
              else
                n <= n + 1;
                if n > 0 then
                  frame <= frame(39 downto 0) & x"FF";
                end if;
              end if;
            elsif inflight = '0' then
              if n = 0 then
                xfer(x"FF");
              else
                xfer(frame(47 downto 40));
              end if;
            end if;
          when S_R1 => -- hasta 10 bytes esperando bit7=0
            if got then
              if b(7) = '0' then
                r1 <= b;
                n <= 0;
                state <= ret;
              elsif n = 9 then
                r1 <= b;
                state <= ret;
                n <= 0;
              else
                n <= n + 1;
              end if;
            elsif inflight = '0' then
              xfer(x"FF");
            end if;
          when S_EXTRA => -- 4 bytes tras R1 (R7 de CMD8, OCR de CMD58) o 1 (R2 de CMD13)
            if got then
              extra <= extra(23 downto 0) & b;
              if n = 0 then
                state <= nxt;
              else
                n <= n - 1;
              end if;
            elsif inflight = '0' then
              xfer(x"FF");
            end if;
          when S_END =>
            if got then
              state <= nxt;
              n <= 0;
            elsif inflight = '0' then
              cs_q <= '0';
              xfer(x"FF");
            end if;
          when D_CMD0 => -- debe responder "idle" (01); reintenta unas veces
            if r1 = x"01" then
              command(8, x"000001AA", x"87", D_CMD8);
            elsif tries = 15 then
              fail(1);
            else
              tries <= tries + 1;
              command(0, x"00000000", x"95", D_CMD0);
            end if;
          when D_CMD8 =>
            if r1(7) = '1' then
              fail(8);
            elsif r1(2) = '1' then
              v2 <= '0';
              tries <= 0;
              command(55, x"00000000", x"01", D_CMD55);
            -- SD v1: CMD8 ilegal
            else
              v2 <= '1';
              n <= 3;
              nxt <= D_CMD8X;
              state <= S_EXTRA;
            end if;
          when D_CMD8X =>
            if extra(11 downto 0) /= x"1AA" then
              fail(2);
            else
              tries <= 0;
              command(55, x"00000000", x"01", D_CMD55);
            end if;
          when D_CMD55 =>
            if r1(7) = '1' or (r1 and x"FE") /= 0 then
              fail(3);
            else
              command(41, '0' & v2 & "000000" & x"000000", x"01", D_CMD41);
            end if;
          when D_CMD41 =>
            if r1 = x"00" then
              if v2 = '1' then
                command(58, x"00000000", x"01", D_CMD58);
              else
                command(16, x"00000200", x"01", D_CMD16);
              end if;
            elsif r1 /= x"01" then
              fail(5);
            elsif tries = INIT_TRIES then
              fail(4);
            else
              tries <= tries + 1;
              command(55, x"00000000", x"01", D_CMD55);
            end if;
          when D_CMD58 =>
            if r1 /= x"00" then
              fail(6);
            else
              n <= 3;
              nxt <= D_CMD58X;
              state <= S_EXTRA;
            end if;
          when D_CMD58X => -- OCR bit31 listo, bit30 CCS
            if extra(31) = '0' then
              fail(6);
            elsif extra(30) = '1' then
              hc <= '1';
              fast <= '1';
              init_ok <= '1';
              finish(S_IDLE);
            else
              command(16, x"00000200", x"01", D_CMD16);
            end if;
          when D_CMD16 =>
            if r1 /= x"00" then
              fail(7);
            else
              hc <= '0';
              fast <= '1';
              init_ok <= '1';
              finish(S_IDLE);
            end if;
          when S_IDLE =>
            cs_q <= '0';
            if request = '1' or pending = '1' then
              if pending = '1' then
                writing <= pending_write;
                block_lba := pending_lba;
              else
                writing <= write;
                block_lba := lba;
              end if;
              pending <= '0';
              op <= '1';
              err <= (others => '0');
              if (pending = '1' and pending_write = '1') or (pending = '0' and write = '1') then
                if hc = '1' then
                  command(24, block_lba, x"01", D_RW);
                else
                  command(24, block_lba(22 downto 0) & "000000000", x"01", D_RW);
                end if;
              else
                if hc = '1' then
                  command(17, block_lba, x"01", D_RW);
                else
                  command(17, block_lba(22 downto 0) & "000000000", x"01", D_RW);
                end if;
              end if;
            end if;
          when D_RW =>
            if r1 /= x"00" then
              fail(9);
            elsif writing = '1' then
              n <= 0;
              state <= S_WGAP;
            else
              n <= 0;
              state <= S_TOKEN;
            end if;
          when S_TOKEN =>
            if got then
              if b = x"FE" then
                n <= 0;
                state <= S_DATA_IN;
              elsif b(7 downto 4) = "0000" then
                fail(11);
              -- token de error de datos
              elsif n = TOKEN_TRIES then
                fail(10);
              else
                n <= n + 1;
              end if;
            elsif inflight = '0' then
              xfer(x"FF");
            end if;
          when S_DATA_IN =>
            if got then
              rd_valid <= '1';
              rd_data <= b;
              if n = 511 then
                n <= 0;
                state <= S_CRC_IN;
              else
                n <= n + 1;
              end if;
            elsif inflight = '0' then
              xfer(x"FF");
            end if;
          when S_CRC_IN =>
            if got then
              if n = 1 then
                done <= '1';
                op <= '0';
                finish(S_IDLE);
              else
                n <= n + 1;
              end if;
            elsif inflight = '0' then
              xfer(x"FF");
            end if;
          when S_WGAP => -- un byte libre antes del token
            if got then
              state <= S_WTOKEN;
            elsif inflight = '0' then
              xfer(x"FF");
            end if;
          when S_WTOKEN =>
            if got then
              n <= 0;
              settle <= 0;
              state <= S_DATA_OUT;
            elsif inflight = '0' then
              xfer(x"FE");
            end if;
          when S_DATA_OUT =>
            if got then
              settle <= 0;
              if n = 511 then
                n <= 0;
                state <= S_CRC_OUT;
              else
                n <= n + 1;
              end if;
            elsif inflight = '0' then
              if settle = 2 then
                xfer(wr_data);
              else
                settle <= settle + 1;
              end if;
            end if;
          when S_CRC_OUT =>
            if got then
              if n = 1 then
                n <= 0;
                state <= S_DRESP;
              else
                n <= n + 1;
              end if;
            elsif inflight = '0' then
              xfer(x"FF");
            end if;
          when S_DRESP => -- respuesta de datos xxx0sss1; 010 = aceptado
            if got then
              if b = x"FF" then
                if n = 7 then
                  fail(12);
                else
                  n <= n + 1;
                end if;
              elsif b(4 downto 0) = "00101" then
                n <= 0;
                state <= S_BUSY;
              else
                fail(12);
              end if;
            elsif inflight = '0' then
              xfer(x"FF");
            end if;
          when S_BUSY => -- DO bajo mientras programa
            if got then
              if b = x"FF" then
                command(13, x"00000000", x"01", D_CMD13);
              elsif n = BUSY_TRIES then
                fail(13);
              else
                n <= n + 1;
              end if;
            elsif inflight = '0' then
              xfer(x"FF");
            end if;
          when D_CMD13 => -- R2: R1 + un byte de estado; ambos deben ser 0
            if r1 /= x"00" then
              fail(14);
            else
              n <= 0;
              nxt <= D_CMD13X;
              state <= S_EXTRA;
            end if;
          when D_CMD13X =>
            if extra(7 downto 0) /= x"00" then
              fail(14);
            else
              done <= '1';
              op <= '0';
              finish(S_IDLE);
            end if;
          when S_FAIL =>
            cs_q <= '0';
            fast <= '0';
            init_ok <= '0';
            -- Una operacion durante el fallo informa el error y reintenta la inicializacion.
            if pending = '1' then
              n <= 0;
              state <= S_CLOCKS;
            end if;
        end case;
      end if;
    end if;
  end process;
end;
