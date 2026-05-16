module pl_counter (
    input  wire        clk,
    input  wire        rst_n,
    output reg [31:0] counter_value
);

always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        counter_value <= 32'd0;
    end else begin
        counter_value <= counter_value + 32'd1;
    end
end

endmodule
