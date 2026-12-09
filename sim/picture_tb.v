`timescale 1ns/1ps
module picture_tb;
    reg clk=0;
    reg [8:0] x=0,y=0;
    reg [2:0] mode=0;
    reg second_stage=0;
    reg shotgun_selected=0;
    reg [2:0] pose=0;
    reg boss_entering=0,boss_landing=0;
    reg [4:0] boss_drop=0;
    reg [5:0] boss_health=36;
    reg [9:0] player_x=320,player_y=224;
    wire [11:0] rgb;
    always #5 clk=~clk;
    riot_display display(
        .clk(clk),.screen_x(x),.screen_y(y),.visible(1'b1),.hs(1'b0),.vs(1'b0),
        .mode(mode),.second_stage(second_stage),.shotgun_selected(shotgun_selected),.facing(3'd4),
        .player_x(player_x),.player_y(player_y),.player_pose(pose),
        .hearts(3'd4),.seconds_tens(4'd2),.seconds_ones(4'd7),
        .score_tens(4'd0),.score_ones(4'd8),.player_flash(1'b0),.muzzle(1'b1),
        .boss_active(mode==1),.boss_warning(mode==1 && !boss_entering),.boss_health(boss_health),
        .boss_entering(boss_entering),.boss_landing(boss_landing),.boss_drop(boss_drop),
        .mobs_active(5'b10111),.mobs_fast(5'b00010),.mobs_flash(5'd0),
        .mobs_ranged(5'b00100),.mobs_warning(5'b00110),
        .mobs_x({10'd417,10'd0,10'd410,10'd239,10'd197}),.mobs_y({10'd225,10'd0,10'd154,10'd277,10'd194}),
        .mobs_pose({3'd5,3'd0,3'd5,pose,3'd3}),.mobs_left(5'b10101),
        .spawn_preview(mode==1),.spawn_x(10'd350),.spawn_y(10'd337),
        .shots_active(12'h003),.shots_x({100'd0,10'd378,10'd363}),.shots_y({100'd0,10'd221,10'd221}),
        .bolts_active(7'b0001011),.bolts_x({30'd0,10'd407,10'd0,10'd392,10'd392}),
        .bolts_y({30'd0,10'd175,10'd0,10'd234,10'd244}),
        .offer_left(3'd0),.offer_center(3'd3),.offer_right(3'd2),
        .level(4'd2),.experience(4'd2),.experience_goal(4'd5),
        .rgb(rgb)
    );
    integer f, px, py;
    task check_pixel(input integer col, row, input [11:0] expected);
        begin
            @(negedge clk); x=col; y=row;
            repeat(5) @(negedge clk);
            if (rgb!==expected) $fatal(1,"Pixel %0d,%0d was %h expected %h",col,row,rgb,expected);
        end
    endtask
    task capture(input [255:0] path);
        begin
            f=$fopen(path,"wb");
            if (f==0) $fatal(1,"Could not open simulated frame file");
            $fwrite(f,"P6\n400 300\n255\n");
            for(py=0;py<300;py=py+1) begin
                for(px=0;px<400;px=px+1) begin
                    @(negedge clk); x=px; y=py;
                    repeat(5) @(negedge clk);
                    if ((^rgb)===1'bx) $fatal(1,"Unexpected unknown RGB pixels");
                    $fwrite(f,"%c%c%c",{rgb[11:8],rgb[11:8]},{rgb[7:4],rgb[7:4]},{rgb[3:0],rgb[3:0]});
                end
            end
            $fclose(f);
        end
    endtask
    initial begin
        check_pixel(40,122,12'h8dc);
        check_pixel(208,122,12'h456);
        capture("../build/sim/title.ppm");
        second_stage=1;
        shotgun_selected=1;
        check_pixel(208,122,12'hfa9);
        capture("../build/sim/lobby-hangar.ppm");
        mode=1;
        check_pixel(200,100,12'h324);
        capture("../build/sim/hangar.ppm");
        second_stage=0;
        shotgun_selected=0;
        mode=1;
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
        boss_health=36;
        boss_entering=1; boss_drop=24;
        check_pixel(152,44,12'hc76);
        check_pixel(152,45,12'h223);
        boss_landing=1; boss_drop=0;
        check_pixel(318,180,12'hba6);
        boss_entering=0; boss_landing=0;
        capture("../build/sim/battle.ppm");
        pose=3;
        capture("../build/sim/stride.ppm");
        player_x=619; player_y=430;
        check_pixel(399,295,12'h687);
        check_pixel(61,285,12'h8fc);
        capture("../build/sim/edge.ppm");
        mode=2;
        capture("../build/sim/clear.ppm");
        mode=4;
        capture("../build/sim/upgrade.ppm");
        $display("PASS radar positions, spawn marker, camera boundary and frame captures");
        $finish;
    end
endmodule
