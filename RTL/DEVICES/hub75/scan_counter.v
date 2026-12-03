// HUB75 line sequencer.
// A line has 64 data cycles followed by four blank/latch cycles.
module scan_counter #(
  parameter LINE_CYCLES = 68
)(
    input wire clk,
    input wire rst,

    output wire [5:0] col,
    output reg  [6:0] cnt,
    output reg  [4:0] scan_row,
    output reg  [4:0] addr_out,
    output reg  [4:0] pwm_level,

    output wire [5:0] row_top,
    output wire [5:0] row_bottom
);

  assign col = cnt[5:0];

  always @(posedge clk) begin
    if (rst) begin
      cnt       <= 0;
      scan_row  <= 0;
      addr_out  <= 0;
      pwm_level <= 0;
    end else begin
      if (cnt == LINE_CYCLES - 1) begin
        /* The following data cycle belongs to the next row. */
        cnt      <= 0;
        scan_row <= scan_row + 1;
      end else begin
        cnt <= cnt + 1;
      end

      if (cnt == 64) begin
        /* Change the panel address only while OE is disabled and after all
         * 64 pixels of the current row have been shifted. */
        if (scan_row == 31)
          addr_out <= 0;
        else
          addr_out <= scan_row + 1;
      end

      if (cnt == LINE_CYCLES - 1 && scan_row == 31)
        pwm_level <= pwm_level + 1;
    end
  end

  assign row_top    = {1'b0, scan_row};
  assign row_bottom = {1'b1, scan_row};

endmodule
