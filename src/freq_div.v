`timescale 1ns/1ns

module freq_div #(
    parameter PULSE_MODE_EN = 1'b0,
    parameter DIV_RATE      = 10,
    parameter INIT_VALUE    = 0
)(
    input      clk,
    input      rst,
    
    input      enable_i,
    output reg clk_out_o
);

    localparam SIM_DELAY = 1;
    localparam CNT_WIDTH = $clog2(DIV_RATE);
    localparam CNT_MAX   = PULSE_MODE_EN ? DIV_RATE-1 : DIV_RATE/2-1;

    reg [CNT_WIDTH-1:0] counter;
    always @(posedge clk or posedge rst) begin
        if(rst) begin
            counter         <= #SIM_DELAY INIT_VALUE;
            clk_out_o       <= #SIM_DELAY 0;
        end else if(enable_i) begin
            if(counter < CNT_MAX) begin
                counter     <= #SIM_DELAY counter + 1;
                clk_out_o   <= #SIM_DELAY PULSE_MODE_EN ? 1'b0 : clk_out_o;
            end else begin
                counter     <= #SIM_DELAY 0;
                clk_out_o   <= #SIM_DELAY PULSE_MODE_EN ? 1'b1 : ~clk_out_o;
            end
        end else begin
            counter         <= #SIM_DELAY INIT_VALUE;
            clk_out_o       <= #SIM_DELAY 0;
        end
    end

endmodule 