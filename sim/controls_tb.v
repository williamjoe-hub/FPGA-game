`timescale 1ns/1ps
// Measure real frame positions, including input changes on odd frame counts.
module controls_tb;
    reg clk=0,reset=1,tick=0,fire=0,weapon=0;
    reg [3:0] buttons=0;
    reg [2:0] choice=0;
    wire [2:0] mode,pose;
    wire [9:0] px,py;
    always #5 clk=~clk;
    riot_core dut(.clk(clk),.reset(reset),.return_to_lobby(1'b0),.frame_tick(tick),
        .buttons(buttons),.aim(4'd0),.choice(choice),.fire(fire),.pause_press(1'b0),.confirm_press(1'b0),
        .spread(1'b0),.weapon_select(weapon),.mode(mode),.player_pose(pose),
        .player_x(px),.player_y(py));

    task frame;
        integer cycles;
        begin
            tick=1; @(negedge clk); tick=0; cycles=0;
            while (dut.step!==0 && cycles<384) begin
                @(negedge clk); cycles=cycles+1;
            end
            if (cycles>=384 || mode!==1) $fatal(1,"Update did not return to play");
        end
    endtask
    task start(input integer speed, input shotgun);
        begin
            reset=1; fire=0; buttons=0;
            repeat(3) @(negedge clk); reset=0;
            weapon=shotgun; fire=1; frame(); fire=0; weapon=0;
            dut.spawn_wait=250; dut.quick=speed;
        end
    endtask

    integer q,delay,p,straight,diagonal,difference;
    integer h,spread,extended,slot,max_range,target;
    initial begin
        for (q=0;q<3;q=q+1) begin
            start(q,0);
            buttons=1; repeat(64) frame(); straight=px-320;
            buttons=0; frame();
            if (pose!==0 || px!=320+straight) $fatal(1,"Release lag");
            start(q,0);
            buttons=5; repeat(64) frame(); diagonal=px-320;
            if (diagonal!==py-224) $fatal(1,"Asymmetric diagonal");
            difference=straight*straight-2*diagonal*diagonal;
            if (straight!=96+q*12 || (difference>0 ? difference : -difference)*40>straight*straight)
                $fatal(1,"Straight/diagonal speed mismatch at %d",q);
            for (delay=1;delay<=15;delay=delay+2) begin
                start(q,0);
                for (p=0;p<6;p=p+1) begin
                    buttons=1; repeat(delay) frame();
                    buttons=2; repeat(delay) frame();
                    if (px!==320 || py!==224) $fatal(1,"Drift at speed %d, hold %d",q,delay);
                end
            end
        end

        // An outward key at the map boundary should not slow the free axis.
        start(0,0); dut.player_x=16; buttons=10;
        repeat(8) frame();
        if (px!==16 || py!==212) $fatal(1,"Map edge snag");
        // A stationary enemy should allow the last free pixel and a lateral slide.
        start(0,0);
        dut.mobs_active=1; dut.mobs_ranged=1; dut.enemy_cooldown[0]=200;
        dut.enemy_x[0]=341; dut.enemy_y[0]=224; dut.enemy_hp[0]=4;
        dut.fraction_r=8; buttons=1; frame();
        if (px!==321) $fatal(1,"Skipped last safe pixel");
        buttons=9; repeat(8) frame();
        if (px!==321 || py!==216) $fatal(1,"Failed to slide beside an enemy");
        buttons=2; frame();
        if (px>=321 || py!==216) $fatal(1,"Failed immediate escape");

        // Continuous firing should never truncate the range at any fire rate.
        for (h=0;h<4;h=h+1)
            for (spread=0;spread<2;spread=spread+1)
                for (extended=0;extended<2;extended=extended+1) begin
                    start(0,0); dut.player_x=100; dut.triple=spread;
                    dut.haste=h; dut.long_range=extended; fire=1; max_range=0;
                    repeat(90) begin
                        frame();
                        for (slot=0;slot<12;slot=slot+1)
                            if (dut.shots_active[slot] && dut.shot_x[slot]-100>max_range)
                                max_range=dut.shot_x[slot]-100;
                    end
                    target=spread ? (extended ? 370 : 181) : (extended ? 377 : 258);
                    if (max_range!=target) $fatal(1,"Range %0d expected %0d",max_range,target);
                end

        start(0,0); dut.mode=4; dut.offer_left=0; choice=1; frame(); choice=0;
        fire=1; repeat(10) frame();
        if (dut.shot_damage[0]!==2 || dut.shot_damage[1]!==1)
            $fatal(1,"Damage I should immediately boost alternate singles");
        start(0,1); dut.power=3; dut.triple=1; fire=1; frame();
        for (slot=0;slot<7;slot=slot+1)
            if (dut.shot_damage[slot] !== (slot==2 ? 3 : 1))
                $fatal(1,"Volley multiplied the bonus");
        $display("PASS turn symmetry, stop, edge, slide, range at every fire rate and volley scaling");
        $finish;
    end
endmodule
