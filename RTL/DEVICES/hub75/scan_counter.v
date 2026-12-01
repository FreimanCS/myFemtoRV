module scan_counter #(
  parameter COLOR_BITS = 4
)(
    input  wire clk,
    input  wire rst,

    output reg [5:0] col,
    output reg [4:0] scan_row,
    output reg [4:0] addr_out,
    output reg [4:0] pwm_level,
    output reg latch_cycle,

    output wire [5:0] row_top,
    output wire [5:0] row_bottom
);

    always @(posedge clk) begin
        if (rst) begin
            col <= 0;
            scan_row <= 0;
            addr_out <= 0;
            pwm_level <= 0;
            latch_cycle <= 1;
        end else if (latch_cycle) begin
            /* Keep the row address stable during the latch-only cycle, then
             * begin the next line at column zero. */
            latch_cycle <= 0;
        end else begin
            latch_cycle <= 0;
            if (col == 63) begin
                /* The last pixel is sampled on this cycle.  The following
                 * cycle is reserved for latch/OE before column zero starts. */
                col <= 0;
                latch_cycle <= 1;
                scan_row <= scan_row + 1;
                addr_out <= scan_row + 1;
                if (scan_row == 31) begin
                    scan_row <= 0;
                    addr_out <= 0;
                    pwm_level <= pwm_level + 1;
                end
            end else begin
                col <= col + 1;
            end
        end
    end

    assign row_top    = {1'b0, scan_row};
    assign row_bottom = {1'b1, scan_row};

endmodule
