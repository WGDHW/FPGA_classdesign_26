`timescale 1ns/1ns

module keypad_scan #(
    parameter CLK_FREQ_Hz = 27_000_000,
    parameter SCAN_FREQ_Hz = 1000
)(
    input              clk,
    input              rst,

    input  [3:0]      key_col_i,      // 4 列输入（上拉，按下为低）
    output reg [3:0]   key_row_o,      // 4 行驱动（低有效扫描）
    output reg [3:0]   key_val_o,      // 键值 0~9
    output reg         key_valid_o     // 单周期有效脉冲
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

    // 行扫描计数器 0→3
    wire             row_cnt_cout;
    wire [1:0]       row_cnt;
    counter #(
        .WIDTH        (2),
        .DATA_MAX     (3)
    ) row_counter (
        .clk          (clk),
        .rst          (rst),
        .clear_i      (1'b0),
        .enable_i     (scan_pulse),
        .cout_o       (row_cnt_cout),
        .count_o      (row_cnt[1:0])
    );

    // 行驱动：one-hot 低有效
    always @(*) begin
        case (row_cnt[1:0])
            2'd0: key_row_o = 4'b1110;
            2'd1: key_row_o = 4'b1101;
            2'd2: key_row_o = 4'b1011;
            2'd3: key_row_o = 4'b0111;
        endcase
    end

    // 按键检测 + 编码
    reg [3:0] key_val_next;
    reg       key_pressed;

    always @(*) begin
        key_pressed   = 1'b0;
        key_val_next  = 4'd0;

        if (key_col_i[0] == 1'b0) begin
            key_pressed = 1'b1;
            case (row_cnt[1:0])
                2'd0: key_val_next = 4'd1;   // row0 col0 → 1
                2'd1: key_val_next = 4'd4;   // row1 col0 → 4
                2'd2: key_val_next = 4'd7;   // row2 col0 → 7
                2'd3: key_val_next = 4'd15;  // row3 col0 → * (忽略)
            endcase
        end else if (key_col_i[1] == 1'b0) begin
            key_pressed = 1'b1;
            case (row_cnt[1:0])
                2'd0: key_val_next = 4'd2;   // row0 col1 → 2
                2'd1: key_val_next = 4'd5;   // row1 col1 → 5
                2'd2: key_val_next = 4'd8;   // row2 col1 → 8
                2'd3: key_val_next = 4'd0;   // row3 col1 → 0
            endcase
        end else if (key_col_i[2] == 1'b0) begin
            key_pressed = 1'b1;
            case (row_cnt[1:0])
                2'd0: key_val_next = 4'd3;   // row0 col2 → 3
                2'd1: key_val_next = 4'd6;   // row1 col2 → 6
                2'd2: key_val_next = 4'd9;   // row2 col2 → 9
                2'd3: key_val_next = 4'd15;  // row3 col2 → # (忽略)
            endcase
        end else if (key_col_i[3] == 1'b0) begin
            key_pressed = 1'b1;
            key_val_next = 4'd15;  // A/B/C/D 全部忽略
        end
    end

    // 防连按锁存
    reg       pressed_last;
    reg [3:0] key_hold;

    always @(posedge clk or posedge rst) begin
        if (rst) begin
            pressed_last <= 1'b0;
            key_hold     <= 4'd0;
            key_val_o    <= 4'd0;
            key_valid_o  <= 1'b0;
        end else begin
            key_valid_o <= 1'b0;  // 默认无脉冲

            if (key_pressed && !pressed_last && (key_val_next <= 4'd9)) begin
                // 首次检测到数字键按下
                key_hold    <= key_val_next;
                key_val_o   <= key_val_next;
                key_valid_o <= 1'b1;
            end

            pressed_last <= key_pressed;
        end
    end

endmodule
