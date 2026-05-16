module delta_sigma_dac (
    input  wire       clk,      // 50MHz
    input  wire       rst_n,
    input  wire [7:0] data_in,  // 0~255 DDS 正弦波输入
    output reg        dac_out   // 1-bit 高速比特流输出
);

    // 9位累加器 (比输入数据多1位)
    reg [8:0] sigma; 

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            sigma   <= 9'd0;
            dac_out <= 1'b0;
        end else begin
            // 核心魔法：不断累加输入数据与上一次的低8位余数
            sigma <= {1'b0, sigma[7:0]} + {1'b0, data_in};
            
            // 累加器的最高位溢出时，输出高电平
            dac_out <= sigma[8]; 
        end
    end

endmodule