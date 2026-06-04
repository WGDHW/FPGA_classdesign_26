`timescale 1ns/1ns

module key_db #(
    parameter NEG_LOGIC_IN = 1'b0,
    parameter CLK_FREQ_Hz  = 27_000_000
)(
    input       clk,
    input       rst,

    input       key_i,
    output      key_db_o,
    output      key_press_o,
    output      key_release_o
);

    wire       pulse_100Hz;
    wire [2:0] samples; 

    freq_div #(
        .DIV_RATE       (CLK_FREQ_Hz/100),
        .PULSE_MODE_EN  (1'b1)
    ) freq_div_i (
        .clk            (clk),
        .rst            (rst),
        .enable_i       (1'b1),
        .clk_out_o      (pulse_100Hz)
    );

    shift_reg #(
        .WIDTH          (3),
        .INIT_VALUE     ({3{NEG_LOGIC_IN[0]}})
    ) shift_reg_i (
        .clk            (clk),
        .rst            (rst),
        .enable_i       (pulse_100Hz),
        .reg_in_i       (key_i),
        .reg_out_o      (samples[2:0])
    );

    assign key_db_o = NEG_LOGIC_IN ? ~|samples[2:0] : &samples[2:0];

    edge_detect #(
        .ASYNC_IN       (1'b1)
    ) edge_detect_i(
        .clk            (clk),
        .rst            (rst),
        .din_i          (key_db_o),
        .posedge_o      (key_press_o),
        .negedge_o      (key_release_o)
    );

endmodule 