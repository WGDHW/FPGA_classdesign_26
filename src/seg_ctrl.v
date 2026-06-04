`timescale 1ns/1ns

module seg_ctrl #(
    parameter CLK_FREQ_Hz   = 27000000,
    parameter SCAN_FREQ_Hz  = 1000,
    parameter DIG_WIDTH     = 4,
    parameter DIG_NEG_LOGIC = 1'b0,
    parameter SEG_NEG_LOGIC = 1'b0
)(
    input                    clk,
    input                    rst,

    input  [DIG_WIDTH*4-1:0] data_i,
    output [DIG_WIDTH-1:0]   dig_o,
    output [7:0]             seg_o
);

    wire                 scan_pulse;
    wire [DIG_WIDTH-1:0] dig;
    wire [3:0]           data_sel;

    freq_div #(
        .DIV_RATE       (CLK_FREQ_Hz/SCAN_FREQ_Hz),
        .PULSE_MODE_EN  (1'b1)
    ) freq_div_i (
        .clk            (clk),
        .rst            (rst),
        .enable_i       (1'b1),
        .clk_out_o      (scan_pulse)
    );

    shift_reg #(
        .WIDTH          (DIG_WIDTH),
        .INIT_VALUE     ('h1)
    ) shift_reg_i (
        .clk            (clk),
        .rst            (rst),
        .enable_i       (scan_pulse),
        .reg_in_i       (dig[DIG_WIDTH-1]),
        .reg_out_o      (dig[DIG_WIDTH-1:0])
    );

    assign dig_o[DIG_WIDTH-1:0] = DIG_NEG_LOGIC ? ~dig[DIG_WIDTH-1:0] : dig[DIG_WIDTH-1:0];

    mux_4x4 mux_4x4_i(
        .index_i        (dig[DIG_WIDTH-1:0]),
        .data_i         (data_i[DIG_WIDTH*4-1:0]),
        .data_o         (data_sel[3:0])
    );

    seg_decode #(
        .NEG_LOGIC_EN   (SEG_NEG_LOGIC)
    ) seg_decode_i (
        .data_i         (data_sel[3:0]),
        .seg_code_o     (seg_o[7:0])
    );

endmodule 