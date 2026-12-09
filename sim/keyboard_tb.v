`timescale 1ns/1ps
module keyboard_tb;
    reg clk=0, reset_n=0, ps2_clk=1, ps2_data=1;
    reg pulse_frame=0, board_left=0, board_fire=0;
    always #5 clk=~clk;
    nexys_riot dut (
        .CLK100MHZ(clk),.CPU_RESETN(reset_n),.PS2_CLK(ps2_clk),.PS2_DATA(ps2_data),
        .BTNU(1'b0),.BTND(1'b0),.BTNL(board_left),.BTNR(1'b0),
        .BTNC(board_fire),.SW(2'b00)
    );
    defparam dut.keyboard.INTERBIT_CYCLES = 350;
    defparam dut.keyboard.PREFIX_CYCLES = 3000;

    task send_bit(input value);
        begin
            ps2_data=value;
            #160; ps2_clk=0;
            #160; ps2_clk=1;
            #160;
        end
    endtask

    task send_byte(input [7:0] code, input corrupt);
        integer b;
        begin
            send_bit(0);
            for(b=0;b<8;b=b+1) send_bit(code[b]);
            send_bit((~^code)^corrupt);
            send_bit(1);
            #200;
        end
    endtask

    task release_key(input [7:0] code, input extended);
        begin
            if (extended) send_byte(8'he0,0);
            send_byte(8'hf0,0);
            send_byte(code,0);
        end
    endtask

    task next_frame;
        begin
            @(negedge clk); pulse_frame=1;
            @(negedge clk); pulse_frame=0;
            repeat(192) @(negedge clk);
        end
    endtask

    function integer live_shots;
        input [11:0] mask;
        integer i;
        begin
            live_shots=0;
            for(i=0;i<12;i=i+1) live_shots=live_shots+mask[i];
        end
    endfunction

    initial begin
        // Drive the frame boundary directly while sending complete serial frames.
        force dut.frame_tick=pulse_frame;
        #500; reset_n=1;
        #200;
        if (dut.mode!==0 || dut.controls!==0) $fatal(1,"Initial keyboard state");

        send_byte(8'h5a,0);
        release_key(8'h5a,0);
        next_frame();
        if (dut.mode!==1) $fatal(1,"Short Enter press was lost between frames");
        next_frame();
        if (dut.shots_active!==0) $fatal(1,"Enter should start without shooting");

        send_byte(8'h1d,0); // W
        send_byte(8'he0,0); send_byte(8'h75,0); // Up
        send_byte(8'h23,0); // D
        next_frame();
        if (dut.player_x!==321 || dut.player_y!==223) $fatal(1,"Diagonal keyboard movement");
        if (dut.facing!==6) $fatal(1,"Diagonal heading");
        send_byte(8'h3b,0); // J
        next_frame();
        if (dut.facing!==1 || dut.player_x!==322 || dut.player_y!==222)
            $fatal(1,"Keyboard aim did not remain independent of movement");
        release_key(8'h3b,0);
        release_key(8'h1d,0);
        if (dut.keyboard_direction!==4'b1001) $fatal(1,"Released W while Up remained held");
        release_key(8'h75,1);
        if (dut.keyboard_direction!==4'b0001) $fatal(1,"Extended key release");
        release_key(8'h23,0);
        send_byte(8'h75,0);
        if (dut.keyboard_direction!==0) $fatal(1,"Plain keypad scan code should not latch Up");

        send_byte(8'h29,0);
        next_frame();
        if (live_shots(dut.shots_active)!=1) $fatal(1,"Space did not fire");
        send_byte(8'h29,0); // Keyboard typematic repeat keeps the same held state.
        repeat (9) next_frame();
        if (live_shots(dut.shots_active)!=2) $fatal(1,"Held Space did not keep firing");
        release_key(8'h29,0);
        repeat (10) next_frame();
        if (live_shots(dut.shots_active)!=2) $fatal(1,"A released Space kept firing");
        send_byte(8'h29,0);
        release_key(8'h29,0);
        next_frame();
        if (live_shots(dut.shots_active)!=3) $fatal(1,"Short Space press was lost between frames");

        send_byte(8'h1c,1);
        if (dut.keyboard_direction!==0) $fatal(1,"Rejected parity error");
        send_byte(8'h1c,0); // A
        send_byte(8'hf0,0);
        #31000; // Broken release prefix must expire.
        if (dut.keyboard_direction!==0) $fatal(1,"Stale break prefix left a direction held");
        send_byte(8'h1b,0);
        send_bit(0); send_bit(0); // Truncated frame
        #3600;
        if (dut.keyboard_direction!==0) $fatal(1,"Truncated frame left a direction held");
        send_byte(8'h1b,0);
        if (dut.keyboard_direction!==4'b0100) $fatal(1,"Did not recover after a truncated frame");
        send_byte(8'haa,0);
        if (dut.keyboard_direction!==0) $fatal(1,"Keyboard reconnect should clear held keys");

        send_byte(8'h76,0);
        if (dut.mode!==0 || dut.hearts!==5) $fatal(1,"Escape did not reset to title");
        release_key(8'h76,0);
        send_byte(8'h29,0);
        release_key(8'h29,0);
        next_frame();
        if (dut.mode!==1) $fatal(1,"Space did not start after Escape");

        board_left=1;
        repeat(5) next_frame();
        if (dut.player_x>=320) $fatal(1,"Board direction stopped working");
        board_left=0;
        board_fire=1;
        repeat(5) next_frame();
        if (live_shots(dut.shots_active)==0) $fatal(1,"Board fire stopped working");
        dut.game.mode=4; dut.game.offer_center=1;
        send_byte(8'h1e,0);
        release_key(8'h1e,0);
        next_frame();
        if (dut.mode!==1 || dut.game.haste!==1 || dut.level!==2)
            $fatal(1,"Short number key did not select the upgrade");
        board_fire=0;
        send_byte(8'h76,0); release_key(8'h76,0);
        repeat (5) next_frame();
        send_byte(8'h1e,0); release_key(8'h1e,0);
        next_frame();
        if (dut.mode!==0 || !dut.second_stage) $fatal(1,"Short number key did not select the Hangar");
        board_left=1;
        repeat (5) next_frame();
        if (dut.second_stage) $fatal(1,"Board left did not select the Street");
        send_byte(8'h0d,0); release_key(8'h0d,0);
        next_frame();
        if (!dut.shotgun_selected || dut.mode!==0) $fatal(1,"Short Tab press did not select the shotgun");
        send_byte(8'h5a,0); release_key(8'h5a,0);
        next_frame();
        send_byte(8'h0d,0); release_key(8'h0d,0);
        next_frame();
        if (!dut.shotgun_selected || dut.mode!==1) $fatal(1,"Tab switched weapons in battle");
        $display("PASS PS/2 keyboard integration, aliases, multi-key movement, make/break, hold fire, restart, timeout recovery, and board controls");
        $finish;
    end
endmodule
