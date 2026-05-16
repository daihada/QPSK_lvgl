module spi_master (
    input wire        clk,       // 系统时钟 (建议 50MHz)
    input wire        rst_n,     // 低电平复位
    input wire        req,       // 发送请求信号 (高电平有效)
    input wire [7:0]  data_in,   // 待发送的 8-bit 数据
    input wire        dc_in,     // 数据/命令选择 (0:命令, 1:数据)
    
    output reg        busy,      // 忙信号 (1:正在发送)
    output reg        spi_cs,    // SPI 片选
    output reg        spi_sck,   // SPI 时钟
    output reg        spi_mosi,  // SPI 数据输出
    output reg        spi_dc     // SPI 数据/命令选择
);

    reg [7:0] shift_reg;
    reg [3:0] bit_cnt;
    reg [1:0] state;

    localparam IDLE  = 2'd0;
    localparam START = 2'd1;
    localparam SHIFT = 2'd2;
    localparam DONE  = 2'd3;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            spi_cs   <= 1'b1;
            spi_sck  <= 1'b0;
            spi_mosi <= 1'b0;
            spi_dc   <= 1'b0;
            busy     <= 1'b0;
            state    <= IDLE;
            bit_cnt  <= 4'd0;
            shift_reg<= 8'd0;
        end else begin
            case (state)
                IDLE: begin
                    spi_cs  <= 1'b1;
                    spi_sck <= 1'b0;
                    busy    <= 1'b0;
                    if (req) begin
                        shift_reg <= data_in;
                        spi_dc    <= dc_in;
                        spi_cs    <= 1'b0;
                        busy      <= 1'b1;
                        state     <= START;
                    end
                end
                
                START: begin // 准备第一个 bit
                    spi_mosi <= shift_reg[7];
                    shift_reg <= {shift_reg[6:0], 1'b0};
                    bit_cnt  <= 4'd0;
                    state    <= SHIFT;
                end
                
                SHIFT: begin // 产生时钟并移位
                    spi_sck <= ~spi_sck;
                    if (spi_sck) begin // 时钟下降沿准备下一个数据
                        bit_cnt <= bit_cnt + 1'b1;
                        if (bit_cnt == 4'd7) begin
                            state <= DONE;
                        end else begin
                            spi_mosi <= shift_reg[7];
                            shift_reg <= {shift_reg[6:0], 1'b0};
                        end
                    end
                end
                
                DONE: begin
                    spi_sck <= 1'b0;
                    spi_cs  <= 1'b1; // 结束一帧，拉高片选
                    state   <= IDLE;
                end
            endcase
        end
    end
endmodule