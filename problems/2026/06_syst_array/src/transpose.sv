module transpose #(
    parameter WIDTH = 16,
    parameter SIZE  = 4
) (
    input  logic clk,
    input  logic rst_n,

    input  logic [SIZE-1:0][WIDTH-1:0]  i_row,
    input  logic                        i_vld,
    output logic                        o_rdy,

    output logic [SIZE-1:0][WIDTH-1:0]  o_col,
    output logic                        o_vld,
    input  logic                        i_rdy,
    output logic                        o_last
);
    localparam CNT_WIDTH = $clog2(SIZE);

    logic [SIZE-1:0][SIZE-1:0][WIDTH-1:0] mem;
    logic [CNT_WIDTH-1:0]                 cnt;
    logic                                 full;
    logic                                 cnt_last;
    logic                                 in_transfer;
    logic                                 out_transfer;

    assign o_rdy        = ~full;
    assign o_vld        = full;
    assign o_last       = cnt_last;

    assign cnt_last     = (cnt == CNT_WIDTH'(SIZE - 1));
    assign in_transfer  = i_vld & o_rdy;
    assign out_transfer = o_vld & i_rdy;

    generate
        for (genvar i = 0; i < SIZE; i = i + 1) begin : col
            assign o_col[i] = mem[i][CNT_WIDTH'(SIZE - 1) - cnt];
        end
    endgenerate

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            mem <= 0;
        end
        else if (in_transfer) begin
            mem[cnt] <= i_row;
        end
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            cnt  <= 0;
            full <= 1'b0;
        end
        else if (in_transfer | out_transfer) begin
            if (cnt_last) begin
                cnt  <= 0;
                full <= ~full;
            end
            else begin
                cnt <= cnt + 1'b1;
            end
        end
    end
endmodule
