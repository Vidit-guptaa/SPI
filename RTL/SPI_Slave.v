`timescale 1ns/1ps

module SPI_Slave
#(
    parameter DATA_WIDTH = 8,
    parameter ADDR_WIDTH = 2
)
(
    // System interface
    input wire sys_clk,
    input wire reset,

    // SPI interface
    input wire SCLK,
    input wire MOSI,
    input wire CS_N,
    input wire [1:0] mode,

    output wire MISO,
    output wire MISO_oe,

    // Transmit interface
    input wire [DATA_WIDTH-1:0] tx_data,
    input wire tx_valid,
    output wire tx_ready,

    // Receive interface
    output wire [DATA_WIDTH-1:0] rx_data,
    output wire rx_valid,
    input wire rx_ready,

    // Status
    output wire tx_underrun,
    output wire rx_overrun
);

localparam BIT_COUNT_WIDTH = clog2(DATA_WIDTH);

//clog
function integer clog2;
    input integer value;
    integer temp;
    integer i;
    begin
        temp = value - 1;
        for (i = 0; temp > 0; i = i + 1)
            temp = temp >> 1;
        clog2 = i;
    end
endfunction

// Input synchronizers
reg sclk_sync1;
reg sclk_sync2;

reg mosi_sync1;
reg mosi_sync2;

reg cs_sync1;
reg cs_sync2;

// Previous synchronized SCLK
reg sclk_previous;

// Synchronized input signals
wire sclk_sync;
wire mosi_sync;
wire cs_sync;

assign sclk_sync = sclk_sync2;
assign mosi_sync = mosi_sync2;
assign cs_sync   = cs_sync2;

// Synchronize SPI inputs into sys_clk domain
always @(posedge sys_clk or posedge reset)
begin
    if (reset)
    begin
        sclk_sync1 <= 1'b0;
        sclk_sync2 <= 1'b0;

        mosi_sync1 <= 1'b0;
        mosi_sync2 <= 1'b0;

        cs_sync1 <= 1'b1;
        cs_sync2 <= 1'b1;
    end
    else
    begin
        sclk_sync1 <= SCLK;
        sclk_sync2 <= sclk_sync1;

        mosi_sync1 <= MOSI;
        mosi_sync2 <= mosi_sync1;

        cs_sync1 <= CS_N;
        cs_sync2 <= cs_sync1;
    end
end

// Detect SCLK edges
always @(posedge sys_clk or posedge reset)
begin
    if (reset)
        sclk_previous <= 1'b0;
    else
        sclk_previous <= sclk_sync;
end

wire sclk_rising;
wire sclk_falling;

assign sclk_rising  = sclk_sync && !sclk_previous;
assign sclk_falling = !sclk_sync && sclk_previous;

// SPI mode event detection
wire leading_edge;
wire trailing_edge;

assign leading_edge  = mode[1] ? sclk_falling : sclk_rising;
assign trailing_edge = mode[1] ? sclk_rising  : sclk_falling;

wire sample_event;
wire shift_event;

assign sample_event = mode[0] ? trailing_edge : leading_edge;
assign shift_event  = mode[0] ? leading_edge  : trailing_edge;

// TX serial datapath
reg tx_byte_from_stage;
reg [DATA_WIDTH-1:0] tx_shift_reg;
reg tx_miso_bit;
reg tx_byte_loaded;

// Output placeholders
assign MISO_oe = ~CS_N;
assign MISO = MISO_oe ? tx_miso_bit : 1'bz;

// TX FIFO
wire [DATA_WIDTH-1:0] tx_fifo_data;
wire tx_fifo_empty;
wire tx_fifo_full;
wire tx_fifo_wr_en;
reg  tx_fifo_rd_en;

// TX staging register
reg [DATA_WIDTH-1:0] tx_stage_reg;
reg tx_stage_valid;

// TX prefetch controller
localparam TX_IDLE    = 2'd0;
localparam TX_READ    = 2'd1;
localparam TX_CAPTURE = 2'd2;

reg [1:0] tx_state;

// Set by the serial controller when it consumes
// the staged byte
reg tx_stage_consume;

// TX status
reg tx_underrun_reg;

// RX output interface
reg [DATA_WIDTH-1:0] rx_data_reg;
reg rx_valid_reg;

// RX status
reg rx_overrun_reg;

assign rx_data    = rx_data_reg;
assign rx_valid   = rx_valid_reg;

assign tx_underrun = tx_underrun_reg;
assign rx_overrun = rx_overrun_reg;

// RX serial datapath
reg [DATA_WIDTH-1:0] rx_shift_reg;
reg [BIT_COUNT_WIDTH-1:0] rx_bit_count;

reg [DATA_WIDTH-1:0] rx_complete_data;
reg rx_complete_valid;

wire [DATA_WIDTH-1:0] rx_fifo_data;
wire rx_fifo_empty;
wire rx_fifo_full;
wire rx_fifo_wr_en;
reg  rx_fifo_rd_en;
wire [DATA_WIDTH-1:0] rx_fifo_wr_data;

assign rx_fifo_wr_data = rx_complete_data;
assign rx_fifo_wr_en = rx_complete_valid && !rx_fifo_full;

// RX FIFO read controller
localparam RX_IDLE    = 2'd0;
localparam RX_READ    = 2'd1;
localparam RX_CAPTURE = 2'd2;

reg [1:0] rx_state;

// Receive MOSI data
always @(posedge sys_clk or posedge reset)
begin
    if (reset)
    begin
        rx_shift_reg      <= {DATA_WIDTH{1'b0}};
        rx_bit_count      <= 3'd0;
        rx_complete_data  <= {DATA_WIDTH{1'b0}};
        rx_complete_valid <= 1'b0;
        rx_overrun_reg    <= 1'b0;
    end
    else
    begin

        if (rx_complete_valid && rx_fifo_full)
            rx_overrun_reg <= 1'b1;

        // Default: clear the completion pulse
        rx_complete_valid <= 1'b0;

        // End of SPI transaction
        if (cs_sync)
        begin
            rx_shift_reg <= {DATA_WIDTH{1'b0}};
            rx_bit_count <= 3'd0;
        end

        // Sample MOSI
        else if (sample_event)
        begin
            rx_shift_reg <= {rx_shift_reg[DATA_WIDTH-2:0], mosi_sync};

            if (rx_bit_count == DATA_WIDTH - 1)
            begin
                rx_complete_data <= {rx_shift_reg[DATA_WIDTH-2:0], mosi_sync};
                rx_complete_valid <= 1'b1;
                rx_bit_count      <= 3'd0;
            end
            else
            begin
                rx_bit_count <= rx_bit_count + 1'b1;
            end
        end
    end
end

Async_FIFO #(
    .DATA_WIDTH(DATA_WIDTH),
    .ADDR_WIDTH(ADDR_WIDTH)
)
RX_FIFO (
    .reset(reset),

    .wr_clk(sys_clk),
    .wr_en(rx_fifo_wr_en),
    .wr_data(rx_fifo_wr_data),
    .full(rx_fifo_full),

    .rd_clk(sys_clk),
    .rd_en(rx_fifo_rd_en),
    .rd_data(rx_fifo_data),
    .empty(rx_fifo_empty)
);

assign tx_ready = !tx_fifo_full;
assign tx_fifo_wr_en = tx_valid && tx_ready;

Async_FIFO #(
    .DATA_WIDTH(DATA_WIDTH),
    .ADDR_WIDTH(ADDR_WIDTH)
)
TX_FIFO (
    .reset(reset),

    .wr_clk(sys_clk),
    .wr_en(tx_fifo_wr_en),
    .wr_data(tx_data),
    .full(tx_fifo_full),

    .rd_clk(sys_clk),
    .rd_en(tx_fifo_rd_en),
    .rd_data(tx_fifo_data),
    .empty(tx_fifo_empty)
);

//Prefetch RX
always @(posedge sys_clk or posedge reset)
begin
    if (reset)
    begin
        rx_state     <= RX_IDLE;
        rx_fifo_rd_en <= 1'b0;
        rx_data_reg  <= {DATA_WIDTH{1'b0}};
        rx_valid_reg <= 1'b0;
    end
    else
    begin
        rx_fifo_rd_en <= 1'b0;

        case (rx_state)

            RX_IDLE:
            begin
                if (rx_valid_reg && rx_ready)
                    rx_valid_reg <= 1'b0;

                if ((!rx_valid_reg || rx_ready) && !rx_fifo_empty)
                begin
                    rx_fifo_rd_en <= 1'b1;
                    rx_state <= RX_READ;
                end
            end

            RX_READ:
            begin
                rx_state <= RX_CAPTURE;
            end

            RX_CAPTURE:
            begin
                rx_data_reg  <= rx_fifo_data;
                rx_valid_reg <= 1'b1;
                rx_state     <= RX_IDLE;
            end

            default:
            begin
                rx_state <= RX_IDLE;
            end

        endcase
    end
end

//Prefecth TX
always @(posedge sys_clk or posedge reset)
begin
    if (reset)
    begin
        tx_state       <= TX_IDLE;
        tx_fifo_rd_en  <= 1'b0;
        tx_stage_reg   <= {DATA_WIDTH{1'b0}};
        tx_stage_valid <= 1'b0;
    end
    else
    begin
        tx_fifo_rd_en <= 1'b0;

        // A consumed byte frees the staging register.
        if (tx_stage_consume)
        begin
            tx_stage_valid <= 1'b0;
        end
        else
        begin
            case (tx_state)

                TX_IDLE:
                begin
                    if (!tx_fifo_empty && !tx_stage_valid)
                    begin
                        tx_fifo_rd_en <= 1'b1;
                        tx_state <= TX_READ;
                    end
                end

                TX_READ:
                begin
                    tx_state <= TX_CAPTURE;
                end

                TX_CAPTURE:
                begin
                    tx_stage_reg   <= tx_fifo_data;
                    tx_stage_valid <= 1'b1;
                    tx_state       <= TX_IDLE;
                end

                default:
                begin
                    tx_state <= TX_IDLE;
                end

            endcase
        end
    end
end

// TX serial controller
always @(posedge sys_clk or posedge reset)
begin
    if (reset)
    begin
        tx_byte_from_stage <= 1'b0;
        tx_shift_reg     <= {DATA_WIDTH{1'b0}};
        tx_miso_bit      <= 1'b0;
        tx_byte_loaded   <= 1'b0;
        tx_stage_consume <= 1'b0;
        tx_underrun_reg  <= 1'b0;
    end
    else
    begin
        tx_stage_consume <= 1'b0;

        if (cs_sync)
        begin
            tx_shift_reg   <= {DATA_WIDTH{1'b0}};
            tx_miso_bit    <= 1'b0;
            tx_byte_loaded <= 1'b0;
            tx_byte_from_stage <= 1'b0;
        end
        else
        begin
            
            // CPHA = 0:
            // Preload the first bit before the first
            // sampling edge.
            if (!mode[0] && !tx_byte_loaded) 
            begin
                if (tx_stage_valid)
                begin
                    tx_byte_from_stage <= 1'b1;
                    tx_miso_bit        <= tx_stage_reg[DATA_WIDTH-1];
                    tx_shift_reg       <= {tx_stage_reg[DATA_WIDTH-2:0], 1'b0};
                    tx_byte_loaded     <= 1'b1;
                end
                else
                begin
                    tx_byte_from_stage <= 1'b0;
                    tx_miso_bit        <= 1'b0;
                    tx_shift_reg       <= {DATA_WIDTH{1'b0}};
                    tx_byte_loaded     <= 1'b1;
                    tx_underrun_reg <= 1'b1;
                end
             end 
            // Shift event
            if (shift_event)
            begin

                // CPHA = 1:
                // First shift event loads the first bit.
                if (mode[0])
                begin
                    if (!tx_byte_loaded)
                    begin
                        if (tx_stage_valid)
                        begin
                            tx_byte_from_stage <= 1'b1;
                            tx_miso_bit    <= tx_stage_reg[DATA_WIDTH-1];
                            tx_shift_reg   <= {tx_stage_reg[DATA_WIDTH-2:0], 1'b0};
                            tx_byte_loaded <= 1'b1;
                        end
                        else
                        begin
                            tx_byte_from_stage <= 1'b0;
                            tx_miso_bit     <= 1'b0;
                            tx_shift_reg    <= {DATA_WIDTH{1'b0}};
                            tx_byte_loaded  <= 1'b1;
                            tx_underrun_reg <= 1'b1;
                        end
                    end
                    else
                    begin
                        tx_miso_bit  <= tx_shift_reg[DATA_WIDTH-1];
                        tx_shift_reg <= {tx_shift_reg[DATA_WIDTH-2:0], 1'b0};
                    end
                end

                // CPHA = 0:
                // Load the next byte at the byte boundary.
                else if (rx_bit_count == 3'd0) 
                begin
                   if (tx_stage_valid)
                   begin
                        tx_byte_from_stage <= 1'b1;
                        tx_miso_bit        <= tx_stage_reg[DATA_WIDTH-1];
                        tx_shift_reg       <= {tx_stage_reg[DATA_WIDTH-2:0], 1'b0};
                        tx_byte_loaded     <= 1'b1;
                   end
                   else
                   begin
                       tx_byte_from_stage <= 1'b0;
                       tx_miso_bit        <= 1'b0;
                       tx_shift_reg       <= {DATA_WIDTH{1'b0}};
                       tx_byte_loaded     <= 1'b1;
                       if (!CS_N)
                           tx_underrun_reg <= 1'b1;
                   end
                end
                else
                begin
                    tx_miso_bit  <= tx_shift_reg[DATA_WIDTH-1];
                    tx_shift_reg <= {tx_shift_reg[DATA_WIDTH-2:0], 1'b0};
                end
            end

            // A complete received byte means that the
            // corresponding transmitted byte is complete.
            if (sample_event && (rx_bit_count == DATA_WIDTH - 1))
            begin
                    if (tx_byte_from_stage)
                       tx_stage_consume <= 1'b1;
                    tx_byte_from_stage <= 1'b0;

                    if (mode[0])
                       tx_byte_loaded <= 1'b0;
            end
            // CPHA=0: detect a missing first byte at its
            // first sampling edge.
            if (!mode[0] && sample_event &&
                (rx_bit_count == 3'd0) && !tx_byte_loaded)
            begin
                tx_miso_bit     <= 1'b0;
                tx_byte_loaded  <= 1'b1;
                tx_underrun_reg <= 1'b1;
            end

        end
    end
end

endmodule
