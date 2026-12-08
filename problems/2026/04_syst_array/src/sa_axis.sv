module sa_axis #(
    parameter WIDTH = 16,
    parameter SIZE  = 4
) (
    input  logic clk,
    input  logic rst_n,

    input  logic                    s_axis_tvalid,
    output logic                    s_axis_tready,
    input  logic [SIZE*WIDTH-1:0]   s_axis_tdata,
    input  logic                    s_axis_tlast,

    output logic                    m_axis_tvalid,
    input  logic                    m_axis_tready,
    output logic [SIZE*WIDTH-1:0]   m_axis_tdata,
    output logic                    m_axis_tlast
);
    localparam IN_CNT_WIDTH  = $clog2(2 * SIZE);
    localparam OUT_CNT_WIDTH = $clog2(SIZE);

    logic [IN_CNT_WIDTH-1:0]  in_cnt;
    logic [OUT_CNT_WIDTH-1:0] out_cnt;

    logic s_transfer;
    logic m_transfer;
    logic in_we;

    assign s_transfer = s_axis_tvalid & s_axis_tready;
    assign m_transfer = m_axis_tvalid & m_axis_tready;

    assign in_we        = (in_cnt < IN_CNT_WIDTH'(SIZE));
    assign m_axis_tlast = (out_cnt == OUT_CNT_WIDTH'(SIZE - 1));

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            in_cnt <= 0;
        end
        else if (s_transfer) begin
            if (in_cnt == IN_CNT_WIDTH'(2 * SIZE - 1)) begin
                in_cnt <= 0;
            end
            else begin
                in_cnt <= in_cnt + 1'b1;
            end
        end
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            out_cnt <= 0;
        end
        else if (m_transfer) begin
            if (m_axis_tlast) begin
                out_cnt <= 0;
            end
            else begin
                out_cnt <= out_cnt + 1'b1;
            end
        end
    end

    sa_flow_control #(
        .WIDTH (WIDTH),
        .SIZE  (SIZE)
    ) sa_flow_control_mod (
        .clk     (clk),
        .rst_n   (rst_n),
        .i_a     (s_axis_tdata),
        .i_a_vld (s_axis_tvalid),
        .i_c_vld (~in_we),
        .i_we    (in_we),
        .i_c_rdy (m_axis_tready),
        .o_a_rdy (s_axis_tready),
        .o_c     (m_axis_tdata),
        .o_c_vld (m_axis_tvalid)
    );

endmodule
