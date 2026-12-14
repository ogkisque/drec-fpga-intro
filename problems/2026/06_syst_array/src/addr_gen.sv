module addr_gen #(
    parameter ADDR_WIDTH = 32,
    parameter CNT_WIDTH  = 16,
    parameter MAT_SHIFT  = 5
) (
    input  logic clk,
    input  logic rst_n,

    input  logic                    i_b_start,
    input  logic [ADDR_WIDTH-1:0]   i_b_addr,

    input  logic                    i_ac_start,
    input  logic [ADDR_WIDTH-1:0]   i_a_addr,
    input  logic [ADDR_WIDTH-1:0]   i_c_addr,
    input  logic [CNT_WIDTH-1:0]    i_num,

    input  logic                    i_b_loaded,

    output logic                    o_busy,
    output logic                    o_b_done,
    output logic                    o_ac_done,
    output logic                    o_rd_b,

    output logic [ADDR_WIDTH-1:0]   o_rd_addr,
    output logic                    o_rd_addr_vld,
    input  logic                    i_rd_addr_rdy,

    output logic [ADDR_WIDTH-1:0]   o_wr_addr,
    output logic                    o_wr_addr_vld,
    input  logic                    i_wr_addr_rdy,

    input  logic                    i_wr_resp_vld
);
    logic [ADDR_WIDTH-1:0] rd_base;
    logic [ADDR_WIDTH-1:0] wr_base;
    logic [CNT_WIDTH-1:0]  max_cnt;

    logic [CNT_WIDTH-1:0]  rd_cnt;
    logic [CNT_WIDTH-1:0]  wr_cnt;
    logic [CNT_WIDTH-1:0]  resp_cnt;

    logic b_busy;
    logic ac_busy;

    logic b_start;
    logic ac_start;
    logic rd_transfer;
    logic wr_transfer;

    assign o_busy      = b_busy | ac_busy;

    assign b_start     = i_b_start  & ~o_busy;
    assign ac_start    = i_ac_start & ~o_busy & ~i_b_start & (i_num != 0);

    assign rd_transfer = o_rd_addr_vld & i_rd_addr_rdy;
    assign wr_transfer = o_wr_addr_vld & i_wr_addr_rdy;

    assign o_rd_addr = rd_base + (ADDR_WIDTH'(rd_cnt) << MAT_SHIFT);
    assign o_wr_addr = wr_base + (ADDR_WIDTH'(wr_cnt) << MAT_SHIFT);

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            rd_base <= 0;
            wr_base <= 0;
            max_cnt <= 0;
            o_rd_b  <= 1'b0;
        end
        else if (b_start) begin
            rd_base <= i_b_addr;
            max_cnt <= 0;
            o_rd_b  <= 1'b1;
        end
        else if (ac_start) begin
            rd_base <= i_a_addr;
            wr_base <= i_c_addr;
            max_cnt <= i_num - 1'b1;
            o_rd_b  <= 1'b0;
        end
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            o_rd_addr_vld <= 1'b0;
            rd_cnt        <= 0;
        end
        else if (b_start | ac_start) begin
            o_rd_addr_vld <= 1'b1;
            rd_cnt        <= 0;
        end
        else if (rd_transfer) begin
            o_rd_addr_vld <= (rd_cnt != max_cnt);
            rd_cnt        <= rd_cnt + 1'b1;
        end
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            o_wr_addr_vld <= 1'b0;
            wr_cnt        <= 0;
        end
        else if (ac_start) begin
            o_wr_addr_vld <= 1'b1;
            wr_cnt        <= 0;
        end
        else if (wr_transfer) begin
            o_wr_addr_vld <= (wr_cnt != max_cnt);
            wr_cnt        <= wr_cnt + 1'b1;
        end
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            b_busy   <= 1'b0;
            o_b_done <= 1'b0;
        end
        else if (b_start) begin
            b_busy   <= 1'b1;
            o_b_done <= 1'b0;
        end
        else if (b_busy & i_b_loaded) begin
            b_busy   <= 1'b0;
            o_b_done <= 1'b1;
        end
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            ac_busy   <= 1'b0;
            o_ac_done <= 1'b0;
            resp_cnt  <= 0;
        end
        else if (ac_start) begin
            ac_busy   <= 1'b1;
            o_ac_done <= 1'b0;
            resp_cnt  <= 0;
        end
        else if (ac_busy & i_wr_resp_vld) begin
            resp_cnt <= resp_cnt + 1'b1;
            if (resp_cnt == max_cnt) begin
                ac_busy   <= 1'b0;
                o_ac_done <= 1'b1;
            end
        end
    end
endmodule
