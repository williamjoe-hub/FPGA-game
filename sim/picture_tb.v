`timescale 1ns/1ps
module picture_tb;
    reg clk=0,frame_tick=0,visible=1,hs=0,vs=0;
    wire out_hs,out_vs;
    reg [2:0] right=2, left=0, middle=3;
    reg [3:0] tens=2, ones=7;
    reg [3:0] level=2, xp=2, goal=5;
    reg [2:0] hearts=4;
    reg boss=1,warning=1;
    reg [8:0] x=0,y=0;
    reg [2:0] mode=0;
    reg second_stage=0;
    reg shotgun_selected=0;
    reg [2:0] pose=0, facing=4;
    reg boss_entering=0,boss_landing=0;
    reg [4:0] boss_drop=0;
    reg [5:0] boss_health=36;
    reg [9:0] player_x=320,player_y=224;
    wire [11:0] rgb;
    always #5 clk=~clk;
    riot_display display(
        .clk(clk),.frame_tick(frame_tick),.screen_x(x),.screen_y(y),.visible(visible),.hs(hs),.vs(vs),.out_hs(out_hs),.out_vs(out_vs),
        .mode(mode),.second_stage(second_stage),.shotgun_selected(shotgun_selected),.facing(facing),
        .player_x(player_x),.player_y(player_y),.player_pose(pose),
        .hearts(hearts),.seconds_tens(tens),.seconds_ones(ones),
        .score_tens(4'd0),.score_ones(4'd8),.player_flash(1'b0),.muzzle(1'b1),
        .boss_active(boss && (mode==1 || mode==5)),.boss_warning(boss && warning && !boss_entering),.boss_health(boss_health),
        .boss_entering(boss_entering),.boss_landing(boss_landing),.boss_drop(boss_drop),
        .mobs_active({boss,4'b0111}),.mobs_fast(5'b00010),.mobs_flash(5'd0),
        .mobs_ranged(5'b00100),.mobs_warning(5'b00110),
        .mobs_x({10'd417,10'd0,10'd410,10'd239,10'd197}),.mobs_y({10'd225,10'd0,10'd154,10'd277,10'd194}),
        .mobs_pose({3'd5,3'd0,3'd5,pose,3'd3}),.mobs_left(5'b10101),
        .spawn_preview(mode==1),.spawn_x(10'd350),.spawn_y(10'd337),
        .shots_active(12'h003),.shots_x({100'd0,10'd378,10'd363}),.shots_y({100'd0,10'd221,10'd221}),
        .bolts_active(7'b0001011),.bolts_x({30'd0,10'd407,10'd0,10'd392,10'd392}),
        .bolts_y({30'd0,10'd175,10'd0,10'd234,10'd244}),
        .offer_left(left),.offer_center(middle),.offer_right(right),
        .level(level),.experience(xp),.experience_goal(goal),
        .rgb(rgb)
    );
    localparam LATENCY=8;
    integer f, p;
    task advance(input integer frames);
        begin
            repeat(2) @(negedge clk);
            repeat(frames) begin
                frame_tick=1; @(negedge clk); frame_tick=0; @(negedge clk);
            end
        end
    endtask
    task check_pixel(input integer col, row, input [11:0] expected);
        begin
            @(negedge clk); x=col; y=row;
            repeat(LATENCY) @(negedge clk);
            if (rgb!==expected) $fatal(1,"Pixel %0d,%0d was %h expected %h",col,row,rgb,expected);
        end
    endtask
    task capture(input [511:0] path);
        begin
            if (!$test$plusargs("quick")) begin
                f=$fopen(path,"wb");
                if (f==0) $fatal(1,"Could not open simulated frame file");
                $fwrite(f,"P6\n400 300\n255\n");
                // Present a new logical pixel every clock, flushing the pipeline at EOF.
                @(negedge clk);
                for(p=0;p<400*300+LATENCY-1;p=p+1) begin
                    x=p%400; y=p/400;
                    @(negedge clk);
                    if (p>=LATENCY-1) begin
                        if ((^rgb)===1'bx) $fatal(1,"Unknown RGB at output %0d",p-LATENCY+1);
                        $fwrite(f,"%c%c%c",{rgb[11:8],rgb[11:8]},{rgb[7:4],rgb[7:4]},{rgb[3:0],rgb[3:0]});
                    end
                end
                $fclose(f);
            end
        end
    endtask
    initial begin
        advance(2);
        // Mirrored edges must leave identical 28 pixel side margins.
        check_pixel(28,112,12'h6fd);
        check_pixel(189,112,12'h6fd);
        check_pixel(210,112,12'h59a);
        check_pixel(371,112,12'h59a);
        check_pixel(40,76,12'h6fd);
        check_pixel(222,76,12'h59a);
        check_pixel(159,205,12'h6fd);
        capture("../build/sim/title.ppm");
        second_stage=1;
        shotgun_selected=1;
        check_pixel(40,76,12'h59a);
        check_pixel(222,76,12'hfd7);
        check_pixel(159,205,12'h59a);
        check_pixel(296,205,12'hfd7);
        capture("../build/sim/lobby-hangar.ppm");
        mode=1; boss=0;
        advance(4);
        check_pixel(140,47,12'h6fd);
        check_pixel(246,21,12'h7ef); // lower half of SG12, outside the card atlas
        capture("../build/sim/intro.ppm");
        advance(90);
        boss=1;
        check_pixel(200,100,12'h324);
        capture("../build/sim/hangar.ppm");
        second_stage=0; shotgun_selected=0;
        pose=1;
        check_pixel(230,281,12'hfb6);
        check_pixel(363,273,12'h8fc);
        check_pixel(368,268,12'hd9f);
        check_pixel(355,271,12'hf89);
        check_pixel(369,273,12'hf74);
        check_pixel(364,280,12'hfb6);
        check_pixel(289,39,12'hfd7);
        boss_health=18;
        check_pixel(199,39,12'hfd7);
        check_pixel(200,39,12'h555);
        check_pixel(132,24,12'h6fd);
        check_pixel(133,24,12'h246);
        check_pixel(12,11,12'hf65);
        check_pixel(84,11,12'h367);
        boss_health=36;
        boss_entering=1; boss_drop=24;
        check_pixel(140,47,12'hf76);
        check_pixel(140,48,12'h012);
        capture("../build/sim/boss.ppm");
        boss_landing=1; boss_drop=0;
        check_pixel(318,180,12'hba6);
        boss_entering=0; boss_landing=0; advance(62);
        check_pixel(102,39,12'hf65);
        capture("../build/sim/battle.ppm");
        boss_health=18; warning=0;
        check_pixel(96,39,12'hf9b);
        check_pixel(304,39,12'hf9b);
        check_pixel(199,39,12'hf49);
        check_pixel(200,39,12'h555);
        capture("../build/sim/phase.ppm");
        mode=5; advance(16);
        check_pixel(200,128,12'h6fd);
        check_pixel(175,144,12'h6fd);
        check_pixel(200,158,12'h246);
        check_pixel(199,39,12'hf49);
        if (display.shade!==2) $fatal(1,"Missing pause dim");
        capture("../build/sim/pause.ppm");
        mode=1; advance(2);
        if (display.ui.show_intro || display.shade!==0) $fatal(1,"Resume replayed the intro");
        boss_health=36; warning=1;
        pose=3;
        capture("../build/sim/stride.ppm");
        player_x=619; player_y=430;
        check_pixel(399,295,12'h489);
        check_pixel(61,285,12'h8fc);
        capture("../build/sim/edge.ppm");
        player_x=320; player_y=224;
        facing=5; advance(1); facing=3; advance(1);
        if (!display.player_left) $fatal(1,"Left-facing sprite flipped on vertical turn");
        facing=4; advance(1); facing=2; advance(1);
        if (display.player_left) $fatal(1,"Right-facing sprite flipped on vertical turn");
        facing=4;
        mode=2; advance(3);
        if (display.shade!==0) $fatal(1,"The last playfield must remain briefly visible");
        advance(5);
        if (display.shade!==1) $fatal(1,"Result fade step missing");
        advance(4);
        check_pixel(200,60,12'hfd7); // first frame of slide
        advance(13);
        check_pixel(200,48,12'hfd7);
        // Center stroke of the third retry character, with clear space above.
        check_pixel(312,228,12'hfd7);
        check_pixel(312,235,12'h012);
        capture("../build/sim/clear.ppm");
        mode=3; hearts=0; advance(25);
        check_pixel(200,48,12'hf97);
        // Center stroke of the third retry character, with clear space above.
        check_pixel(312,228,12'hf97);
        check_pixel(312,235,12'h012);
        capture("../build/sim/down.ppm");
        hearts=2; tens=0; ones=0;
        // Center stroke of the third retry character, with clear space above.
        check_pixel(312,228,12'hf97);
        check_pixel(312,235,12'h012);
        capture("../build/sim/timeout.ppm");
        mode=4; tens=2; ones=7; hearts=4;
        advance(18);
        check_pixel(88,112,12'hf97);
        check_pixel(200,112,12'h6fd);
        check_pixel(312,112,12'hfd7);
        capture("../build/sim/upgrade.ppm");
        shotgun_selected=1; left=5; middle=1;
        capture("../build/sim/pellets.ppm");
        right=7;
        check_pixel(144,112,12'hdcf);
        check_pixel(256,112,12'h7ef);
        check_pixel(281,112,12'h7ef);
        check_pixel(303,145,12'h7ef);
        check_pixel(312,112,12'h012);
        capture("../build/sim/two.ppm");
        right=4; hearts=2;
        check_pixel(312,112,12'hf76);
        capture("../build/sim/heal.ppm");
        mode=1; boss=0; level=7; goal=9; xp=0;
        advance(3);
        if (display.ui.show_intro) $fatal(1,"Objective repeated after upgrade");
        check_pixel(161,24,12'h6fd);
        tens=1; ones=0;
        check_pixel(190,4,12'hf76);
        // A single dark sync pulse must follow its matching logical pixel.
        @(negedge clk); x=190; y=4; hs=1; vs=1; visible=0;
        @(negedge clk); hs=0; vs=0; visible=1;
        repeat(LATENCY-2) @(negedge clk);
        if (out_hs || out_vs || rgb!==12'hf76) $fatal(1,"Sync advanced early");
        @(negedge clk);
        if (!out_hs || !out_vs || rgb!==0) $fatal(1,"Blanking pulse");
        @(negedge clk);
        if (out_hs || out_vs || rgb!==12'hf76) $fatal(1,"Sync release misaligned");
        visible=0; hs=1;
        check_pixel(144,112,12'h000);
        if (!out_hs || out_vs) $fatal(1,"VGA blanking or sync misaligned");
        $display("PASS lobby, HUD, radar, camera, boss, upgrades and results");
        $finish;
    end
endmodule
