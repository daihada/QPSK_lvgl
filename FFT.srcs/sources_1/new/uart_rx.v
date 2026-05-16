module uart_rx #(
    parameter CLK_FREQ  = 50_000_000,
    parameter BAUD_RATE = 115200
)(
    input  wire       clk,
    input  wire       rst_n,
    input  wire       rxd,          // 串口接收引脚 (接 U7)
    output reg [7:0]  rx_data,      // 接收到的 8 位数据
    output reg        rx_valid      // 接收有效脉冲 (高电平表示收到一个字节)
);

    localparam BAUD_DIV  = CLK_FREQ / BAUD_RATE;
    localparam BAUD_HALF = BAUD_DIV / 2;

    // 跨时钟域处理与边缘检测
    reg rxd_d0, rxd_d1, rxd_d2;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            rxd_d0 <= 1'b1;
            rxd_d1 <= 1'b1;
            rxd_d2 <= 1'b1;
        end else begin
            rxd_d0 <= rxd;
            rxd_d1 <= rxd_d0;
            rxd_d2 <= rxd_d1;
        end
    end
    
    wire rx_fall = (~rxd_d1) & rxd_d2; // 检测到起始位的下降沿

    reg        rx_en;
    reg [15:0] baud_cnt;
    reg [3:0]  bit_cnt;
    reg [7:0]  rx_temp_data;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            rx_en    <= 1'b0;
            baud_cnt <= 16'd0;
            bit_cnt  <= 4'd0;
            rx_valid <= 1'b0;
            rx_data  <= 8'd0;
        end else begin
            rx_valid <= 1'b0; // 默认清零脉冲
            
            if (rx_fall && !rx_en) begin
                rx_en    <= 1'b1;
                baud_cnt <= 16'd0;
                bit_cnt  <= 4'd0;
            end else if (rx_en) begin
                if (baud_cnt < BAUD_DIV - 1) begin
                    baud_cnt <= baud_cnt + 16'd1;
                end else begin
                    baud_cnt <= 16'd0;
                    
                    if (bit_cnt < 4'd9) begin
                        bit_cnt <= bit_cnt + 4'd1;
                    end else begin
                        rx_en <= 1'b0; // 接收结束
                    end
                end
                
                // 在波特率周期的正中间时刻进行采样
                if (baud_cnt == BAUD_HALF) begin
                    if (bit_cnt >= 4'd1 && bit_cnt <= 4'd8) begin
                        // 串并转换 (LSB first)
                        rx_temp_data <= {rxd_d1, rx_temp_data[7:1]};
                    end else if (bit_cnt == 4'd9) begin
                        rx_data  <= rx_temp_data;
                        rx_valid <= 1'b1; // 抛出接收完成标志
                        rx_en    <= 1'b0;
                    end
                end
            end
        end
    end
endmodule