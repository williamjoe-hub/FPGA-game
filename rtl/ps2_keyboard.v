`timescale 1ns/1ps
module ps2_keyboard #(
    parameter integer INTERBIT_CYCLES = 200_000,
    parameter integer PREFIX_CYCLES = 2_000_000
) (
    input wire clk, reset,
    input wire ps2_clk, ps2_data,
    output wire [3:0] wasd, arrows,
    output wire [3:0] aim,
    output reg [2:0] choice_press,
    output wire fire, escape,
    output reg fire_press, enter_press, weapon_press, pause_press, keys_cleared
);
    // The board's USB host translates HID keys into PS/2 Set 2 scan codes.
    // Synchronize both inputs to the game clock and filter short clock glitches.
    (* ASYNC_REG = "TRUE" *) reg [1:0] clock_sync = 2'b11;
    (* ASYNC_REG = "TRUE" *) reg [1:0] data_sync = 2'b11;
    reg [7:0] clock_history;
    reg filtered_clock;
    wire falling = filtered_clock && clock_history == 8'h00;

    reg [3:0] bit_index;
    reg [7:0] scan_code;
    reg odd_parity_bit;
    reg [$clog2(INTERBIT_CYCLES+1)-1:0] receive_timeout;
    reg [$clog2(PREFIX_CYCLES+1)-1:0] prefix_timeout;
    reg extended_code, release_code;
    reg [19:0] keys;
    reg [4:0] key_index;

    // Keep aliases independent so releasing one does not release the other.
    assign wasd = keys[3:0];
    assign arrows = keys[7:4];
    assign aim = keys[14:11];
    assign fire = keys[8];
    assign escape = keys[10];

    always @* begin
        case ({extended_code,scan_code})
            9'h023: key_index = 0; // D
            9'h01c: key_index = 1; // A
            9'h01b: key_index = 2; // S
            9'h01d: key_index = 3; // W
            9'h174: key_index = 4; // Right
            9'h16b: key_index = 5; // Left
            9'h172: key_index = 6; // Down
            9'h175: key_index = 7; // Up
            9'h029: key_index = 8; // Space
            9'h05a, 9'h15a: key_index = 9; // Enter
            9'h076: key_index = 10; // Escape
            9'h04b: key_index = 11; // L
            9'h03b: key_index = 12; // J
            9'h042: key_index = 13; // K
            9'h043: key_index = 14; // I
            9'h016: key_index = 15; // 1
            9'h01e: key_index = 16; // 2
            9'h026: key_index = 17; // 3
            9'h00d: key_index = 18; // Tab
            9'h04d: key_index = 19; // P
            default: key_index = 31;
        endcase
    end

    always @(posedge clk) begin
        clock_sync <= {clock_sync[0],ps2_clk};
        data_sync <= {data_sync[0],ps2_data};
        fire_press <= 0;
        enter_press <= 0;
        weapon_press <= 0;
        pause_press <= 0;
        choice_press <= 0;
        keys_cleared <= 0;

        if (reset) begin
            clock_history <= 8'hff;
            filtered_clock <= 1;
            bit_index <= 0;
            scan_code <= 0;
            odd_parity_bit <= 0;
            receive_timeout <= 0;
            prefix_timeout <= 0;
            extended_code <= 0;
            release_code <= 0;
            keys <= 0;
            keys_cleared <= 1;
        end else begin
            clock_history <= {clock_history[6:0],clock_sync[1]};
            if (clock_history == 8'hff) filtered_clock <= 1;
            if (falling) filtered_clock <= 0;

            if (prefix_timeout != 0) begin
                prefix_timeout <= prefix_timeout-1'b1;
                if (prefix_timeout == 1) begin
                    extended_code <= 0;
                    release_code <= 0;
                    keys <= 0;
                    keys_cleared <= 1;
                end
            end

            if (falling) begin
                receive_timeout <= INTERBIT_CYCLES;
                if (bit_index == 0) begin
                    if (!data_sync[1]) bit_index <= 1;
                end else if (bit_index <= 8) begin
                    scan_code <= {data_sync[1],scan_code[7:1]};
                    bit_index <= bit_index+1'b1;
                end else if (bit_index == 9) begin
                    odd_parity_bit <= data_sync[1];
                    bit_index <= 10;
                end else begin
                    bit_index <= 0;
                    if (!data_sync[1] || !(^{scan_code,odd_parity_bit})) begin
                        // A corrupt break frame must not leave a key held.
                        extended_code <= 0;
                        release_code <= 0;
                        prefix_timeout <= 0;
                        keys <= 0;
                        keys_cleared <= 1;
                    end else if (scan_code == 8'he0) begin
                        extended_code <= 1;
                        prefix_timeout <= PREFIX_CYCLES;
                    end else if (scan_code == 8'hf0) begin
                        release_code <= 1;
                        prefix_timeout <= PREFIX_CYCLES;
                    end else begin
                        extended_code <= 0;
                        release_code <= 0;
                        prefix_timeout <= 0;
                        if (scan_code == 8'haa) begin
                            keys <= 0; // A newly attached keyboard completed its self-test.
                            keys_cleared <= 1;
                        end else if (key_index <= 19) begin
                            keys[key_index] <= !release_code;
                            if (!release_code && !keys[key_index])
                                case (key_index)
                                    8: fire_press <= 1;
                                    9: enter_press <= 1;
                                    15: choice_press <= 3'b001;
                                    16: choice_press <= 3'b010;
                                    17: choice_press <= 3'b100;
                                    18: weapon_press <= 1;
                                    19: pause_press <= 1;
                                    default: choice_press <= 0;
                                endcase
                        end
                    end
                end
            end else if (bit_index != 0) begin
                receive_timeout <= receive_timeout-1'b1;
                if (receive_timeout == 1) begin
                    bit_index <= 0;
                    extended_code <= 0;
                    release_code <= 0;
                    prefix_timeout <= 0;
                    keys <= 0;
                    keys_cleared <= 1;
                end
            end
        end
    end
endmodule
