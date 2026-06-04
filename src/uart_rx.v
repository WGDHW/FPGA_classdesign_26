`timescale 1ns/1ns

module uart_rx #(
    parameter CLK_FREQ_Hz = 27000000,
    parameter BAUD_RATE   = 9600,
    parameter DATA_WIDTH  = 8,
    parameter PARITY      = "NONE" // "NONE" "ODD" "EVEN" 
)(
    input                     clk,
    input                     rst,
    
    input                     rx_i,
    output                    data_vld_o,
    output  [DATA_WIDTH-1:0]  data_o
);
    localparam SIM_DELAY = 1;
    localparam FRAME_BITS = PARITY == "NONE" ? DATA_WIDTH+3 : DATA_WIDTH+4;

    wire                  rx_negedge;
    reg                   busy;
    wire                  sample_pulse;
    wire [FRAME_BITS-1:0] bits;
    wire                  frame_done;

    edge_detect #(
        .ASYNC_IN       (1'b1)
    ) edge_detect_i (
        .clk            (clk),
        .rst            (rst),
        .din_i          (rx_i),
        .negedge_o      (rx_negedge)
    );

    always @(posedge clk or posedge rst) begin
        if(rst) begin
            busy <= #SIM_DELAY 1'b0;
        end else if(rx_negedge) begin
            busy <= #SIM_DELAY 1'b1;
        end else if(frame_done) begin
            busy <= #SIM_DELAY 1'b0;
        end
    end

    freq_div #(
        .PULSE_MODE_EN  (1'b1),
        .DIV_RATE       (CLK_FREQ_Hz/BAUD_RATE),
        .INIT_VALUE     (CLK_FREQ_Hz/BAUD_RATE/2)
    ) freq_div_i (
        .clk            (clk),
        .rst            (rst),
        .enable_i       (busy),
        .clk_out_o      (sample_pulse)
    );

    shift_reg #(
        .DIRECTION      ("RIGHT"),
        .WIDTH          (FRAME_BITS),
        .INIT_VALUE     ({FRAME_BITS{1'b1}})
    ) shift_reg_i (
        .clk            (clk),
        .rst            (rst),
        .enable_i       (sample_pulse),
        .reg_in_i       (rx_i),
        .reg_out_o      (bits[FRAME_BITS-1:0])
    );

    counter #(
        .WIDTH          (4),
        .DATA_MAX       (FRAME_BITS-1)
    ) counter_i2 (
        .clk            (clk),
        .rst            (rst),
        .clear_i        (frame_done),
        .enable_i       (sample_pulse),
        .cout_o         (frame_done)
    );

    assign data_vld_o = frame_done;
    assign data_o     = bits[FRAME_BITS-3:1];

endmodule 