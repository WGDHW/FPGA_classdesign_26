`timescale 1ns/1ns

module spi_flash_ctrl #(
    parameter CLK_FREQ_Hz     = 27_000_000,
    parameter SPI_CLK_Hz      = 6_750_000,
    parameter FLASH_ADDR      = 24'h1F0000   // 用户数据存储地址
)(
    input              clk,
    input              rst,

    // 控制接口
    input  [1:0]      cmd_i,          // 00=NOP, 01=READ, 10=WRITE
    input  [23:0]     addr_i,         // Flash 字节地址
    input  [7:0]      wdata_i,        // 写入数据
    output reg [7:0]   rdata_o,        // 读出数据
    output reg         busy_o,         // 忙标志
    output reg         done_o,         // 操作完成脉冲

    // SPI Flash 引脚
    output reg         spi_cs_o,
    output reg         spi_clk_o,
    output reg         spi_mosi_o,
    input              spi_miso_i
);

    localparam SPI_DIV = CLK_FREQ_Hz / SPI_CLK_Hz;

    // SPI 时钟
    wire spi_pulse;
    freq_div #(
        .DIV_RATE      (SPI_DIV),
        .PULSE_MODE_EN (1'b1)
    ) spi_clk_div (
        .clk           (clk),
        .rst           (rst),
        .enable_i      (1'b1),
        .clk_out_o     (spi_pulse)
    );

    // 状态定义
    localparam S_IDLE      = 4'd0;
    localparam S_WREN      = 4'd1;   // 发送 WREN
    localparam S_WREN_CS   = 4'd2;   // 拉高 CS 完成 WREN
    localparam S_RD_CMD    = 4'd3;   // 发送 READ + 3 字节地址
    localparam S_RD_DATA   = 4'd4;   // 读取数据字节
    localparam S_RD_DONE   = 4'd5;   // 完成读取
    localparam S_WR_CMD    = 4'd6;   // 发送 PP + 3 字节地址 + 数据
    localparam S_WR_WAIT   = 4'd7;   // CS 拉高等待
    localparam S_RDSR      = 4'd8;   // 读状态寄存器
    localparam S_WR_DONE   = 4'd9;   // 写完成


    reg [3:0] state, state_next;
    reg [3:0] bit_cnt;
    reg [4:0] byte_cnt;
    reg [7:0] shift_reg;
    reg       spi_clk_en;
    reg       clk_phase;

    // 状态跳转
    always @(posedge clk or posedge rst) begin
        if (rst)
            state <= S_IDLE;
        else
            state <= state_next;
    end

    // 状态机逻辑（组合）
    always @(*) begin
        state_next = state;
        case (state)
            S_IDLE: begin
                if (cmd_i == 2'b01)      state_next = S_RD_CMD;
                else if (cmd_i == 2'b10) state_next = S_WREN;
            end

            S_WREN:
                if (bit_cnt == 4'd7 && spi_pulse && !clk_phase)
                    state_next = S_WREN_CS;
            S_WREN_CS: state_next = S_WR_CMD;

            S_RD_CMD:
                if (byte_cnt == 5'd3 && bit_cnt == 4'd7 && spi_pulse && !clk_phase)
                    state_next = S_RD_DATA;
            S_RD_DATA:
                if (bit_cnt == 4'd7 && spi_pulse && !clk_phase)
                    state_next = S_RD_DONE;
            S_RD_DONE: state_next = S_IDLE;

            S_WR_CMD:
                if (byte_cnt == 5'd4 && bit_cnt == 4'd7 && spi_pulse && !clk_phase)
                    state_next = S_WR_WAIT;
            S_WR_WAIT: state_next = S_RDSR;
            S_RDSR:
                if (bit_cnt == 4'd7 && spi_pulse && !clk_phase)
                    state_next = S_WR_DONE;
            S_WR_DONE: state_next = S_IDLE;

            default: state_next = S_IDLE;
        endcase
    end

    // SPI 时序控制（bit/byte 计数 + 移位 + I/O）
    always @(posedge clk or posedge rst) begin
        if (rst) begin
            bit_cnt    <= 4'd0;
            byte_cnt   <= 5'd0;
            shift_reg  <= 8'd0;
            rdata_o    <= 8'd0;
            busy_o     <= 1'b0;
            done_o     <= 1'b0;
            spi_cs_o   <= 1'b1;
            spi_clk_o  <= 1'b0;
            spi_mosi_o <= 1'b0;
            clk_phase  <= 1'b0;
        end else begin
            done_o <= 1'b0;

            case (state)
                S_IDLE: begin
                    busy_o    <= (cmd_i != 2'b00);
                    bit_cnt   <= 4'd0;
                    byte_cnt  <= 5'd0;
                    clk_phase <= 1'b0;
                    spi_cs_o  <= 1'b1;
                    spi_clk_o <= 1'b0;
                end

                // WREN: CS 拉低, 发送 0x06
                S_WREN: begin
                    spi_cs_o <= 1'b0;
                    if (spi_pulse) begin
                        clk_phase <= ~clk_phase;
                        if (!clk_phase)
                            spi_mosi_o <= (8'h06 >> (7 - bit_cnt)) & 1'b1;  // MSB first
                        else begin
                            spi_clk_o <= 1'b1;
                            bit_cnt <= bit_cnt + 1'd1;
                        end
                    end
                    if (clk_phase && spi_pulse)
                        spi_clk_o <= 1'b0;
                end

                S_WREN_CS: begin
                    spi_cs_o  <= 1'b1;
                    spi_clk_o <= 1'b0;
                    bit_cnt   <= 4'd0;
                    clk_phase <= 1'b0;
                end

                // READ CMD: CS 拉低, 发送 0x03 + 3 字节地址
                S_RD_CMD: begin
                    spi_cs_o <= 1'b0;
                    if (spi_pulse && !clk_phase) begin
                        if (byte_cnt == 5'd0)
                            spi_mosi_o <= (8'h03 >> (7 - bit_cnt)) & 1'b1;
                        else if (byte_cnt == 5'd1)
                            spi_mosi_o <= (addr_i[23:16] >> (7 - bit_cnt)) & 1'b1;
                        else if (byte_cnt == 5'd2)
                            spi_mosi_o <= (addr_i[15:8] >> (7 - bit_cnt)) & 1'b1;
                        else
                            spi_mosi_o <= (addr_i[7:0] >> (7 - bit_cnt)) & 1'b1;
                        clk_phase <= 1'b1;
                    end else if (spi_pulse && clk_phase) begin
                        spi_clk_o <= 1'b1;
                        bit_cnt <= bit_cnt + 1'd1;
                        if (bit_cnt == 4'd7) begin
                            byte_cnt <= byte_cnt + 1'd1;
                            bit_cnt  <= 4'd0;
                        end
                        clk_phase <= 1'b0;
                    end else if (!spi_pulse && clk_phase)
                        spi_clk_o <= 1'b0;
                end

                // READ DATA: 从 MISO 采样 1 字节
                S_RD_DATA: begin
                    if (spi_pulse && !clk_phase) begin
                        clk_phase <= 1'b1;
                    end else if (spi_pulse && clk_phase) begin
                        spi_clk_o <= 1'b1;
                        shift_reg <= {shift_reg[6:0], spi_miso_i};  // 上升沿采样
                        bit_cnt <= bit_cnt + 1'd1;
                        if (bit_cnt == 4'd7)
                            rdata_o <= {shift_reg[6:0], spi_miso_i};
                        clk_phase <= 1'b0;
                    end else if (!spi_pulse && clk_phase)
                        spi_clk_o <= 1'b0;
                end

                S_RD_DONE: begin
                    spi_cs_o <= 1'b1;
                    done_o   <= 1'b1;
                    busy_o   <= 1'b0;
                end

                // WRITE CMD: CS 拉低, 发送 0x02 + 3 字节地址 + 1 字节数据
                S_WR_CMD: begin
                    spi_cs_o <= 1'b0;
                    if (spi_pulse && !clk_phase) begin
                        if (byte_cnt == 5'd0)
                            spi_mosi_o <= (8'h02 >> (7 - bit_cnt)) & 1'b1;
                        else if (byte_cnt == 5'd1)
                            spi_mosi_o <= (addr_i[23:16] >> (7 - bit_cnt)) & 1'b1;
                        else if (byte_cnt == 5'd2)
                            spi_mosi_o <= (addr_i[15:8] >> (7 - bit_cnt)) & 1'b1;
                        else if (byte_cnt == 5'd3)
                            spi_mosi_o <= (addr_i[7:0] >> (7 - bit_cnt)) & 1'b1;
                        else
                            spi_mosi_o <= (wdata_i[7:0] >> (7 - bit_cnt)) & 1'b1;
                        clk_phase <= 1'b1;
                    end else if (spi_pulse && clk_phase) begin
                        spi_clk_o <= 1'b1;
                        bit_cnt <= bit_cnt + 1'd1;
                        if (bit_cnt == 4'd7) begin
                            byte_cnt <= byte_cnt + 1'd1;
                            bit_cnt  <= 4'd0;
                        end
                        clk_phase <= 1'b0;
                    end else if (!spi_pulse && clk_phase)
                        spi_clk_o <= 1'b0;
                end

                // 等待写入: CS 拉高, 读状态寄存器检查 WIP
                S_WR_WAIT: begin
                    spi_cs_o <= 1'b1;
                    bit_cnt  <= 4'd0;
                    byte_cnt <= 5'd0;
                end

                // 读状态寄存器 (0x05)
                S_RDSR: begin
                    spi_cs_o <= 1'b0;
                    if (spi_pulse && !clk_phase) begin
                        spi_mosi_o <= (8'h05 >> (7 - bit_cnt)) & 1'b1;
                        clk_phase <= 1'b1;
                    end else if (spi_pulse && clk_phase) begin
                        spi_clk_o <= 1'b1;
                        shift_reg <= {shift_reg[6:0], spi_miso_i};
                        bit_cnt   <= bit_cnt + 1'd1;
                        clk_phase <= 1'b0;
                    end else if (!spi_pulse && clk_phase)
                        spi_clk_o <= 1'b0;
                end

                S_WR_DONE: begin
                    spi_cs_o <= 1'b1;
                    done_o   <= 1'b1;
                    busy_o   <= 1'b0;
                end

                default:;
            endcase
        end
    end

endmodule
