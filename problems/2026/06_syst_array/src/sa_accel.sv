module sa_accel #(
    parameter WIDTH        = 16,
    parameter SIZE         = 4,
    parameter ADDR_WIDTH   = 32,
    parameter CNT_WIDTH    = 16,
    parameter M_DATA_WIDTH = SIZE * WIDTH,
    parameter S_ADDR_WIDTH = 32,
    parameter S_DATA_WIDTH = 32,
    parameter S_STRB_WIDTH = S_DATA_WIDTH / 8
) (
    input  logic clk,
    input  logic rst_n,

    input  logic [S_ADDR_WIDTH-1:0] s_axil_araddr,
    input  logic                    s_axil_arvalid,
    output logic                    s_axil_arready,

    output logic [S_DATA_WIDTH-1:0] s_axil_rdata,
    output logic [1:0]              s_axil_rresp,
    output logic                    s_axil_rvalid,
    input  logic                    s_axil_rready,

    input  logic [S_ADDR_WIDTH-1:0] s_axil_awaddr,
    input  logic                    s_axil_awvalid,
    output logic                    s_axil_awready,

    input  logic [S_DATA_WIDTH-1:0] s_axil_wdata,
    input  logic [S_STRB_WIDTH-1:0] s_axil_wstrb,
    input  logic                    s_axil_wvalid,
    output logic                    s_axil_wready,

    output logic [1:0]              s_axil_bresp,
    output logic                    s_axil_bvalid,
    input  logic                    s_axil_bready,

    output logic [ADDR_WIDTH-1:0]   m_axi_awaddr,
    output logic                    m_axi_awid,
    output logic [7:0]              m_axi_awlen,
    output logic [2:0]              m_axi_awsize,
    output logic [1:0]              m_axi_awburst,
    output logic                    m_axi_awvalid,
    input  logic                    m_axi_awready,

    output logic [M_DATA_WIDTH-1:0] m_axi_wdata,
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

    input  logic [M_DATA_WIDTH-1:0] m_axi_rdata,
    input  logic                    m_axi_rid,
    input  logic                    m_axi_rlast,
    input  logic                    m_axi_rvalid,
    output logic                    m_axi_rready
);
    localparam REG_AW = 5;
    localparam WORD_W = $clog2(S_STRB_WIDTH);

    localparam [REG_AW-1:0] REG_CTRL   = 5'h00;
    localparam [REG_AW-1:0] REG_STATUS = 5'h04;
    localparam [REG_AW-1:0] REG_B_ADDR = 5'h08;
    localparam [REG_AW-1:0] REG_A_ADDR = 5'h0C;
    localparam [REG_AW-1:0] REG_C_ADDR = 5'h10;
    localparam [REG_AW-1:0] REG_NUM    = 5'h14;
    localparam [REG_AW-1:0] REG_INFO   = 5'h18;

    logic [S_ADDR_WIDTH-1:0] reg_rd_addr;
    logic                    reg_rd_en;
    logic [S_DATA_WIDTH-1:0] reg_rd_data;
    logic                    reg_rd_okay;

    logic [S_ADDR_WIDTH-1:0] reg_wr_addr;
    logic [S_DATA_WIDTH-1:0] reg_wr_data;
    logic [S_STRB_WIDTH-1:0] reg_wr_strb;
    logic                    reg_wr_en;
    logic                    reg_wr_okay;

    logic [REG_AW-1:0] rd_off;
    logic [REG_AW-1:0] wr_off;

    logic [S_DATA_WIDTH-1:0] wr_mask;

    logic [S_DATA_WIDTH-1:0] b_addr;
    logic [S_DATA_WIDTH-1:0] a_addr;
    logic [S_DATA_WIDTH-1:0] c_addr;
    logic [CNT_WIDTH-1:0]    num;

    logic b_start;
    logic ac_start;
    logic busy;
    logic b_done;
    logic ac_done;

    assign rd_off = {reg_rd_addr[REG_AW-1:WORD_W], WORD_W'(0)};
    assign wr_off = {reg_wr_addr[REG_AW-1:WORD_W], WORD_W'(0)};

    assign b_start  = reg_wr_en & (wr_off == REG_CTRL) & reg_wr_strb[0] & reg_wr_data[0];
    assign ac_start = reg_wr_en & (wr_off == REG_CTRL) & reg_wr_strb[0] & reg_wr_data[1];

    generate
        for (genvar i = 0; i < S_STRB_WIDTH; i = i + 1) begin : strb_byte
            assign wr_mask[i*8 +: 8] = {8{reg_wr_strb[i]}};
        end
    endgenerate

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            b_addr <= 0;
            a_addr <= 0;
            c_addr <= 0;
            num    <= 0;
        end
        else if (reg_wr_en) begin
            case (wr_off)
                REG_B_ADDR: b_addr <= (b_addr & ~wr_mask) | (reg_wr_data & wr_mask);
                REG_A_ADDR: a_addr <= (a_addr & ~wr_mask) | (reg_wr_data & wr_mask);
                REG_C_ADDR: c_addr <= (c_addr & ~wr_mask) | (reg_wr_data & wr_mask);
                REG_NUM:    num    <= (num & ~wr_mask[CNT_WIDTH-1:0]) | (reg_wr_data[CNT_WIDTH-1:0] & wr_mask[CNT_WIDTH-1:0]);
                default: ;
            endcase
        end
    end

    always_ff @(posedge clk) begin
        if (reg_wr_en) begin
            case (wr_off)
                REG_CTRL,
                REG_B_ADDR,
                REG_A_ADDR,
                REG_C_ADDR,
                REG_NUM: reg_wr_okay <= 1'b1;
                default: reg_wr_okay <= 1'b0;
            endcase
        end
    end

    always_ff @(posedge clk) begin
        if (reg_rd_en) begin
            reg_rd_okay <= 1'b1;
            case (rd_off)
                REG_CTRL:   reg_rd_data <= 0;
                REG_STATUS: reg_rd_data <= S_DATA_WIDTH'({ac_done, b_done, busy});
                REG_B_ADDR: reg_rd_data <= b_addr;
                REG_A_ADDR: reg_rd_data <= a_addr;
                REG_C_ADDR: reg_rd_data <= c_addr;
                REG_NUM:    reg_rd_data <= S_DATA_WIDTH'(num);
                REG_INFO:   reg_rd_data <= {16'(SIZE), 16'(WIDTH)};
                default: begin
                    reg_rd_data <= 0;
                    reg_rd_okay <= 1'b0;
                end
            endcase
        end
    end

    axil2reg #(
        .ADDR_WIDTH (S_ADDR_WIDTH),
        .DATA_WIDTH (S_DATA_WIDTH),
        .STRB_WIDTH (S_STRB_WIDTH)
    ) axil2reg_mod (
        .clk            (clk),
        .rst_n          (rst_n),
        .s_axil_araddr  (s_axil_araddr),
        .s_axil_arvalid (s_axil_arvalid),
        .s_axil_arready (s_axil_arready),
        .s_axil_rdata   (s_axil_rdata),
        .s_axil_rresp   (s_axil_rresp),
        .s_axil_rvalid  (s_axil_rvalid),
        .s_axil_rready  (s_axil_rready),
        .s_axil_awaddr  (s_axil_awaddr),
        .s_axil_awvalid (s_axil_awvalid),
        .s_axil_awready (s_axil_awready),
        .s_axil_wdata   (s_axil_wdata),
        .s_axil_wstrb   (s_axil_wstrb),
        .s_axil_wvalid  (s_axil_wvalid),
        .s_axil_wready  (s_axil_wready),
        .s_axil_bresp   (s_axil_bresp),
        .s_axil_bvalid  (s_axil_bvalid),
        .s_axil_bready  (s_axil_bready),
        .reg_rd_addr    (reg_rd_addr),
        .reg_rd_en      (reg_rd_en),
        .reg_rd_data    (reg_rd_data),
        .reg_rd_okay    (reg_rd_okay),
        .reg_wr_addr    (reg_wr_addr),
        .reg_wr_data    (reg_wr_data),
        .reg_wr_strb    (reg_wr_strb),
        .reg_wr_en      (reg_wr_en),
        .reg_wr_okay    (reg_wr_okay)
    );

    sa_axi #(
        .WIDTH      (WIDTH),
        .SIZE       (SIZE),
        .ADDR_WIDTH (ADDR_WIDTH),
        .CNT_WIDTH  (CNT_WIDTH)
    ) sa_axi_mod (
        .clk           (clk),
        .rst_n         (rst_n),
        .i_b_start     (b_start),
        .i_b_addr      (ADDR_WIDTH'(b_addr)),
        .i_ac_start    (ac_start),
        .i_a_addr      (ADDR_WIDTH'(a_addr)),
        .i_c_addr      (ADDR_WIDTH'(c_addr)),
        .i_num         (num),
        .o_busy        (busy),
        .o_b_done      (b_done),
        .o_ac_done     (ac_done),
        .m_axi_awaddr  (m_axi_awaddr),
        .m_axi_awid    (m_axi_awid),
        .m_axi_awlen   (m_axi_awlen),
        .m_axi_awsize  (m_axi_awsize),
        .m_axi_awburst (m_axi_awburst),
        .m_axi_awvalid (m_axi_awvalid),
        .m_axi_awready (m_axi_awready),
        .m_axi_wdata   (m_axi_wdata),
        .m_axi_wlast   (m_axi_wlast),
        .m_axi_wvalid  (m_axi_wvalid),
        .m_axi_wready  (m_axi_wready),
        .m_axi_bid     (m_axi_bid),
        .m_axi_bvalid  (m_axi_bvalid),
        .m_axi_bready  (m_axi_bready),
        .m_axi_araddr  (m_axi_araddr),
        .m_axi_arid    (m_axi_arid),
        .m_axi_arlen   (m_axi_arlen),
        .m_axi_arsize  (m_axi_arsize),
        .m_axi_arburst (m_axi_arburst),
        .m_axi_arvalid (m_axi_arvalid),
        .m_axi_arready (m_axi_arready),
        .m_axi_rdata   (m_axi_rdata),
        .m_axi_rid     (m_axi_rid),
        .m_axi_rlast   (m_axi_rlast),
        .m_axi_rvalid  (m_axi_rvalid),
        .m_axi_rready  (m_axi_rready)
    );

endmodule
