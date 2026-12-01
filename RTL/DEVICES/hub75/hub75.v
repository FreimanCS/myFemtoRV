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
  /* At col==0 the panel still holds the previous row address while the
   * first pixel is fetched.  Use that same address for only this pixel;
   * otherwise the leftmost column appears one row below the rest. */
  wire [5:0] first_row_top = {1'b0, display_row};
  wire [5:0] first_row_bottom = {1'b1, display_row};
  wire [5:0] read_row_top = (col == 0) ? first_row_top : row_top;
  wire [5:0] read_row_bottom = (col == 0) ? first_row_bottom : row_bottom;
  wire [11:0] addr_top = {read_row_top, col_rd};
  wire [11:0] addr_bottom = {read_row_bottom, col_rd};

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

