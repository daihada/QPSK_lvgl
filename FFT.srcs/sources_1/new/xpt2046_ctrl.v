module xpt2046_ctrl (
    input  wire        clk,       // 50MHz
    input  wire        rst_n,
    
    // 触摸屏物理接口
    input  wire        t_irq,     
    input  wire        t_do,      
    output reg         t_cs,
    output reg         t_clk,
    output reg         t_din,     
    
    // 映射后的坐标
    output reg [8:0]   touch_x,   
    output reg [8:0]   touch_y,   
    output reg         is_touched 
);

    // 校准参数 (你可以根据实际偏差微调这两个值)
    localparam Y_OFFSET = 9'd100;  // 增大此值，白块会往上移
    localparam X_OFFSET = 9'd0;  // 增大此值，白块会往左移

    reg [5:0]  clk_div;
    wire       tick = (clk_div == 6'd49);
    reg [4:0]  state;
    reg [5:0]  bit_cnt;
    reg [7:0]  cmd;
    reg [11:0] raw_x, raw_y;
    
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) clk_div <= 0;
        else if (tick) clk_div <= 0;
        else clk_div <= clk_div + 1;
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            t_cs <= 1'b1; t_clk <= 1'b0; t_din <= 1'b0;
            state <= 0; is_touched <= 0;
        end else if (tick) begin
            case (state)
                0: begin // IDLE
                    t_cs <= 1'b1; t_clk <= 1'b0;
                    if (!t_irq) begin 
                        is_touched <= 1'b1; t_cs <= 1'b0;
                        cmd <= 8'hD0; bit_cnt <= 0; state <= 1;
                    end else is_touched <= 1'b0;
                end
                1: begin // 读 X (其实是物理 Y)
                    if (bit_cnt < 42) begin
                        if (bit_cnt[0] == 0) begin 
                            t_clk <= 1'b0;
                            if (bit_cnt < 16) t_din <= cmd[7 - (bit_cnt>>1)];
                            else t_din <= 1'b0;
                        end else begin 
                            t_clk <= 1'b1;
                            if (bit_cnt >= 19 && bit_cnt < 43) raw_x <= {raw_x[10:0], t_do};
                        end
                        bit_cnt <= bit_cnt + 1;
                    end else begin
                        t_clk <= 1'b0; cmd <= 8'h90; bit_cnt <= 0; state <= 2;
                    end
                end
                2: begin // 读 Y (其实是物理 X)
                    if (bit_cnt < 42) begin
                        if (bit_cnt[0] == 0) begin 
                            t_clk <= 1'b0;
                            if (bit_cnt < 16) t_din <= cmd[7 - (bit_cnt>>1)];
                            else t_din <= 1'b0;
                        end else begin 
                            t_clk <= 1'b1;
                            if (bit_cnt >= 19 && bit_cnt < 43) raw_y <= {raw_y[10:0], t_do};
                        end
                        bit_cnt <= bit_cnt + 1;
                    end else begin
                        t_clk <= 1'b0; t_cs <= 1'b1; state <= 3;
                    end
                end
              3: begin 
                    // X 轴保持不变
                    touch_x <= (raw_x > 400) ? (240 - (raw_x >> 4) - X_OFFSET) : 0; 
                    touch_y <= (raw_y > 400) ? (320 - (raw_y >> 3) + Y_OFFSET) : 0; 
                    state <= 0;
                end
            endcase
        end
    end
endmodule