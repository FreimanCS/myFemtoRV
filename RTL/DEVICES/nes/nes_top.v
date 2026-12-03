// ============================================================================
// nes_top.v  -  Control NES como periferico de bus para femtosoc
//
//   clk        : reloj del SOC (NRV_FREQ)
//   s1         : reset, activo en bajo (1 = funcionando)
//   sel        : seleccion one-hot del registro BUTTONS
//   rstrb      : lectura del SOC
//   rdata      : {23'b0, pending, buttons[7:0]} cuando sel = 1, 0 si no
//   nes_latch  : -> LATCH del control NES
//   nes_clock  : -> CLOCK del control NES
//   nes_data   : <- DATA  del control NES
//   irq        : pendiente (nivel). Se limpia leyendo el registro.
//
// Orden de botones: [0]=A [1]=B [2]=Select [3]=Start [4]=Up [5]=Down [6]=Left [7]=Right
// (1 = presionado)
//
// ATENCION: el control NES trabaja a 5 V; la placa a 3.3 V. Usa un adaptador de nivel.
// ============================================================================
module nes_top #(
    parameter CLK_HZ    = 27_000_000,
    parameter PERIOD_US = 16_600,
    parameter BAUD      = 115_200
) (
    input  wire        clk,
    input  wire        s1,
    input  wire        sel,
    input  wire        rstrb,
    output wire [31:0] rdata,
    output wire        nes_latch,
    output wire        nes_clock,
    input  wire        nes_data,
    output wire        irq
);

    // ---- Sincronizadores de entradas asincronas ---------------------------
    reg [1:0] rst_sync = 2'b00;
    reg [1:0] dat_sync = 2'b11;

    always @(posedge clk) begin
        rst_sync <= {rst_sync[0], s1};
        dat_sync <= {dat_sync[0], nes_data};
    end

    wire rst_n = rst_sync[1];
    wire data  = dat_sync[1];

    // ---- Disparo periodico de lectura -------------------------------------
    wire start_read;

    poll_timer #(.CLK_HZ(CLK_HZ), .PERIOD_US(PERIOD_US)) u_poll (
        .clk_in     (clk),
        .rst_n      (rst_n),
        .start_read (start_read)
    );

    // ---- Driver NES ---------------------------------------------------------
    wire       ready;
    wire [7:0] buttons_drv;

    nes_driver #(.CLK_HZ(CLK_HZ)) u_driver (
        .clk_in     (clk),
        .rst_n      (rst_n),
        .start_read (start_read),
        .data       (data),
        .latch      (nes_latch),
        .clock      (nes_clock),
        .ready      (ready),
        .buttons    (buttons_drv)
    );

    // ---- Captura del byte cuando ready = 1 --------------------------------
    reg [7:0] buttons_q;
    always @(posedge clk) begin
        if (!rst_n)     buttons_q <= 8'd0;
        else if (ready) buttons_q <= buttons_drv;
    end

    // ---- Evento de cambio de botones (nes_notify) -------------------------
    // El driver ya entrega 1 = presionado, por eso ACTIVE_LOW = 0.
    // Su irq dura ~10 us; solo nos interesa el flanco de subida.
    // tx queda sin conectar: el UART se eliminara en sintesis (ya se simplificara despues).
    wire [7:0] notify_data;
    wire       irq_evt;

    nes_notify #(
        .CLK_HZ        (CLK_HZ),
        .BAUD          (BAUD),
        .ACTIVE_LOW    (0),
        .IRQ_ON_CHANGE (1),
        .SEND_RELEASE  (1)
    ) u_notify (
        .clk      (clk),
        .valid    (ready),
        .data_in  (buttons_drv),
        .data_out (notify_data),
        .irq      (irq_evt),
        .tx       ()
    );

    reg irq_evt_d = 1'b0;
    always @(posedge clk) irq_evt_d <= irq_evt;
    wire irq_rise = irq_evt & ~irq_evt_d;

    reg pending = 1'b0;
    wire clear = sel & rstrb;

    always @(posedge clk) begin
        if (!rst_n)
            pending <= 1'b0;
        else
            pending <= (pending & ~clear) | irq_rise;
    end

    assign irq   = pending;
    assign rdata = sel ? {23'd0, pending, buttons_q} : 32'd0;

endmodule
