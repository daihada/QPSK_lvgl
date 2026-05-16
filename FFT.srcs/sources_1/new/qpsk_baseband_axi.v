`timescale 1 ns / 1 ps

module qpsk_baseband_axi #
(
    parameter integer C_S00_AXI_DATA_WIDTH = 32,
    parameter integer C_S00_AXI_ADDR_WIDTH = 6
)
(
    output reg  qpsk_tx_i,
    output reg  qpsk_tx_q,
    input  wire qpsk_rx_i,
    input  wire qpsk_rx_q,

    input  wire                                  s00_axi_aclk,
    input  wire                                  s00_axi_aresetn,
    input  wire [C_S00_AXI_ADDR_WIDTH-1 : 0]     s00_axi_awaddr,
    input  wire [2 : 0]                          s00_axi_awprot,
    input  wire                                  s00_axi_awvalid,
    output wire                                  s00_axi_awready,
    input  wire [C_S00_AXI_DATA_WIDTH-1 : 0]     s00_axi_wdata,
    input  wire [(C_S00_AXI_DATA_WIDTH/8)-1 : 0] s00_axi_wstrb,
    input  wire                                  s00_axi_wvalid,
    output wire                                  s00_axi_wready,
    output wire [1 : 0]                          s00_axi_bresp,
    output wire                                  s00_axi_bvalid,
    input  wire                                  s00_axi_bready,
    input  wire [C_S00_AXI_ADDR_WIDTH-1 : 0]     s00_axi_araddr,
    input  wire [2 : 0]                          s00_axi_arprot,
    input  wire                                  s00_axi_arvalid,
    output wire                                  s00_axi_arready,
    output wire [C_S00_AXI_DATA_WIDTH-1 : 0]     s00_axi_rdata,
    output wire [1 : 0]                          s00_axi_rresp,
    output wire                                  s00_axi_rvalid,
    input  wire                                  s00_axi_rready
);

localparam integer ADDR_LSB = 2;
localparam integer OPT_MEM_ADDR_BITS = 3;

/*
Register map:
0x00 CTRL
     bit0 enable
     bit1 soft_reset pulse
     bit2 internal_loopback
     bit4 clear_stats pulse

0x04 SYMBOL_DIV
     symbol period in AXI clock cycles, minimum 2

0x08 TXDATA
     write [7:0] to start one byte transfer

0x0C RXDATA
     read [7:0] recovered byte, bit8 rx_valid

0x10 STATUS
     bit0 enable
     bit1 busy
     bit2 rx_valid
     bit3 overflow
     bit4 internal_loopback
     bit8 tx_i
     bit9 tx_q
     bit10 rx_i
     bit11 rx_q

0x14 TX_COUNT
0x18 RX_COUNT
0x1C ERR_COUNT
0x20 ERROR_INJECT
     bit0 flips sampled I
     bit1 flips sampled Q
*/

reg [C_S00_AXI_ADDR_WIDTH-1 : 0] axi_awaddr;
reg axi_awready;
reg axi_wready;
reg [1 : 0] axi_bresp;
reg axi_bvalid;
reg [C_S00_AXI_ADDR_WIDTH-1 : 0] axi_araddr;
reg axi_arready;
reg [C_S00_AXI_DATA_WIDTH-1 : 0] axi_rdata;
reg [1 : 0] axi_rresp;
reg axi_rvalid;
reg aw_en;

reg [31:0] reg_ctrl;
reg [31:0] reg_symbol_div;
reg [31:0] reg_txdata;
reg [31:0] reg_rxdata;
reg [31:0] reg_tx_count;
reg [31:0] reg_rx_count;
reg [31:0] reg_err_count;
reg [31:0] reg_error_inject;

reg        busy;
reg        rx_valid;
reg        overflow;
reg [1:0]  symbol_index;
reg [31:0] symbol_cnt;
reg [7:0]  tx_shift;
reg [7:0]  rx_shift;

wire slv_reg_wren;
wire slv_reg_rden;
reg [31:0] reg_data_out;

assign s00_axi_awready = axi_awready;
assign s00_axi_wready  = axi_wready;
assign s00_axi_bresp   = axi_bresp;
assign s00_axi_bvalid  = axi_bvalid;
assign s00_axi_arready = axi_arready;
assign s00_axi_rdata   = axi_rdata;
assign s00_axi_rresp   = axi_rresp;
assign s00_axi_rvalid  = axi_rvalid;

assign slv_reg_wren = axi_wready && s00_axi_wvalid && axi_awready && s00_axi_awvalid;
assign slv_reg_rden = axi_arready && s00_axi_arvalid && ~axi_rvalid;

wire [3:0] wr_addr = axi_awaddr[ADDR_LSB + OPT_MEM_ADDR_BITS : ADDR_LSB];
wire [3:0] rd_addr = axi_araddr[ADDR_LSB + OPT_MEM_ADDR_BITS : ADDR_LSB];

wire write_ctrl       = slv_reg_wren && (wr_addr == 4'h0);
wire write_txdata     = slv_reg_wren && (wr_addr == 4'h2);
wire soft_reset_pulse = write_ctrl && s00_axi_wdata[1];
wire clear_stats_pulse = write_ctrl && s00_axi_wdata[4];

wire enable = reg_ctrl[0];
wire internal_loopback = reg_ctrl[2];

wire sampled_i_raw = internal_loopback ? qpsk_tx_i : qpsk_rx_i;
wire sampled_q_raw = internal_loopback ? qpsk_tx_q : qpsk_rx_q;
wire sampled_i = sampled_i_raw ^ reg_error_inject[0];
wire sampled_q = sampled_q_raw ^ reg_error_inject[1];

function [7:0] put_pair;
    input [7:0] base;
    input [1:0] idx;
    input i_bit;
    input q_bit;
    begin
        put_pair = base;
        case (idx)
            2'd0: put_pair[1:0] = {q_bit, i_bit};
            2'd1: put_pair[3:2] = {q_bit, i_bit};
            2'd2: put_pair[5:4] = {q_bit, i_bit};
            2'd3: put_pair[7:6] = {q_bit, i_bit};
        endcase
    end
endfunction

wire [31:0] status_word = {
    20'd0,
    qpsk_rx_q,
    qpsk_rx_i,
    qpsk_tx_q,
    qpsk_tx_i,
    3'd0,
    internal_loopback,
    overflow,
    rx_valid,
    busy,
    enable
};

always @(posedge s00_axi_aclk) begin
    if (!s00_axi_aresetn) begin
        axi_awready <= 1'b0;
        aw_en <= 1'b1;
    end else begin
        if (~axi_awready && s00_axi_awvalid && s00_axi_wvalid && aw_en) begin
            axi_awready <= 1'b1;
            axi_awaddr <= s00_axi_awaddr;
            aw_en <= 1'b0;
        end else if (s00_axi_bready && axi_bvalid) begin
            aw_en <= 1'b1;
            axi_awready <= 1'b0;
        end else begin
            axi_awready <= 1'b0;
        end
    end
end

always @(posedge s00_axi_aclk) begin
    if (!s00_axi_aresetn) begin
        axi_wready <= 1'b0;
    end else begin
        if (~axi_wready && s00_axi_wvalid && s00_axi_awvalid && aw_en) begin
            axi_wready <= 1'b1;
        end else begin
            axi_wready <= 1'b0;
        end
    end
end

always @(posedge s00_axi_aclk) begin
    if (!s00_axi_aresetn) begin
        reg_ctrl <= 32'd0;
        reg_symbol_div <= 32'd100;
        reg_txdata <= 32'd0;
        reg_error_inject <= 32'd0;
    end else if (slv_reg_wren) begin
        case (wr_addr)
            4'h0: begin
                reg_ctrl[0] <= s00_axi_wdata[0];
                reg_ctrl[2] <= s00_axi_wdata[2];
            end
            4'h1: begin
                reg_symbol_div <= (s00_axi_wdata < 32'd2) ? 32'd2 : s00_axi_wdata;
            end
            4'h2: begin
                reg_txdata <= {24'd0, s00_axi_wdata[7:0]};
            end
            4'h8: begin
                reg_error_inject <= s00_axi_wdata;
            end
            default: begin
            end
        endcase
    end
end

always @(posedge s00_axi_aclk) begin
    if (!s00_axi_aresetn) begin
        axi_bvalid <= 1'b0;
        axi_bresp <= 2'b00;
    end else begin
        if (axi_awready && s00_axi_awvalid && ~axi_bvalid && axi_wready && s00_axi_wvalid) begin
            axi_bvalid <= 1'b1;
            axi_bresp <= 2'b00;
        end else if (s00_axi_bready && axi_bvalid) begin
            axi_bvalid <= 1'b0;
        end
    end
end

always @(posedge s00_axi_aclk) begin
    if (!s00_axi_aresetn) begin
        axi_arready <= 1'b0;
        axi_araddr <= {C_S00_AXI_ADDR_WIDTH{1'b0}};
    end else begin
        if (~axi_arready && s00_axi_arvalid) begin
            axi_arready <= 1'b1;
            axi_araddr <= s00_axi_araddr;
        end else begin
            axi_arready <= 1'b0;
        end
    end
end

always @(*) begin
    case (rd_addr)
        4'h0: reg_data_out = reg_ctrl;
        4'h1: reg_data_out = reg_symbol_div;
        4'h2: reg_data_out = reg_txdata;
        4'h3: reg_data_out = {23'd0, rx_valid, reg_rxdata[7:0]};
        4'h4: reg_data_out = status_word;
        4'h5: reg_data_out = reg_tx_count;
        4'h6: reg_data_out = reg_rx_count;
        4'h7: reg_data_out = reg_err_count;
        4'h8: reg_data_out = reg_error_inject;
        default: reg_data_out = 32'd0;
    endcase
end

always @(posedge s00_axi_aclk) begin
    if (!s00_axi_aresetn) begin
        axi_rvalid <= 1'b0;
        axi_rresp <= 2'b00;
        axi_rdata <= 32'd0;
    end else begin
        if (slv_reg_rden) begin
            axi_rvalid <= 1'b1;
            axi_rresp <= 2'b00;
            axi_rdata <= reg_data_out;
        end else if (axi_rvalid && s00_axi_rready) begin
            axi_rvalid <= 1'b0;
        end
    end
end

always @(posedge s00_axi_aclk) begin
    if (!s00_axi_aresetn || soft_reset_pulse) begin
        qpsk_tx_i <= 1'b0;
        qpsk_tx_q <= 1'b0;
        busy <= 1'b0;
        rx_valid <= 1'b0;
        overflow <= 1'b0;
        symbol_index <= 2'd0;
        symbol_cnt <= 32'd0;
        tx_shift <= 8'd0;
        rx_shift <= 8'd0;
        reg_rxdata <= 32'd0;
        reg_tx_count <= 32'd0;
        reg_rx_count <= 32'd0;
        reg_err_count <= 32'd0;
    end else begin
        if (clear_stats_pulse) begin
            reg_tx_count <= 32'd0;
            reg_rx_count <= 32'd0;
            reg_err_count <= 32'd0;
            overflow <= 1'b0;
        end

        if (write_txdata) begin
            if (enable && !busy) begin
                busy <= 1'b1;
                rx_valid <= 1'b0;
                overflow <= 1'b0;
                symbol_index <= 2'd0;
                symbol_cnt <= 32'd0;
                tx_shift <= s00_axi_wdata[7:0];
                rx_shift <= 8'd0;

                qpsk_tx_i <= s00_axi_wdata[0];
                qpsk_tx_q <= s00_axi_wdata[1];
                reg_tx_count <= reg_tx_count + 1'b1;
            end else begin
                overflow <= 1'b1;
            end
        end else if (busy) begin
            if (symbol_cnt >= (reg_symbol_div - 1'b1)) begin
                symbol_cnt <= 32'd0;
                rx_shift <= put_pair(rx_shift, symbol_index, sampled_i, sampled_q);

                if (symbol_index == 2'd3) begin
                    busy <= 1'b0;
                    rx_valid <= 1'b1;
                    reg_rxdata <= {24'd0, put_pair(rx_shift, symbol_index, sampled_i, sampled_q)};
                    reg_rx_count <= reg_rx_count + 1'b1;

                    if (put_pair(rx_shift, symbol_index, sampled_i, sampled_q) != reg_txdata[7:0]) begin
                        reg_err_count <= reg_err_count + 1'b1;
                    end
                end else begin
                    symbol_index <= symbol_index + 1'b1;
                    tx_shift <= {2'b00, tx_shift[7:2]};
                    qpsk_tx_i <= tx_shift[2];
                    qpsk_tx_q <= tx_shift[3];
                end
            end else begin
                symbol_cnt <= symbol_cnt + 1'b1;
            end
        end
    end
end

endmodule
