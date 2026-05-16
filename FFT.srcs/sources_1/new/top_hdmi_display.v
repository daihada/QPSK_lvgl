module top_hdmi_display (
    // 外部硬件接口
    input  wire sys_clk,     // 核心板 50MHz 外部晶振输入 
    input  wire sys_rst_n,
    
    // LCD 物理引脚 
    output wire lcd_cs,      // T11
    output wire lcd_rst,     // T10
    output wire lcd_dc,      // T12
    output wire lcd_mosi,    // U12
    output wire lcd_sck,     // V12
    output wire lcd_led,     // W13 
    
    // 触摸屏物理引脚 (MSP2807 接口) 
    input  wire t_irq,       // 触摸中断 (低电平有效)
    input  wire t_do,        // T_DO (MISO)
    output wire t_cs,        // T_CS
    output wire t_clk,       // T_CLK
    output wire t_din,       // T_DIN (MOSI)
    
    // 串口物理引脚
    input  wire uart_rxd,    // 对应 U7 (接收端，暂时保留备用)
    output wire uart_txd,    // 对应 V7 (发送端，用来发 ADC 数据)
    
    // PWM 模拟信号输出引脚 
    output wire analog_pwm_out,
    
    // 【新增】：XADC 模拟通道 2 物理引脚
    input  wire ad2_p,       // 对应 M19
    input  wire ad2_n        // 对应 M20
);
    assign lcd_led = 1'b1;

    // --- 内部连线 ---
    wire spi_req, spi_dc, spi_busy;
    wire [7:0] spi_data;
    wire [8:0] touch_x, touch_y;
    wire is_touched;


    // =========================================================
    // 1. 屏幕与触控部分 (保持不变)
    // =========================================================
    spi_master u_spi (
        .clk(sys_clk), .rst_n(sys_rst_n), .req(spi_req), .data_in(spi_data), .dc_in(spi_dc),
        .busy(spi_busy), .spi_cs(lcd_cs), .spi_sck(lcd_sck), .spi_mosi(lcd_mosi), .spi_dc(lcd_dc)
    );



    xpt2046_ctrl u_touch (
        .clk(sys_clk), .rst_n(sys_rst_n), .t_irq(t_irq), .t_do(t_do), .t_cs(t_cs), .t_clk(t_clk), .t_din(t_din),
        .touch_x(touch_x), .touch_y(touch_y), .is_touched(is_touched)
    );


    // =========================================================
    // 2. 音频发生器部分 (DDS + PWM)
    // =========================================================
    // 基础频率大概 100Hz，每向右滑动 1 个像素，频率增加一点
    wire [31:0] f_word = 32'd8500 + (touch_x * 32'd700);
    wire [7:0] dds_wave_data;
    
    // 例化 DDS 正弦波发生器
    dds_core u_dds (
        .clk(sys_clk), 
        .rst_n(sys_rst_n),
        .f_word(f_word),        
        .dac_data(dds_wave_data) 
    );

    // 用 Delta-Sigma 替代传统的 PWM
    delta_sigma_dac u_dac (
        .clk(sys_clk),
        .rst_n(sys_rst_n),
        .data_in(dds_wave_data), 
        .dac_out(analog_pwm_out) 
    );


    // =========================================================
    // 3. XADC 采样与 UART 发送部分
    // =========================================================
    
    // 【新增】：8kHz 定时器，用来触发 XADC 采样 (50MHz / 8000Hz = 6250)
    reg [12:0] samp_cnt;
    reg        samp_tick; 
    
    always @(posedge sys_clk or negedge sys_rst_n) begin
        if (!sys_rst_n) begin
            samp_cnt  <= 13'd0;
            samp_tick <= 1'b0;
        end else if (samp_cnt < 13'd6249) begin
            samp_cnt  <= samp_cnt + 1'b1;
            samp_tick <= 1'b0;
        end else begin
            samp_cnt  <= 13'd0;
            samp_tick <= 1'b1;
        end
    end

// =========================================================
    // 3. XADC 采样部分 (保持之前的 8kHz samp_tick 定时器逻辑)
    // =========================================================
    // ... [保留你之前的 samp_cnt 和 samp_tick 逻辑] ...

    wire [15:0] xadc_data_out;
    wire        xadc_drdy;
    
// XADC IP 核例化 (读取 VAUX2 通道)
    xadc_wiz_0 u_xadc (
        .daddr_in(7'h12),       
        .den_in(samp_tick),     
        .di_in(16'd0),
        .dwe_in(1'b0),
        .do_out(xadc_data_out), 
        .drdy_out(xadc_drdy),   
        .dclk_in(sys_clk),      
        .reset_in(~sys_rst_n),  
        .vauxp2(ad2_p),         
        .vauxn2(ad2_n),
        // 【新增】：显式声明默认的 vp/vn 接口并悬空
        .vp_in(),               
        .vn_in()                
    );

    // =========================================================
    // 4. ADC 数据打包与 FFT 处理流水线
    // =========================================================
    
    // 4.1 简单的去直流 (DC Block) 与格式转换
    // XADC 输出是 12位无符号数 (0~4095)，减去 2048 变成有符号数 (-2048 ~ 2047)
    wire signed [15:0] adc_signed = $signed({4'b0, xadc_data_out[15:4]}) - 16'd2048;

    // 4.2 构造 AXI-Stream 输入帧 (FFT 要求输入为复数，虚部补零)
    wire [31:0] s_axis_data_tdata = {16'd0, adc_signed}; // [31:16]为虚部=0, [15:0]为实部=ADC
    wire        s_axis_data_tvalid = xadc_drdy;          // 数据有效信号直接连 ADC_Ready
    wire        s_axis_data_tready;
    wire        s_axis_data_tlast;                       // 一帧 1024 个点的最后一个点
    
    // 1024 点计数器，用来产生 tlast 信号
    reg [9:0] fft_in_cnt;
    always @(posedge sys_clk or negedge sys_rst_n) begin
        if (!sys_rst_n) begin
            fft_in_cnt <= 10'd0;
        end else if (s_axis_data_tvalid && s_axis_data_tready) begin
            fft_in_cnt <= fft_in_cnt + 1'b1;
        end
    end
    assign s_axis_data_tlast = (fft_in_cnt == 10'd1023);

    // 4.3 FFT 配置信号 (1024点基-4运算需要5级缩放，配置为 10_10_10_10_11，方向为正向=1)
    wire [15:0] s_axis_config_tdata = 16'b00000_10_10_10_10_11_1;
    wire        s_axis_config_tvalid = 1'b1;

    // 4.4 FFT 输出信号
    wire [31:0] m_axis_data_tdata;  // 输出复数：[31:16]虚部，[15:0]实部
    wire [15:0] m_axis_data_tuser;  // 频率索引 (0 ~ 1023)
    wire        m_axis_data_tvalid;
    wire        m_axis_data_tlast;

// 实例化 FFT IP 核
    xfft_0 u_fft (
        .aclk(sys_clk),                                      
        .s_axis_config_tdata(s_axis_config_tdata),           
        .s_axis_config_tvalid(s_axis_config_tvalid),         
        .s_axis_config_tready(),                             
        
        .s_axis_data_tdata(s_axis_data_tdata),               
        .s_axis_data_tvalid(s_axis_data_tvalid),             
        .s_axis_data_tready(s_axis_data_tready),             
        .s_axis_data_tlast(s_axis_data_tlast),               
        
        .m_axis_data_tdata(m_axis_data_tdata),               
        .m_axis_data_tuser(m_axis_data_tuser),               
        .m_axis_data_tvalid(m_axis_data_tvalid),             
        .m_axis_data_tlast(m_axis_data_tlast),
        // 【新增】：告诉 FFT 我们随时准备好接收数据，防止内部 FIFO 逻辑被优化掉
        .m_axis_data_tready(1'b1)  
    );
// =========================================================
    // 5. 改进版：计算 FFT 综合幅值并发送
    // =========================================================
    wire uart_tx_busy;
    
    // 1. 分别提取实部和虚部
    wire signed [15:0] fft_real = m_axis_data_tdata[15:0];
    wire signed [15:0] fft_imag = m_axis_data_tdata[31:16];

    // 2. 求实部和虚部的绝对值
    wire [15:0] abs_real = (fft_real[15]) ? (~fft_real + 1'b1) : fft_real;
    wire [15:0] abs_imag = (fft_imag[15]) ? (~fft_imag + 1'b1) : fft_imag;

    // 3. 近似求模：Magnitude ≈ |Real| + |Imag| 
    // (这种算法最大误差约11%，但在 FPGA 中极省资源，用来找频谱尖峰完全足够！)
    wire [16:0] fft_mag = abs_real + abs_imag;

    // 4. 饱和截断：由于输入信号幅度较小，我们直接取低 8 位 [7:0]。
    //    为了防止极个别超大数值导致低 8 位溢出翻转，我们加一个饱和保护：大于255就封顶为255。
    wire [7:0] final_tx_data = (fft_mag > 17'd255) ? 8'd255 : fft_mag[7:0];

    uart_tx u_uart_tx (
        .clk(sys_clk),
        .rst_n(sys_rst_n),
        .tx_data(final_tx_data),                    // 发送计算好的 8 位幅值
        .tx_en(m_axis_data_tvalid & ~uart_tx_busy), 
        .txd(uart_txd),
        .tx_busy(uart_tx_busy)
    );
// 【修改】：将 FFT 的频率点(tuser)和幅值(final_tx_data)送入 LCD
    ili9341_ctrl u_lcd (
        .clk(sys_clk), 
        .rst_n(sys_rst_n), 
        .spi_req(spi_req), 
        .spi_data(spi_data), 
        .spi_dc(spi_dc),
        .spi_busy(spi_busy), 
        .lcd_rst(lcd_rst), 
        .touch_x(touch_x), 
        .touch_y(touch_y), 
        .is_touched(is_touched),
        
        // 频谱数据写入连线 (直接利用之前算好的 8 位幅值)
        .spec_write_addr(m_axis_data_tuser[7:0]), // X 轴：取前 240 个频率点 (索引 0~239)
        .spec_write_data(final_tx_data),          // Y 轴：取饱和截断后的 8 位幅值 (0~255)
        // 只有当 FFT 输出有效，且频率点落在 0~239 范围内时才允许写入显存
        .spec_write_en(m_axis_data_tvalid && (m_axis_data_tuser < 10'd240)) 
    );
endmodule