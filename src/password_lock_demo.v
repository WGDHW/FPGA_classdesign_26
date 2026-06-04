`timescale 1ns/1ns

module password_lock_demo(
    input              clk,                // 系统时钟 27MHz
    input              rst,                // 复位

    // 4×4 矩阵键盘
    input  [3:0]      key_col,            // 列输入
    output [3:0]      key_row,            // 行扫描输出

    // 板载按键（低有效，带外部上拉）
    input             btn_confirm,        // 确认键
    input             btn_cancel,         // 取消键
    input             btn_set,            // 设置键

    // 6 位数码管
    output [5:0]      dig,                // 位选
    output [7:0]      seg,                // 段选（含 dp）

    // LED
    output            lock_led,           // 锁定指示灯
    output            status_led,         // 状态指示灯

    // 蜂鸣器（PWM 驱动）
    output            buzzer,

    // SPI Flash
    output            spi_cs,
    output            spi_clk,
    output            spi_mosi,
    input             spi_miso
);

    // 键盘扫描
    wire [3:0] key_val;
    wire       key_valid;

    keypad_scan #(
        .CLK_FREQ_Hz  (27_000_000),
        .SCAN_FREQ_Hz (1000)
    ) keypad_scan_inst (
        .clk          (clk),
        .rst          (rst),
        .key_col_i    (key_col),
        .key_row_o    (key_row),
        .key_val_o    (key_val),
        .key_valid_o  (key_valid)
    );

    // 板载按键消抖（3 个）
    wire btn_c_press, btn_c_release;
    wire btn_x_press, btn_x_release;
    wire btn_s_press, btn_s_release;

    key_db #(
        .NEG_LOGIC_IN (1'b1),          // 低有效按键
        .CLK_FREQ_Hz  (27_000_000)
    ) key_db_confirm (
        .clk          (clk),
        .rst          (rst),
        .key_i        (btn_confirm),
        .key_db_o     (),
        .key_press_o  (btn_c_press),
        .key_release_o(btn_c_release)
    );

    key_db #(
        .NEG_LOGIC_IN (1'b1),
        .CLK_FREQ_Hz  (27_000_000)
    ) key_db_cancel (
        .clk          (clk),
        .rst          (rst),
        .key_i        (btn_cancel),
        .key_db_o     (),
        .key_press_o  (btn_x_press),
        .key_release_o(btn_x_release)
    );

    key_db #(
        .NEG_LOGIC_IN (1'b1),
        .CLK_FREQ_Hz  (27_000_000)
    ) key_db_set (
        .clk          (clk),
        .rst          (rst),
        .key_i        (btn_set),
        .key_db_o     (),
        .key_press_o  (btn_s_press),
        .key_release_o(btn_s_release)
    );

    // SPI Flash 控制器
    wire [1:0]  flash_cmd;
    wire [23:0] flash_addr;
    wire [7:0]  flash_wdata;
    wire [7:0]  flash_rdata;
    wire        flash_busy;
    wire        flash_done;

    spi_flash_ctrl #(
        .CLK_FREQ_Hz (27_000_000),
        .FLASH_ADDR  (24'h1F0000)
    ) spi_flash_inst (
        .clk         (clk),
        .rst         (rst),
        .cmd_i       (flash_cmd),
        .addr_i      (flash_addr),
        .wdata_i     (flash_wdata),
        .rdata_o     (flash_rdata),
        .busy_o      (flash_busy),
        .done_o      (flash_done),
        .spi_cs_o    (spi_cs),
        .spi_clk_o   (spi_clk),
        .spi_mosi_o  (spi_mosi),
        .spi_miso_i  (spi_miso)
    );

    // 密码锁核心状态机
    wire        lock;
    wire [23:0] display_data;
    wire        led;
    wire        buzzer_en;

    password_lock_top #(
        .CLK_FREQ_Hz (27_000_000),
        .LOCK_TIME_S (30),
        .PASS_TIME_S (5),
        .FAIL_TIME_S (2),
        .MAX_ERR_CNT (3),
        .FLASH_BASE  (24'h1F0000)
    ) lock_inst (
        .clk          (clk),
        .rst          (rst),
        .key_val_i    (key_val),
        .key_valid_i  (key_valid),
        .btn_confirm_i(btn_c_press),
        .btn_cancel_i (btn_x_press),
        .btn_set_i    (btn_s_press),
        .flash_cmd_o  (flash_cmd),
        .flash_addr_o (flash_addr),
        .flash_wdata_o(flash_wdata),
        .flash_rdata_i(flash_rdata),
        .flash_busy_i (flash_busy),
        .flash_done_i (flash_done),
        .lock_o       (lock),
        .display_data_o(display_data),
        .led_o        (led),
        .buzzer_en_o  (buzzer_en)
    );

    // 6 位数码管扫描显示
    seg_ctrl_6 #(
        .CLK_FREQ_Hz   (27_000_000),
        .SCAN_FREQ_Hz  (1000),
        .DIG_NEG_LOGIC (1'b0),
        .SEG_NEG_LOGIC (1'b0)
    ) seg_ctrl_6_inst (
        .clk           (clk),
        .rst           (rst),
        .data_i        (display_data),
        .dig_o         (dig[5:0]),
        .seg_o         (seg[7:0])
    );

    // 蜂鸣器 PWM 驱动（25% 占空比）
    pwm_ctrl pwm_inst (
        .clk          (clk),
        .rst          (rst),
        .enable_i     (buzzer_en),
        .thres_i      (16'h4000),
        .pwm_o        (buzzer)
    );

    // LED 输出：0=开锁(亮), 1=锁定(灭)
    assign lock_led   = lock;
    assign status_led = led;

endmodule
