module ili9341_ctrl (
    input  wire        clk, rst_n,
    output reg         spi_req,
    output reg [7:0]   spi_data,
    output reg         spi_dc,
    input  wire        spi_busy,
    output reg         lcd_rst,
    input  wire [8:0]  touch_x, touch_y,
    input  wire        is_touched,
    
    // 【新增】：频谱数据写入接口
    input  wire [7:0]  spec_write_addr, // 频率索引 (X 坐标)
    input  wire [7:0]  spec_write_data, // 幅值大小 (Y 高度)
    input  wire        spec_write_en    // 写入使能
);
    reg [31:0] delay_cnt;
    reg [5:0]  rom_addr;
    reg [9:0]  rom_data; 
    reg [18:0] pixel_cnt;  
    reg [8:0]  current_x, current_y;
    reg [2:0]  state;

    // 【新增】：定义 240 字节的频谱显存 (Dual-Port RAM 行为)
    reg [7:0] spectrum_ram [239:0];
    
    // 显存写入逻辑：当外部有使能信号且地址在 0~239 范围内时写入
    always @(posedge clk) begin
        if (spec_write_en && spec_write_addr < 240) begin
            spectrum_ram[spec_write_addr] <= spec_write_data;
        end
    end

    localparam S_HW_RST = 0, S_INIT_SEND = 2, S_DRAW_SETUP = 4, S_DRAW_PIXEL = 5;

    always @(*) begin
        case(rom_addr)
            0: rom_data = {1'b1, 1'b0, 8'h11}; // Sleep out
            1: rom_data = {1'b0, 1'b0, 8'h36}; // MADCTL
            2: rom_data = {1'b0, 1'b1, 8'h08}; // 竖屏 BGR
            3: rom_data = {1'b0, 1'b0, 8'h3A}; // Pixel Format
            4: rom_data = {1'b0, 1'b1, 8'h55}; // 16-bit
            5: rom_data = {1'b0, 1'b0, 8'h2A}; 
            6: rom_data = {1'b0, 1'b1, 8'h00}; 7: rom_data = {1'b0, 1'b1, 8'h00};
            8: rom_data = {1'b0, 1'b1, 8'h00}; 9: rom_data = {1'b0, 1'b1, 8'hEF};
            10:rom_data = {1'b0, 1'b0, 8'h2B}; 
            11:rom_data = {1'b0, 1'b1, 8'h00}; 12:rom_data = {1'b0, 1'b1, 8'h00};
            13:rom_data = {1'b0, 1'b1, 8'h01}; 14:rom_data = {1'b0, 1'b1, 8'h3F};
            15:rom_data = {1'b1, 1'b0, 8'h29}; // Display ON
            default: rom_data = 10'd0;
        endcase
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= S_HW_RST;
            lcd_rst <= 0; delay_cnt <= 0; rom_addr <= 0;
            current_x <= 0; current_y <= 0; pixel_cnt <= 0;
        end else begin
            case (state)
                S_HW_RST: begin
                    lcd_rst <= 0;
                    if (delay_cnt < 1_000_000) delay_cnt <= delay_cnt + 1;
                    else begin lcd_rst <= 1; delay_cnt <= 0; state <= 1; end
                end
                1: if (delay_cnt < 6_000_000) delay_cnt <= delay_cnt + 1;
                   else begin delay_cnt <= 0; state <= S_INIT_SEND; end
                
                S_INIT_SEND: if (rom_addr < 16) begin
                    if (!spi_busy && !spi_req) begin
                        spi_dc <= rom_data[8]; spi_data <= rom_data[7:0];
                        spi_req <= 1; state <= 3;
                    end
                end else state <= S_DRAW_SETUP;
                
                3: begin
                    spi_req <= 0;
                    if (!spi_busy) begin
                        state <= rom_data[9] ? 1 : S_INIT_SEND;
                        rom_addr <= rom_addr + 1;
                    end
                end
                
                S_DRAW_SETUP: if (!spi_busy && !spi_req) begin
                    spi_dc <= 0; spi_data <= 8'h2C; spi_req <= 1;
                    state <= S_DRAW_PIXEL; current_x <= 0; current_y <= 0; pixel_cnt <= 0;
                end
                
                S_DRAW_PIXEL: begin
                    spi_req <= 0;
                    if (!spi_busy && !spi_req) begin
                        if (pixel_cnt < 153600) begin // 240 * 320 pixels
                            spi_dc <= 1; spi_req <= 1;
                            
                            // 【核心修改】：频谱柱状图绘制逻辑
                            // 屏幕高度 320，Y 轴向下增长。
                            // 当扫描的 Y 坐标大于 (320 - 频谱高度) 时，说明进入了柱体区域
                            if (current_y >= (320 - spectrum_ram[current_x])) begin
                                // 绘制频谱柱颜色 (例如：高亮绿色 16-bit: 0x07E0)
                                spi_data <= (pixel_cnt[0] == 0) ? 8'h07 : 8'hE0;
                            end 
                            // 保留之前的触点白块
                            else if (is_touched && 
                                (current_x > touch_x - 5 && current_x < touch_x + 5) &&
                                (current_y > touch_y - 5 && current_y < touch_y + 5)) begin
                                spi_data <= 8'hFF; // 白色
                            end 
                            // 背景色
                            else begin
                                spi_data <= 8'h00; // 黑色背景
                            end
                            
                            // 像素坐标遍历计算
                            if (pixel_cnt[0] == 1) begin
                                if (current_x == 239) begin 
                                    current_x <= 0; current_y <= current_y + 1; 
                                end else begin
                                    current_x <= current_x + 1;
                                end
                            end
                            pixel_cnt <= pixel_cnt + 1;
                        end else begin 
                            state <= S_DRAW_SETUP; // 一帧画完，重新开始画下一帧
                        end
                    end
                end
            endcase
        end
    end
endmodule