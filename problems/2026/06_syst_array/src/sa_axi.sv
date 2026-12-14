module sa_axi #(
    parameter WIDTH      = 16,
    parameter SIZE       = 4,
    parameter ADDR_WIDTH = 32,
    parameter CNT_WIDTH  = 16,
    parameter DATA_WIDTH = SIZE * WIDTH
) (
    input  logic clk,
    input  logic rst_n,

    input  logic                    i_b_start,
    input  logic [ADDR_WIDTH-1:0]   i_b_addr,

    input  logic                    i_ac_start,
    input  logic [ADDR_WIDTH-1:0]   i_a_addr,
    input  logic [ADDR_WIDTH-1:0]   i_c_addr,
    input  logic [CNT_WIDTH-1:0]    i_num,

    output logic                    o_busy,
    output logic                    o_b_done,
    output logic                    o_ac_done,

    output logic [ADDR_WIDTH-1:0]   m_axi_awaddr,
    output logic                    m_axi_awid,
    output logic [7:0]              m_axi_awlen,
    output logic [2:0]              m_axi_awsize,
    output logic [1:0]              m_axi_awburst,
    output logic                    m_axi_awvalid,
    input  logic                    m_axi_awready,

    output logic [DATA_WIDTH-1:0]   m_axi_wdata,
    output logic                    m_axi_wlast,
    output logic                    m_axi_wvalid,
    input  logic                    m_axi_wready,

    input  logic                    m_axi_bid,
    input  logic                    m_axi_bvalid,
    output logic                    m_axi_bready,

    output logic [ADDR_WIDTH-1:0]   m_axi_araddr,
    output logic                    m_axi_arid,
    output logic [7:0]              m_axi_arlen,
    output logic [2:0]              m_axi_arsize,
    output logic [1:0]              m_axi_arburst,
    output logic                    m_axi_arvalid,
    input  logic                    m_axi_arready,

    input  logic [DATA_WIDTH-1:0]   m_axi_rdata,
    input  logic                    m_axi_rid,
    input  logic                    m_axi_rlast,
    input  logic                    m_axi_rvalid,
    output logic                    m_axi_rready
);
    localparam BEAT_SHIFT    = $clog2(DATA_WIDTH / 8);
    localparam MAT_SHIFT     = BEAT_SHIFT + $clog2(SIZE);
    localparam OUT_CNT_WIDTH = $clog2(SIZE);

    assign m_axi_awid    = 1'b0;
    assign m_axi_awlen   = 8'(SIZE - 1);
    assign m_axi_awsize  = 3'(BEAT_SHIFT);
    assign m_axi_awburst = 2'd1;

    assign m_axi_arid    = 1'b0;
    assign m_axi_arlen   = 8'(SIZE - 1);
    assign m_axi_arsize  = 3'(BEAT_SHIFT);
    assign m_axi_arburst = 2'd1;
    assign m_axi_bready  = 1'b1;

    logic rd_b;

    logic [SIZE-1:0][WIDTH-1:0] tr_col;
    logic                       tr_vld;
    logic                       tr_rdy;
    logic                       tr_last;

    logic [SIZE-1:0][WIDTH-1:0] sa_a;
    logic                       sa_a_vld;
    logic                       sa_a_rdy;

    logic [OUT_CNT_WIDTH-1:0]   out_cnt;

    assign sa_a         = rd_b ? tr_col : m_axi_rdata;
    assign sa_a_vld     = rd_b ? tr_vld : m_axi_rvalid;
    assign m_axi_rready = rd_b ? tr_rdy : sa_a_rdy;

    assign m_axi_wlast  = (out_cnt == OUT_CNT_WIDTH'(SIZE - 1));

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            out_cnt <= 0;
        end
        else if (m_axi_wvalid & m_axi_wready) begin
            if (m_axi_wlast) begin
                out_cnt <= 0;
            end
            else begin
                out_cnt <= out_cnt + 1'b1;
            end
        end
    end

    addr_gen #(
        .ADDR_WIDTH (ADDR_WIDTH),
        .CNT_WIDTH  (CNT_WIDTH),
        .MAT_SHIFT  (MAT_SHIFT)
    ) addr_gen_mod (
        .clk           (clk),
        .rst_n         (rst_n),
        .i_b_start     (i_b_start),
        .i_b_addr      (i_b_addr),
        .i_ac_start    (i_ac_start),
        .i_a_addr      (i_a_addr),
        .i_c_addr      (i_c_addr),
        .i_num         (i_num),
        .i_b_loaded    (tr_vld & sa_a_rdy & tr_last),
        .o_busy        (o_busy),
        .o_b_done      (o_b_done),
        .o_ac_done     (o_ac_done),
        .o_rd_b        (rd_b),
        .o_rd_addr     (m_axi_araddr),
        .o_rd_addr_vld (m_axi_arvalid),
        .i_rd_addr_rdy (m_axi_arready),
        .o_wr_addr     (m_axi_awaddr),
        .o_wr_addr_vld (m_axi_awvalid),
        .i_wr_addr_rdy (m_axi_awready),
        .i_wr_resp_vld (m_axi_bvalid & m_axi_bready)
    );

    transpose #(
        .WIDTH (WIDTH),
        .SIZE  (SIZE)
    ) transpose_mod (
        .clk    (clk),
        .rst_n  (rst_n),
        .i_row  (m_axi_rdata),
        .i_vld  (m_axi_rvalid & rd_b),
        .o_rdy  (tr_rdy),
        .o_col  (tr_col),
        .o_vld  (tr_vld),
        .i_rdy  (sa_a_rdy & rd_b),
        .o_last (tr_last)
    );

    sa_flow_control #(
        .WIDTH (WIDTH),
        .SIZE  (SIZE)
    ) sa_flow_control_mod (
        .clk     (clk),
        .rst_n   (rst_n),
        .i_a     (sa_a),
        .i_a_vld (sa_a_vld),
        .i_c_vld (~rd_b),
        .i_we    (rd_b),
        .i_c_rdy (m_axi_wready),
        .o_a_rdy (sa_a_rdy),
        .o_c     (m_axi_wdata),
        .o_c_vld (m_axi_wvalid)
    );

endmodule
