module hub75 (
    input  wire        clk,
    input  wire        rst,

    // Configuracion de assets (CPU)
    input  wire        asd_we,
    input  wire        asp_we,
    input  wire        mov_we,
    // Configuracion de texto (CPU)
    input  wire        txt_we,
    input  wire        tcl_we,
    input  wire        cmt_we,
    input  wire [31:0] cfg_data,

    // Framebuffer de fondo (CPU)
    input  wire        bg_we,
    input  wire [11:0] bg_waddr,
    input  wire [11:0] bg_wdata,

    // Memoria de assets (CPU)
    input  wire        ast_we,
    input  wire [12:0] ast_waddr,
    input  wire [11:0] ast_wdata,

    // Memoria de texto (CPU)
    input  wire        tx_we,
    input  wire [12:0] tx_waddr,
    input  wire [11:0] tx_wdata,

    output wire        r0, g0, b0,
    output wire        r1, g1, b1,
    output wire [4:0]  addr,
    output wire        clk_out,
    output wire        latch,
    output wire        oe,

    output wire        init_done,
    output wire        overrun
);

    wire rst_internal = ~rst;

    wire [5:0]  col;
    wire [4:0]  scan_row;
    wire [4:0]  display_row;
    wire [4:0]  pwm_level;
    wire [5:0]  row_top;
    wire [5:0]  row_bottom;
    wire        frame_start;

    wire [11:0] pix_top;
    wire [11:0] pix_bottom;

    reg  [5:0]  col_d;
    reg  [4:0]  addr_d;
    reg  [4:0]  pwm_d;

    always @(posedge clk) begin
        col_d  <= col;
        addr_d <= display_row;
        pwm_d  <= pwm_level;
    end

    assign addr = addr_d;

    scan_counter SCAN (
        .clk(clk),
        .rst(rst_internal),
        .col(col),
        .scan_row(scan_row),
        .addr_out(display_row),
        .pwm_level(pwm_level),
        .row_top(row_top),
        .row_bottom(row_bottom),
        .frame_start(frame_start)
    );

    scene_compositor SCENE (
        .clk(clk),
        .rst(rst_internal),

        .asd_we(asd_we),
        .asp_we(asp_we),
        .mov_we(mov_we),
        .txt_we(txt_we),
        .tcl_we(tcl_we),
        .cmt_we(cmt_we),
        .cfg_data(cfg_data),

        .bg_we(bg_we),
        .bg_waddr(bg_waddr),
        .bg_wdata(bg_wdata),

        .ast_we(ast_we),
        .ast_waddr(ast_waddr),
        .ast_wdata(ast_wdata),

        .tx_we(tx_we),
        .tx_waddr(tx_waddr),
        .tx_wdata(tx_wdata),

        .scan_row(scan_row),
        .scan_col(col),
        .pix_top(pix_top),
        .pix_bottom(pix_bottom),

        .init_done(init_done),
        .overrun(overrun)
    );

    panel_pwm PWM (
        .pix_top(pix_top),
        .pix_bottom(pix_bottom),
        .pwm_level(pwm_d),
        .r0(r0), .g0(g0), .b0(b0),
        .r1(r1), .g1(g1), .b1(b1)
    );

    delay_unit DU (
        .clk(clk),
        .rst(rst_internal),
        .col(col_d),
        .clk_out(clk_out),
        .latch(latch),
        .oe(oe)
    );

endmodule
