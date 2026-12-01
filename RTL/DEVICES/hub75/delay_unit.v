module delay_unit (
    input  wire clk,
    input  wire rst,
    input  wire latch_cycle,

    output wire clk_out,
    output reg latch,
    output reg oe
);
    // Desfase de reloj
    assign clk_out = ~clk;

    always @(posedge clk) begin
        if (rst) begin
            latch <= 0;
            oe    <= 1;
        end else begin
            /* The scan counter provides a dedicated latch-only cycle after
             * column 63.  No column-based compensation is needed here. */
            latch <= latch_cycle;
            oe    <= latch_cycle;
        end
    end
endmodule
