// HUB75 output timing aligned to the one-cycle panel RAM read latency.
module delay_unit (
    input wire clk,
    input wire rst,
    input wire [6:0] cnt,

    output wire clk_out,
    output reg latch,
    output reg oe
);
  reg shift_en;

  /* Data is shifted during cnt 0..63.  The latch cycle has no clock pulse. */
  assign clk_out = ~clk & shift_en;

  always @(posedge clk) begin
    if (rst) begin
      shift_en <= 0;
      latch    <= 0;
      oe       <= 1;
    end else begin
      shift_en <= (cnt <= 63);
      latch    <= (cnt == 64);
      oe       <= (cnt >= 64);
    end
  end
endmodule
