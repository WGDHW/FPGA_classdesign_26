`timescale 1ns/1ns

module seg_ctrl_6 #(
    parameter CLK_FREQ_Hz   = 27_000_000,
    parameter SCAN_FREQ_Hz  = 1000,
    parameter DIG_NEG_LOGIC = 1'b0,
    parameter SEG_NEG_LOGIC = 1'b0
)(
    input              clk,
    input              rst,

    input  [23:0]      data_i,         // 6 位 × 4bit
    output [5:0]       dig_o,          // 位选 (one-hot)
    output [7:0]       seg_o           // 段选
);

    // 扫描时钟
    wire scan_pulse;
    freq_div #(
        .DIV_RATE      (CLK_FREQ_Hz / SCAN_FREQ_Hz),
        .PULSE_MODE_EN (1'b1)
    ) scan_div (
        .clk           (clk),
        .rst           (rst),
        .enable_i      (1'b1),
        .clk_out_o     (scan_pulse)
    );

    // 位扫描计数器 0→5
    reg [2:0] dig_cnt;
    always @(posedge clk or posedge rst) begin
        if (rst)
            dig_cnt <= 3'd0;
        else if (scan_pulse)
            dig_cnt <= (dig_cnt == 3'd5) ? 3'd0 : dig_cnt + 1'd1;
    end

    // 位选 one-hot 译码
    reg [5:0] dig_raw;
    always @(*) begin
        case (dig_cnt)
            3'd0: dig_raw = 6'b000001;
            3'd1: dig_raw = 6'b000010;
            3'd2: dig_raw = 6'b000100;
            3'd3: dig_raw = 6'b001000;
            3'd4: dig_raw = 6'b010000;
            3'd5: dig_raw = 6'b100000;
        endcase
    end
    assign dig_o = DIG_NEG_LOGIC ? ~dig_raw : dig_raw;

    // 6 选 1 数据选择
    reg [3:0] data_sel;
    always @(*) begin
        case (dig_cnt)
            3'd0: data_sel = data_i[3:0];
            3'd1: data_sel = data_i[7:4];
            3'd2: data_sel = data_i[11:8];
            3'd3: data_sel = data_i[15:12];
            3'd4: data_sel = data_i[19:16];
            3'd5: data_sel = data_i[23:20];
        endcase
    end

    // 段码译码
    seg_decode #(
        .NEG_LOGIC_EN (SEG_NEG_LOGIC)
    ) seg_dec (
        .data_i       (data_sel),
        .seg_code_o   (seg_o)
    );

endmodule
