module uart_tx #(
    parameter CLK_FREQ  = 50_000_000, // 50MHz 系统时钟
    parameter BAUD_RATE = 115200      // 目标波特率
)(
    input  wire       clk,
    input  wire       rst_n,
    input  wire [7:0] tx_data,        // 待发送的 8 位数据
    input  wire       tx_en,          // 发送使能脉冲 (高电平有效)
    output reg        txd,            // 串口发送引脚 (接 V7)
    output reg        tx_busy         // 忙状态标志 (1: 正在发送)
);

    localparam BAUD_DIV = CLK_FREQ / BAUD_RATE;
    
    reg [15:0] baud_cnt;
    reg [3:0]  bit_cnt;
    reg [9:0]  shift_reg; // 包含: 1位停止位(1) + 8位数据 + 1位起始位(0)

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            txd      <= 1'b1;
            tx_busy  <= 1'b0;
            baud_cnt <= 16'd0;
            bit_cnt  <= 4'd0;
        end else if (tx_en && !tx_busy) begin
            // 接收到发送指令，装载数据并拉高忙信号
            shift_reg <= {1'b1, tx_data, 1'b0}; 
            tx_busy   <= 1'b1;
            baud_cnt  <= 16'd0;
            bit_cnt   <= 4'd0;
        end else if (tx_busy) begin
            if (baud_cnt < BAUD_DIV - 1) begin
                baud_cnt <= baud_cnt + 16'd1;
            end else begin
                baud_cnt <= 16'd0;
                txd      <= shift_reg[0];        // 移出最低位
                shift_reg <= {1'b1, shift_reg[9:1]}; // 右移
                
                if (bit_cnt < 4'd9) begin
                    bit_cnt <= bit_cnt + 4'd1;
                end else begin
                    tx_busy <= 1'b0; // 10 个 bit 全部发送完毕，释放忙信号
                end
            end
        end
    end
endmodule