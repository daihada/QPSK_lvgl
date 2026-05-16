module pwm_dac (
    input  wire       clk,      // 50MHz 系统时钟
    input  wire       rst_n,    
    input  wire [7:0] data_in,  // 0~255 的数字波形输入 (来自 DDS)
    output reg        pwm_out   // 1-bit PWM 数字输出
);

    reg [7:0] pwm_cnt; // 8位高速计数器

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            pwm_cnt <= 8'd0;
            pwm_out <= 1'b0;
        end else begin
            pwm_cnt <= pwm_cnt + 1'b1; // 计数器永远在 0~255 之间狂奔
            
            // 核心逻辑：如果波形数据大于当前计数器，输出高；否则输出低
            if (data_in > pwm_cnt) 
                pwm_out <= 1'b1;
            else 
                pwm_out <= 1'b0;
        end
    end

endmodule