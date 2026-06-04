`timescale 1ns/1ns

module uart_tx #(
    parameter CLK_FREQ_Hz = 27000000,
    parameter BAUD_RATE   = 9600,
    parameter DATA_WIDTH  = 8,
    parameter PARITY      = "NONE" // "NONE" "ODD" "EVEN" 
)(
    input                    clk,
    input                    rst,
    input                    data_en_i,
    input  [DATA_WIDTH-1:0]  data_i,
    output                   tx_o
);
    localparam FRAME_BITS = PARITY == "NONE" ? DATA_WIDTH+3 : DATA_WIDTH+4;

    wire                pulse_baud;
    wire                parity;
    wire [FRAME_BITS:0] frame;
    wire [FRAME_BITS:0] reg_out;

    freq_div #(
        .PULSE_MODE_EN  (1'b1),
        .DIV_RATE       (CLK_FREQ_Hz/BAUD_RATE)
    ) freq_div_i (
        .clk            (clk),
        .rst            (rst),
        .enable_i       (1'b1),
        .clk_out_o      (pulse_baud)
    );

    assign parity = PARITY == "ODD"  ? ^data_i : ~^data_i;
    assign frame  = PARITY == "NONE" ? {2'b11, data_i[DATA_WIDTH-1:0], 2'b01} 
                                     : {2'b11, parity, data_i[DATA_WIDTH-1:0], 2'b01};
    
    shift_reg #(
        .DIRECTION      ("RIGHT"),
        .WIDTH          (FRAME_BITS+1),
        .INIT_VALUE     ({(FRAME_BITS+1){1'b1}})
    ) shift_reg_i (
        .clk            (clk),
        .rst            (rst),
        .load_i         (data_en_i),
        .load_data_i    (frame),
        .enable_i       (pulse_baud),
        .reg_in_i       (1'b1),
        .reg_out_o      (reg_out)
    );

    assign tx_o = reg_out[0];

endmodule 