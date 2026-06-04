`timescale 1ns/1ns

module password_lock_top #(
    parameter CLK_FREQ_Hz   = 27_000_000,
    parameter LOCK_TIME_S   = 30,
    parameter PASS_TIME_S   = 5,
    parameter FAIL_TIME_S   = 2,
    parameter MAX_ERR_CNT   = 3,
    parameter FLASH_BASE    = 24'h1F0000
)(
    input              clk,
    input              rst,

    input  [3:0]      key_val_i,
    input             key_valid_i,
    input             btn_confirm_i,
    input             btn_cancel_i,
    input             btn_set_i,

    // Flash 接口
    output reg [1:0]  flash_cmd_o,
    output reg [23:0] flash_addr_o,
    output reg [7:0]  flash_wdata_o,
    input      [7:0]  flash_rdata_i,
    input             flash_busy_i,
    input             flash_done_i,

    // 输出
    output reg         lock_o,
    output reg [23:0]  display_data_o,
    output reg         led_o,
    output reg         buzzer_en_o
);

    localparam S_WAIT_FLASH = 4'd0;
    localparam S_IDLE       = 4'd1;
    localparam S_INPUT      = 4'd2;
    localparam S_PASS       = 4'd3;
    localparam S_FAIL       = 4'd4;
    localparam S_LOCK       = 4'd5;
    localparam S_SET_VERIFY = 4'd6;
    localparam S_SET_NEW1   = 4'd7;
    localparam S_SET_NEW2   = 4'd8;
    localparam S_SET_CHECK  = 4'd9;
    localparam S_SET_WRITE  = 4'd10;

    reg [3:0] state;

    // 密码存储
    reg [3:0] stored_pwd  [0:5];
    reg [3:0] input_buf   [0:5];
    reg [2:0] input_cnt;
    reg [3:0] new_pwd1    [0:5];
    reg [3:0] new_pwd2    [0:5];
    reg [3:0] flash_rd_buf[0:5];

    // 计数器
    reg [2:0]  err_cnt;
    reg [31:0] timer;

    // Flash 读写控制
    reg [2:0]  flash_rd_idx;
    reg        flash_rd_done;
    reg [2:0]  flash_wr_idx;
    reg        flash_wr_busy;
    reg        flash_wr_done;
    reg        flash_wr_req;

    // 一秒脉冲
    wire pulse_1Hz;
    freq_div #(
        .DIV_RATE      (CLK_FREQ_Hz),
        .PULSE_MODE_EN (1'b1)
    ) sec_div (
        .clk           (clk),
        .rst           (rst),
        .enable_i      (1'b1),
        .clk_out_o     (pulse_1Hz)
    );

    // 密码比对
    wire pwd_match;
    assign pwd_match = (input_buf[0] == stored_pwd[0])
                    && (input_buf[1] == stored_pwd[1])
                    && (input_buf[2] == stored_pwd[2])
                    && (input_buf[3] == stored_pwd[3])
                    && (input_buf[4] == stored_pwd[4])
                    && (input_buf[5] == stored_pwd[5]);

    wire new_pwd_match;
    assign new_pwd_match = (new_pwd1[0] == new_pwd2[0])
                        && (new_pwd1[1] == new_pwd2[1])
                        && (new_pwd1[2] == new_pwd2[2])
                        && (new_pwd1[3] == new_pwd2[3])
                        && (new_pwd1[4] == new_pwd2[4])
                        && (new_pwd1[5] == new_pwd2[5]);

    integer i;

    // Flash 读写控制（单 always 块，优先：上电读取 > 写入请求）
    always @(posedge clk or posedge rst) begin
        if (rst) begin
            flash_cmd_o   <= 2'b00;
            flash_addr_o  <= 24'd0;
            flash_wdata_o <= 8'd0;
            flash_rd_idx  <= 3'd0;
            flash_rd_done <= 1'b0;
            flash_wr_busy <= 1'b0;
            flash_wr_idx  <= 3'd0;
            flash_wr_done <= 1'b0;
        end else if (!flash_rd_done) begin
            // 上电读取阶段
            flash_wr_busy <= 1'b0;
            flash_wr_done <= 1'b0;
            if (!flash_busy_i && flash_cmd_o == 2'b00) begin
                flash_addr_o <= FLASH_BASE + {21'd0, flash_rd_idx};
                flash_cmd_o  <= 2'b01;
            end else if (flash_done_i && flash_cmd_o == 2'b01) begin
                flash_rd_buf[flash_rd_idx] <= flash_rdata_i[3:0];
                flash_cmd_o <= 2'b00;
                if (flash_rd_idx == 3'd5)
                    flash_rd_done <= 1'b1;
                else
                    flash_rd_idx <= flash_rd_idx + 1'd1;
            end
        end else if (flash_wr_req && !flash_wr_busy) begin
            // 主状态机请求写入
            flash_wr_busy <= 1'b1;
            flash_wr_idx  <= 3'd0;
        end else if (flash_wr_busy) begin
            // 写入阶段
            flash_wr_done <= 1'b0;
            if (!flash_busy_i && flash_cmd_o == 2'b00) begin
                flash_addr_o  <= FLASH_BASE + {21'd0, flash_wr_idx};
                flash_wdata_o <= {4'd0, new_pwd1[flash_wr_idx]};
                flash_cmd_o   <= 2'b10;
            end else if (flash_done_i && flash_cmd_o == 2'b10) begin
                flash_cmd_o <= 2'b00;
                if (flash_wr_idx == 3'd5) begin
                    flash_wr_busy <= 1'b0;
                    flash_wr_done <= 1'b1;
                end else begin
                    flash_wr_idx <= flash_wr_idx + 1'd1;
                end
            end
        end else begin
            // 空闲
            flash_cmd_o   <= 2'b00;
            flash_wr_done <= 1'b0;
        end
    end

    // 主状态机
    always @(posedge clk or posedge rst) begin
        if (rst) begin
            state        <= S_WAIT_FLASH;
            lock_o       <= 1'b1;
            led_o        <= 1'b0;
            buzzer_en_o  <= 1'b0;
            input_cnt    <= 3'd0;
            err_cnt      <= 3'd0;
            timer        <= 32'd0;
            flash_wr_req <= 1'b0;
            for (i = 0; i < 6; i = i + 1) begin
                input_buf[i] <= 4'd0;
                new_pwd1[i]  <= 4'd0;
                new_pwd2[i]  <= 4'd0;
            end
        end else begin
            buzzer_en_o <= 1'b0;

            case (state)

                S_WAIT_FLASH: begin
                    lock_o <= 1'b1;
                    led_o  <= 1'b0;
                    if (flash_rd_done) begin
                        // 空白 Flash 检测：全 0xF → 默认密码 123456
                        if ((flash_rd_buf[0] == 4'hF) &&
                            (flash_rd_buf[1] == 4'hF) &&
                            (flash_rd_buf[2] == 4'hF) &&
                            (flash_rd_buf[3] == 4'hF) &&
                            (flash_rd_buf[4] == 4'hF) &&
                            (flash_rd_buf[5] == 4'hF)) begin
                            stored_pwd[0] <= 4'd1;
                            stored_pwd[1] <= 4'd2;
                            stored_pwd[2] <= 4'd3;
                            stored_pwd[3] <= 4'd4;
                            stored_pwd[4] <= 4'd5;
                            stored_pwd[5] <= 4'd6;
                        end else begin
                            for (i = 0; i < 6; i = i + 1)
                                stored_pwd[i] <= flash_rd_buf[i];
                        end
                        state     <= S_IDLE;
                        input_cnt <= 3'd0;
                    end
                end

                S_IDLE: begin
                    lock_o    <= 1'b1;
                    led_o     <= 1'b0;
                    input_cnt <= 3'd0;
                    if (btn_set_i) begin
                        state     <= S_SET_VERIFY;
                        input_cnt <= 3'd0;
                    end else if (key_valid_i && (key_val_i <= 4'd9)) begin
                        input_buf[0] <= key_val_i;
                        input_cnt    <= 3'd1;
                        state        <= S_INPUT;
                    end
                end

                S_INPUT: begin
                    if (btn_cancel_i) begin
                        state     <= S_IDLE;
                        input_cnt <= 3'd0;
                    end else if (key_valid_i && (key_val_i <= 4'd9) && (input_cnt < 3'd6)) begin
                        input_buf[input_cnt] <= key_val_i;
                        input_cnt <= input_cnt + 1'd1;
                    end else if (btn_confirm_i && (input_cnt == 3'd6)) begin
                        state     <= pwd_match ? S_PASS : S_FAIL;
                        input_cnt <= 3'd0;
                        if (pwd_match) begin
                            err_cnt     <= 3'd0;
                            lock_o      <= 1'b0;
                            led_o       <= 1'b1;
                            timer       <= PASS_TIME_S;
                            buzzer_en_o <= 1'b1;
                        end else begin
                            err_cnt     <= err_cnt + 1'd1;
                            timer       <= FAIL_TIME_S;
                            buzzer_en_o <= 1'b1;
                        end
                    end
                end

                S_PASS: begin
                    lock_o <= 1'b0;
                    if (pulse_1Hz && (timer > 0))
                        timer <= timer - 1'd1;
                    if (timer == 32'd1) begin
                        lock_o <= 1'b1;
                        led_o  <= 1'b0;
                    end
                    if (timer == 32'd0)
                        state <= S_IDLE;
                end

                S_FAIL: begin
                    lock_o <= 1'b1;
                    if (pulse_1Hz && (timer > 0))
                        timer <= timer - 1'd1;
                    if (timer == 32'd0) begin
                        if (err_cnt >= MAX_ERR_CNT) begin
                            state <= S_LOCK;
                            timer <= LOCK_TIME_S;
                        end else begin
                            state <= S_IDLE;
                        end
                    end
                end

                S_LOCK: begin
                    lock_o <= 1'b1;
                    if (pulse_1Hz && (timer > 0)) begin
                        timer <= timer - 1'd1;
                        led_o <= ~led_o;
                    end
                    if (timer == 32'd0) begin
                        state   <= S_IDLE;
                        err_cnt <= 3'd0;
                        led_o   <= 1'b0;
                    end
                end

                S_SET_VERIFY: begin
                    if (btn_cancel_i) begin
                        state     <= S_IDLE;
                        input_cnt <= 3'd0;
                    end else if (key_valid_i && (key_val_i <= 4'd9) && (input_cnt < 3'd6)) begin
                        input_buf[input_cnt] <= key_val_i;
                        input_cnt <= input_cnt + 1'd1;
                    end else if (btn_confirm_i && (input_cnt == 3'd6)) begin
                        input_cnt <= 3'd0;
                        if (pwd_match) begin
                            state       <= S_SET_NEW1;
                            buzzer_en_o <= 1'b1;
                        end else begin
                            state <= S_IDLE;
                        end
                    end
                end

                S_SET_NEW1: begin
                    if (btn_cancel_i) begin
                        state     <= S_IDLE;
                        input_cnt <= 3'd0;
                    end else if (key_valid_i && (key_val_i <= 4'd9) && (input_cnt < 3'd6)) begin
                        new_pwd1[input_cnt]  <= key_val_i;
                        input_buf[input_cnt] <= key_val_i;
                        input_cnt <= input_cnt + 1'd1;
                    end else if (btn_confirm_i && (input_cnt == 3'd6)) begin
                        state     <= S_SET_NEW2;
                        input_cnt <= 3'd0;
                    end
                end

                S_SET_NEW2: begin
                    if (btn_cancel_i) begin
                        state     <= S_IDLE;
                        input_cnt <= 3'd0;
                    end else if (key_valid_i && (key_val_i <= 4'd9) && (input_cnt < 3'd6)) begin
                        new_pwd2[input_cnt]  <= key_val_i;
                        input_buf[input_cnt] <= key_val_i;
                        input_cnt <= input_cnt + 1'd1;
                    end else if (btn_confirm_i && (input_cnt == 3'd6)) begin
                        state     <= S_SET_CHECK;
                        input_cnt <= 3'd0;
                    end
                end

                S_SET_CHECK: begin
                    if (new_pwd_match) begin
                        for (i = 0; i < 6; i = i + 1)
                            stored_pwd[i] <= new_pwd1[i];
                        flash_wr_req <= 1'b1;
                        state        <= S_SET_WRITE;
                        buzzer_en_o  <= 1'b1;
                    end else begin
                        state <= S_IDLE;
                    end
                end

                S_SET_WRITE: begin
                    flash_wr_req <= 1'b0;
                    if (flash_wr_done)
                        state <= S_IDLE;
                end

                default: state <= S_IDLE;
            endcase
        end
    end

    // 显示输出
    always @(*) begin
        display_data_o = {6{4'hF}};
        case (state)
            S_WAIT_FLASH: display_data_o = {6{4'd0}};
            S_IDLE:       display_data_o = {6{4'hF}};
            S_INPUT, S_SET_VERIFY, S_SET_NEW1, S_SET_NEW2: begin
                for (i = 0; i < 6; i = i + 1) begin
                    if (i < input_cnt)
                        display_data_o[i*4 +: 4] = input_buf[i];
                    else
                        display_data_o[i*4 +: 4] = 4'hF;
                end
            end
            S_PASS:      display_data_o = {6{4'd8}};
            S_FAIL:      display_data_o = {20'hFFFFF, err_cnt + 1'b1};
            S_LOCK:      display_data_o = {16'hFFFF, 4'd0, timer[3:0]};
            S_SET_CHECK: display_data_o = {6{4'hA}};
            S_SET_WRITE: display_data_o = {6{4'd1}};
            default: ;
        endcase
    end

endmodule
