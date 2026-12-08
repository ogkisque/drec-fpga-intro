module axis_fifo #(
    parameter DATA_WIDTH = 16,
    parameter ADDR_WIDTH = 3
) (
    input  logic clk,
    input  logic rst_n,

    input  logic                    s_axis_tvalid,
    output logic                    s_axis_tready,
    input  logic [DATA_WIDTH-1:0]   s_axis_tdata,
    input  logic                    s_axis_tlast,

    output logic                    m_axis_tvalid,
    input  logic                    m_axis_tready,
    output logic [DATA_WIDTH-1:0]   m_axis_tdata,
    output logic                    m_axis_tlast
);
    logic fifo_full;
    logic fifo_empty;

    assign s_axis_tready = ~fifo_full;
    assign m_axis_tvalid = ~fifo_empty;

    fifo #(
        .DATA_WIDTH (DATA_WIDTH + 1),
        .ADDR_WIDTH (ADDR_WIDTH)
    ) fifo_mod (
        .clk     (clk),
        .rst_n   (rst_n),
        .i_data  ({s_axis_tlast, s_axis_tdata}),
        .i_wr_en (s_axis_tvalid),
        .i_rd_en (m_axis_tready),
        .o_data  ({m_axis_tlast, m_axis_tdata}),
        .o_full  (fifo_full),
        .o_empty (fifo_empty)
    );

endmodule
