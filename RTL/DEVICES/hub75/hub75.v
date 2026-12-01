module hub75 #(
    parameter COLOR_BITS = 4
) (
    input wire clk,
    input wire rst,

    // CPU
    input wire sel_hub75,
    input wire wstrb,
    input wire [31:0] wdata,

    output wire r0,
    g0,
    b0,
    output wire r1,
    g1,
    b1,
    output wire [4:0] addr,
    output wire clk_out,
    output wire latch,
    output wire oe
);


  wire wr_en = sel_hub75 && wstrb; // Selection hub75
  wire [1:0] wr_sel = wdata[31:30]; // Layer Selection 0 = GB, 1 SPRITE
  wire [11:0] wr_addr = {wdata[29:18]}; // {x, y}
  wire [(3*COLOR_BITS)-1:0] wr_data = wdata[(3*COLOR_BITS)-1:0]; // Color

  wire [5:0] col;
  wire [4:0] scan_row;
  wire [4:0] display_row;
  wire [5:0] row_top;
  wire [5:0] row_bottom;
  wire [4:0] pwm_level;

  /* display_row is the address currently held on the panel.  At the first
   * column of a line it is updated from scan_row, so use scan_row for that
   * one memory read; otherwise the first pixel of every line comes from the
   * previous row and the rest comes from the new row. */
  wire [4:0] row_select = (col == 0) ? scan_row : display_row;

  assign addr = display_row;

  scan_counter SC (
      .clk(clk),
      .rst(rst),
      .col(col),
      .scan_row(scan_row),
      .addr_out(display_row),
      .pwm_level(pwm_level),
      .row_top(row_top),
      .row_bottom(row_bottom)
  );

  // The panel samples the column currently being shifted.  Subtracting one
  // here wrapped column 63 into column 0 and made the right edge appear on
  // the left side of the display.
  wire [5:0] col_rd = col;
  wire [5:0] selected_row = {1'b0, row_select};
  wire [5:0] selected_bottom_row = {1'b1, row_select};
  wire [11:0] addr_top = {selected_row, col_rd};
  wire [11:0] addr_bottom = {selected_bottom_row, col_rd};

  wire [(3*COLOR_BITS)-1:0] pix_top;
  wire [(3*COLOR_BITS)-1:0] pix_bottom;

  panel_memory #(
      .COLOR_BITS(COLOR_BITS)
  ) MEM (
      .clk(clk),
      .addr_top(addr_top),
      .addr_bottom(addr_bottom),
      .pix_top(pix_top),
      .pix_bottom(pix_bottom),

      .wr_clk (clk),
      .wr_en  (wr_en),
      .wr_sel (wr_sel),
      .wr_addr(wr_addr),
      .wr_data(wr_data)
  );

  panel_pwm #(
    .COLOR_BITS(COLOR_BITS)
  ) PWM (
      .pix_top(pix_top),
      .pix_bottom(pix_bottom),
      .pwm_level(pwm_level[COLOR_BITS-1:0]),
      .r0(r0),
      .g0(g0),
      .b0(b0),
      .r1(r1),
      .g1(g1),
      .b1(b1)
  );

  delay_unit DU (
      .clk(clk),
      .rst(rst),
      .col(col),
      .clk_out(clk_out),
      .latch(latch),
      .oe(oe)
  );

endmodule

