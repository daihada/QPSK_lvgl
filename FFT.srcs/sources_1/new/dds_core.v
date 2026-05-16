module dds_core (
    input  wire        clk,        // 50MHz 时钟
    input  wire        rst_n,      // 复位
    input  wire [31:0] f_word,     // 频率控制字 (由触摸屏 X 坐标决定)
    
    output reg  [7:0]  dac_data,   // 8位正弦波输出 (给 DAC 和 LCD)
    output wire        wave_sync   // 周期同步信号 (可选，用于触发刷新)
);

    // 1. 32位相位累加器
    reg [31:0] phase_acc;
    
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) 
            phase_acc <= 32'd0;
        else 
            phase_acc <= phase_acc + f_word; 
    end

    // 2. 取高 6 位作为 ROM 地址 (对应 2^6 = 64 个点)
    wire [5:0] rom_addr = phase_acc[31:26];
    
    // 3. 正弦波查找表 ROM (64点, 8位分辨率: 0~255, 中值128)
    always @(posedge clk) begin
        case (rom_addr)
            6'd0 : dac_data <= 8'd128;  6'd1 : dac_data <= 8'd140;
            6'd2 : dac_data <= 8'd153;  6'd3 : dac_data <= 8'd165;
            6'd4 : dac_data <= 8'd177;  6'd5 : dac_data <= 8'd188;
            6'd6 : dac_data <= 8'd199;  6'd7 : dac_data <= 8'd209;
            6'd8 : dac_data <= 8'd218;  6'd9 : dac_data <= 8'd226;
            6'd10: dac_data <= 8'd234;  6'd11: dac_data <= 8'd240;
            6'd12: dac_data <= 8'd245;  6'd13: dac_data <= 8'd250;
            6'd14: dac_data <= 8'd253;  6'd15: dac_data <= 8'd254;
            6'd16: dac_data <= 8'd255;  6'd17: dac_data <= 8'd254;
            6'd18: dac_data <= 8'd253;  6'd19: dac_data <= 8'd250;
            6'd20: dac_data <= 8'd245;  6'd21: dac_data <= 8'd240;
            6'd22: dac_data <= 8'd234;  6'd23: dac_data <= 8'd226;
            6'd24: dac_data <= 8'd218;  6'd25: dac_data <= 8'd209;
            6'd26: dac_data <= 8'd199;  6'd27: dac_data <= 8'd188;
            6'd28: dac_data <= 8'd177;  6'd29: dac_data <= 8'd165;
            6'd30: dac_data <= 8'd153;  6'd31: dac_data <= 8'd140;
            6'd32: dac_data <= 8'd128;  6'd33: dac_data <= 8'd115;
            6'd34: dac_data <= 8'd102;  6'd35: dac_data <= 8'd90;
            6'd36: dac_data <= 8'd78;   6'd37: dac_data <= 8'd67;
            6'd38: dac_data <= 8'd56;   6'd39: dac_data <= 8'd46;
            6'd40: dac_data <= 8'd37;   6'd41: dac_data <= 8'd29;
            6'd42: dac_data <= 8'd21;   6'd43: dac_data <= 8'd15;
            6'd44: dac_data <= 8'd10;   6'd45: dac_data <= 8'd5;
            6'd46: dac_data <= 8'd2;    6'd47: dac_data <= 8'd1;
            6'd48: dac_data <= 8'd0;    6'd49: dac_data <= 8'd1;
            6'd50: dac_data <= 8'd2;    6'd51: dac_data <= 8'd5;
            6'd52: dac_data <= 8'd10;   6'd53: dac_data <= 8'd15;
            6'd54: dac_data <= 8'd21;   6'd55: dac_data <= 8'd29;
            6'd56: dac_data <= 8'd37;   6'd57: dac_data <= 8'd46;
            6'd58: dac_data <= 8'd56;   6'd59: dac_data <= 8'd67;
            6'd60: dac_data <= 8'd78;   6'd61: dac_data <= 8'd90;
            6'd62: dac_data <= 8'd102;  6'd63: dac_data <= 8'd115;
            default: dac_data <= 8'd128;
        endcase
    end
    
    // 过零点检测，方便示波器触发或屏幕刷新同步
    assign wave_sync = (rom_addr == 6'd0);

endmodule