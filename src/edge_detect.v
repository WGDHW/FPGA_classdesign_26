`timescale 1ns/1ns

module edge_detect #(
    parameter ASYNC_IN = 1'b0
)(
    input       clk,
    input       rst,
    
    input       din_i,
    output      posedge_o,
    output      negedge_o
);

    localparam SIM_DELAY = 1;

    wire din;
    reg  din_delay;

    generate
    if(ASYNC_IN) begin
        reg [1:0] din_sync_delay;
        always @(posedge clk or posedge rst) begin
            if(rst) begin
                din_sync_delay[1:0] <= #SIM_DELAY 1'b0;
            end else begin
                din_sync_delay[1:0] <= #SIM_DELAY {din_sync_delay[0], din_i};
            end
        end 
        assign din = din_sync_delay[1];
    end else begin
        assign din = din_i;
    end
    endgenerate

    always @(posedge clk or posedge rst) begin
        if(rst) begin
            din_delay <= #SIM_DELAY 1'b0;
        end else begin
            din_delay <= #SIM_DELAY din;
        end
    end 

    assign posedge_o = {din_delay, din} == 2'b01;
    assign negedge_o = {din_delay, din} == 2'b10;

endmodule 