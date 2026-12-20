`timescale 1ns/1ps
module core_tb;
    reg clk=0, reset=1, return_to_lobby=0, frame_tick=0, fire=0, spread=0, weapon_select=0;
    reg confirm_press=0, pause_press=0;
    reg [3:0] buttons=0, aim=0;
    reg [2:0] choice=0;
    wire [2:0] mode,facing;
    wire second_stage, shotgun_selected;
    wire [9:0] player_x,player_y,spawn_x,spawn_y;
    wire [2:0] player_pose;
    wire [14:0] mobs_pose;
    wire spawn_preview;
    wire [2:0] hearts;
    wire [3:0] seconds_tens,seconds_ones,score_tens,score_ones;
    wire [5:0] boss_health;
    wire [4:0] boss_drop;
    wire [4:0] mobs_active,mobs_warning;
    wire [3:0] level;
    wire [11:0] shots_active;
    wire [6:0] bolts_active;
    wire boss_active,boss_warning,boss_entering,boss_landing;
    always #5 clk=~clk;
    riot_core #(.TICKS_PER_SECOND(24)) dut(
        .clk(clk),.reset(reset),.return_to_lobby(return_to_lobby),.frame_tick(frame_tick),
        .buttons(buttons),.aim(aim),.choice(choice),.pause_press(pause_press),.confirm_press(confirm_press),.second_stage(second_stage),
        .weapon_select(weapon_select),.shotgun_selected(shotgun_selected),
        .fire(fire),.spread(spread),.mode(mode),.player_x(player_x),.player_y(player_y),
        .facing(facing),.hearts(hearts),.seconds_tens(seconds_tens),
        .seconds_ones(seconds_ones),.score_tens(score_tens),.score_ones(score_ones),
        .boss_health(boss_health),.boss_entering(boss_entering),.boss_landing(boss_landing),
        .boss_drop(boss_drop),.mobs_active(mobs_active),.shots_active(shots_active),
        .bolts_active(bolts_active),.boss_active(boss_active),.boss_warning(boss_warning),
        .mobs_warning(mobs_warning),.level(level),.player_pose(player_pose),.mobs_pose(mobs_pose),
        .spawn_preview(spawn_preview),.spawn_x(spawn_x),.spawn_y(spawn_y)
    );

    task step_frame;
        begin
            @(negedge clk); frame_tick=1;
            @(negedge clk); frame_tick=0;
            repeat(256) @(negedge clk);
            if (dut.step!==0) $fatal(1,"Game update did not finish within one blanking period");
        end
    endtask
    task clean_start;
        begin
            @(negedge clk); reset=1; fire=0; buttons=0; spread=0; aim=0; choice=0;
            repeat (4) @(negedge clk);
            reset=0;
            if (mode!==0 || hearts!==5) $fatal(1,"Reset state");
            fire=1;step_frame();fire=0;
            if (mode!==1 || {seconds_tens,seconds_ones}!==8'h60)
                $fatal(1,"Start state");
        end
    endtask


    // At 24 ticks/s the warning is 16 ticks, the new interval is 48.
    task check_half_health(input hangar);
        reg [15:0] paused_rng;
        reg [7:0] frozen_tick;
        begin
            clean_start();
            return_to_lobby=1; step_frame(); return_to_lobby=0;
            choice=hangar ? 2 : 1; step_frame(); choice=0;
            confirm_press=1; step_frame(); confirm_press=0;
            dut.spawn_wait=200; dut.boss_active=1; dut.mobs_active=16;
            dut.enemy_x[4]=220; dut.enemy_y[4]=224; dut.enemy_hp[4]=19;
            dut.boss_wait=2; step_frame();
            if (dut.boss_phase_two || !boss_warning) $fatal(1,"Early phase change");
            // Hit on the old attack deadline. The new pattern must get a
            // full warning, not fire immediately with the previous aim.
            dut.shots_active=1; dut.shot_x[0]=213; dut.shot_y[0]=224;
            dut.shot_dir[0]=0; dut.shot_damage[0]=1; dut.shot_age[0]=5;
            step_frame();
            if (!dut.boss_phase_two || boss_health!==18 || dut.boss_wait!==17 || bolts_active!==0)
                $fatal(1,"Half-health transition");
            step_frame();
            if (!boss_warning || dut.boss_aim!==0 || dut.boss_aim_x!==220)
                $fatal(1,"New attack did not lock during warning");
            pause_press=1; step_frame(); pause_press=0;
            frozen_tick=dut.tick_count; paused_rng=dut.rng;
            buttons=1; fire=1;
            repeat(30) step_frame();
            if (mode!==5 || dut.tick_count!==frozen_tick || dut.boss_wait!==16 ||
                dut.rng!==paused_rng || player_x!==320 || player_y!==224 || shots_active!==0 || bolts_active!==0)
                $fatal(1,"Pause did not freeze the warning and playfield");
            buttons=0; fire=0; pause_press=1; step_frame(); pause_press=0;
            if (mode!==1 || dut.boss_wait!==16) $fatal(1,"Resume consumed a tick");
            repeat(15) step_frame();
            if (!boss_warning || bolts_active!==0) $fatal(1,"Short warning after resume");
            step_frame();
            if (bolts_active[2:0]!==7 || dut.boss_wait!==48 || dut.bolt_dir[1]!==0 ||
                dut.bolt_dir[0]!== (hangar ? 0 : 6) || dut.bolt_dir[2]!== (hangar ? 0 : 4))
                $fatal(1,"Wrong second phase pattern or period");
            dut.seconds_tens=0; dut.seconds_ones=1; dut.tick_count=23; step_frame();
            confirm_press=1; step_frame(); confirm_press=0;
            if (mode!==1 || dut.boss_phase_two || boss_active || second_stage!==hangar)
                $fatal(1,"Retry carried over phase");
        end
    endtask

    reg seen_warning,seen_bolts;
    reg [9:0] arrival_x,arrival_y;
    reg [2:0] walk_pose;
    reg [15:0] paused_clock;
    initial begin
        clean_start();
        buttons=4'b0001; step_frame();
        if (player_x!==321 || facing!==0) $fatal(1,"Right movement");
        buttons=4'b1000; step_frame();
        if (player_y!==223 || facing!==3) $fatal(1,"Up movement");
        buttons=0;
        repeat(18) step_frame();
        if (shots_active!==0) $fatal(1,"Fired without button");
        fire=1; spread=1; step_frame();
        if (shots_active!==12'b111 || dut.shot_x[2]+20!==dut.shot_x[0])
            $fatal(1,"Spread lanes");
        repeat (23) step_frame();
        if ((|shots_active[5:3])!==1) $fatal(1,"Hold-to-fire did not fire again");

        clean_start();
        buttons=4'b1001; aim=4'b0110; fire=1; step_frame();
        if (player_x!==321 || player_y!==223 || facing!==5 || dut.shot_dir[0]!==5)
            $fatal(1,"Independent diagonal movement and fire");
        buttons=0; fire=0; step_frame();
        if (dut.shot_x[0]!==303 || dut.shot_y[0]!==241)
            $fatal(1,"Diagonal projectile did not advance on both axes");

        clean_start();
        buttons=4'b0001;
        step_frame();
        walk_pose=player_pose;
        repeat (7) step_frame();
        if (player_pose==walk_pose || player_x!==332) $fatal(1,"Walk cadence and animation");
        dut.spawn_wait=250;
        repeat (202) step_frame();
        if (player_x!==623) $fatal(1,"Player could not reach the new east boundary");
        buttons=0;
        repeat (4) step_frame();
        if (player_pose!==0) $fatal(1,"Player walk did not settle back into idle");

        clean_start();
        step_frame();
        if (!spawn_preview || mobs_active!=0) $fatal(1,"No warning on the first combat frame");
        arrival_x=spawn_x; arrival_y=spawn_y;
        repeat (7) step_frame();
        if (!spawn_preview || mobs_active!=0 || spawn_x!=arrival_x || spawn_y!=arrival_y)
            $fatal(1,"Spawn warning moved or expired early");
        step_frame();
        if (spawn_preview || mobs_active!==5'b00001 || dut.enemy_x[0]!=arrival_x || dut.enemy_y[0]!=arrival_y ||
            dut.enemy_hp[0]!==5 || dut.mobs_fast[0] || dut.mobs_ranged[0])
            $fatal(1,"Opening chaser did not appear at its marked spot with five HP");
        // Hit the chaser once with an unupgraded shot in the live opening.
        dut.shots_active=1; dut.shot_x[0]=dut.enemy_x[0]-7; dut.shot_y[0]=dut.enemy_y[0];
        dut.shot_dir[0]=0; dut.shot_damage[0]=1; dut.shot_age[0]=10;
        repeat (10) step_frame();
        if (spawn_preview || mobs_active!==5'b00011 || mobs_pose[2:0]==0 ||
            dut.enemy_hp[0]!==4 || dut.enemy_hp[1]!==3 || !dut.mobs_fast[1] || hearts!==5)
            $fatal(1,"Opening enemies were too slow to appear or had incorrect health");

        // Set up a small encounter, then apply real shot and contact updates.
        clean_start();
        dut.mobs_active=4'b0001; dut.enemy_x[0]=349; dut.enemy_y[0]=224;
        dut.enemy_hp[0]=1;
        fire=1;
        repeat (6) step_frame();
        if (score_ones!==1 || mobs_active[0]!==0) $fatal(1,"Hit did not award exactly one point");
        fire=0;
        dut.mobs_active=4'b0001; dut.enemy_x[0]=player_x; dut.enemy_y[0]=player_y;
        dut.enemy_hp[0]=2;
        step_frame();
        if (hearts!==4) $fatal(1,"Contact damage");
        repeat(7) step_frame();
        if (hearts!==4) $fatal(1,"Contact ignored invulnerability");

        clean_start();
        dut.spawn_wait=250;
        dut.mobs_active=4'b0011;
        dut.enemy_x[0]=342; dut.enemy_y[0]=224;
        dut.enemy_x[1]=365; dut.enemy_y[1]=224;
        buttons=4'b0001;
        repeat(15) step_frame();
        if (dut.enemy_x[0]-player_x<20 || dut.enemy_x[1]-dut.enemy_x[0]<22)
            $fatal(1,"Player and enemies interpenetrated");

        clean_start();
        dut.mobs_active=4'b0011; dut.mobs_ranged=4'b0001; dut.mobs_fast=4'b0010;
        dut.enemy_x[0]=390; dut.enemy_y[0]=224; dut.enemy_cooldown[0]=16;
        dut.enemy_x[1]=254; dut.enemy_y[1]=224; dut.enemy_cooldown[1]=16;
        step_frame();
        if (mobs_warning[1:0]!==2'b11 || bolts_active!==0 || mobs_pose[5:0]!=={3'd5,3'd5})
            $fatal(1,"Ordinary enemy telegraphs");
        repeat (15) step_frame();
        if (bolts_active[3]!==1 || dut.bolt_dir[3]!==1 || dut.bolt_x[3]!==390 || mobs_pose[2:0]!==6)
            $fatal(1,"Ranged enemy did not fire toward its locked target");
        if (dut.enemy_x[1]!==262 || mobs_pose[5:3]!==6) $fatal(1,"Rush enemy did not dash after the warning");
        repeat(31) step_frame();
        if (hearts!==4 || bolts_active[3]!==0) $fatal(1,"Ranged bolt did not damage the player");

        clean_start();
        dut.mobs_active=4'b0001; dut.enemy_x[0]=349; dut.enemy_y[0]=224;
        dut.enemy_hp[0]=1; dut.experience=1; dut.spawn_wait=250;
        dut.triple=1;
        fire=1; repeat (6) step_frame(); fire=0;
        if (mode!==1 || dut.experience!==2 || dut.experience_goal!==3)
            $fatal(1,"Two kills should not trigger the first upgrade");
        dut.mobs_active[0]=1; dut.enemy_x[0]=373; dut.enemy_y[0]=224; dut.enemy_hp[0]=1;
        fire=1; repeat (25) step_frame(); fire=0;
        if (mode!==4 || score_ones!==2 || dut.experience!==0 || dut.experience_goal!==4)
            $fatal(1,"A kill at the experience threshold did not open the draft");
        choice=3'b100; step_frame(); choice=0;
        if (mode!==4 || dut.offer_right!==7 || dut.grace!==0)
            $fatal(1,"Unavailable third choice applied an upgrade");
        paused_clock={seconds_tens,seconds_ones,dut.tick_count};
        buttons=4'b0001; repeat (26) step_frame();
        if (mode!==4 || player_x!==320 || {seconds_tens,seconds_ones,dut.tick_count}!==paused_clock)
            $fatal(1,"The upgrade draft did not pause gameplay");
        choice=3'b001; step_frame(); choice=0;
        if (mode!==1 || level!==2 || (dut.offer_left==0 ? dut.power!==2 : !dut.long_range))
            $fatal(1,"Draft selection did not apply the displayed upgrade");
        step_frame();
        if (player_x<=320) $fatal(1,"Gameplay did not resume");

        // Fill the ordinary slots, including the Boss's preferred entry point.
        clean_start();
        dut.seconds_tens=3; dut.seconds_ones=0;
        dut.mobs_active=5'b01111; dut.mobs_fast=5'b00100; dut.mobs_ranged=5'b01000;
        dut.enemy_x[0]=152; dut.enemy_y[0]=224; dut.enemy_hp[0]=5;
        dut.enemy_x[1]=152; dut.enemy_y[1]=288; dut.enemy_hp[1]=2;
        dut.enemy_x[2]=152; dut.enemy_y[2]=352; dut.enemy_hp[2]=3; dut.enemy_cooldown[2]=72;
        dut.enemy_x[3]=390; dut.enemy_y[3]=224; dut.enemy_hp[3]=4; dut.enemy_cooldown[3]=1;
        dut.enemy_aim[3]=1;
        dut.spawn_preview=1; dut.spawn_x=480; dut.spawn_y=224; dut.spawn_wait=6;
        dut.spawn_kind=5;
        step_frame();
        if (!boss_active || boss_health!==36 || !boss_entering || boss_drop==0 || mobs_active!==5'b11111)
            $fatal(1,"Boss did not enter alongside all four ordinary enemies");
        if (dut.enemy_x[4]!==152 || dut.enemy_y[4]!==416 || dut.enemy_hp[0]!==5 || dut.enemy_hp[1]!==2 ||
            dut.enemy_hp[2]!==3 || dut.enemy_hp[3]!==4 || dut.mobs_fast!==5'b00100 || dut.mobs_ranged!==5'b01000)
            $fatal(1,"Boss spawn overlapped or changed the ordinary enemies");
        if (!spawn_preview || dut.spawn_kind!==5 || spawn_x!==480 || spawn_y!==224 || !bolts_active[6])
            $fatal(1,"Boss entry interrupted an ordinary spawn or ranged attack");
        // Free an ordinary slot while the marked enemy is still incoming.
        dut.mobs_active[1]=0;
        repeat (5) step_frame();
        if (mobs_active!==5'b11111 || dut.enemy_x[1]!==480 || dut.enemy_y[1]!==224 ||
            dut.enemy_hp[1]!==4 || !dut.mobs_ranged[1] || spawn_preview)
            $fatal(1,"Ordinary reinforcements did not continue during the boss fight");
        repeat (3) step_frame();
        if (!boss_entering || !boss_landing || boss_drop!=0 || dut.enemy_y[4]!==416 || bolts_active[2:0]!=0)
            $fatal(1,"The boss must finish landing before moving or firing");
        repeat (2) step_frame();
        if (boss_entering) $fatal(1,"The boss entry did not finish");
        seen_warning=0; seen_bolts=0;
        repeat(75) begin
            step_frame();
            if (boss_warning) seen_warning=1;
            if (bolts_active[2:0]!=0) begin
                if (!seen_warning) $fatal(1,"Boss fired without warning");
                seen_bolts=1;
            end
        end
        if (!seen_bolts) $fatal(1,"Boss did not fire");
        dut.enemy_hp[4]=1; dut.enemy_x[4]=player_x+29; dut.enemy_y[4]=player_y;
        dut.mobs_active=5'b10000;
        fire=1;
        repeat(7) step_frame();
        if (mode!==2 || boss_active!==0 || score_ones!==1 || bolts_active!==0)
            $fatal(1,"Defeating the boss did not win");
        // The final shot is still held. Only a new menu press may retry.
        step_frame();
        if (mode!==2) $fatal(1,"Held fire skipped the win screen");
        confirm_press=1; step_frame(); confirm_press=0; fire=0;
        if (mode!==1 || score_ones!==0 || hearts!==5 || shots_active!==0 || mobs_active!==0)
            $fatal(1,"Restart did not clear run state");

        dut.seconds_tens=0; dut.seconds_ones=1;
        repeat(24) step_frame();
        if (mode!==3 || seconds_ones!==0) $fatal(1,"Timeout did not lose");
        fire=1; step_frame(); fire=0;
        if (mode!==1) $fatal(1,"Fresh fire press did not retry");
        clean_start();
        dut.hearts=1; dut.mobs_active=1; dut.enemy_x[0]=player_x; dut.enemy_y[0]=player_y;
        step_frame();
        if (mode!==3 || hearts!==0) $fatal(1,"Last heart did not end the game");
        @(negedge clk); return_to_lobby=1;
        @(negedge clk); return_to_lobby=0;
        choice=3'b010; step_frame(); choice=0;
        if (mode!==0 || second_stage!==1) $fatal(1,"Stage select must stay in the lobby");
        fire=1; step_frame(); fire=0;
        if (mode!==1 || !second_stage || hearts!==5 || level!==1) $fatal(1,"Hangar start");
        repeat(9) step_frame();
        if (mobs_active!==5'b00001 || dut.mobs_ranged[0]!==1)
            $fatal(1,"Hangar should open with a ranged enemy");
        dut.seconds_tens=3; dut.seconds_ones=5;
        step_frame();
        if (boss_health!==36 || !boss_entering) $fatal(1,"Hangar Boss entry");
        dut.boss_intro_ticks=0; dut.boss_wait=0; dut.boss_aim=0;
        step_frame();
        if (bolts_active[2:0]!==3'b111 || dut.bolt_dir[0]!==6 || dut.bolt_dir[1]!==0 ||
            dut.bolt_dir[2]!==4) $fatal(1,"Hangar Boss fan shot");
        buttons=4'b0010;
        @(negedge clk); return_to_lobby=1;
        @(negedge clk); return_to_lobby=0;
        step_frame();
        if (mode!==0 || !second_stage) $fatal(1,"Lobby return should remember the selection");
        buttons=0; step_frame();
        buttons=4'b0010; choice=3'b010; step_frame(); choice=0;
        step_frame();
        if (!second_stage) $fatal(1,"A held direction overrode explicit stage selection");
        buttons=0;
        weapon_select=1; step_frame(); weapon_select=0;
        if (mode!==0 || !shotgun_selected) $fatal(1,"Lobby shotgun selection");
        fire=1; step_frame();
        dut.spawn_wait=250;
        weapon_select=1; step_frame(); weapon_select=0; fire=0;
        if (!shotgun_selected || shots_active!==12'h01f || dut.shot_wait!==29)
            $fatal(1,"Shotgun loadout must stay fixed and fire five pellets");
        step_frame();
        if (dut.shot_y[0]!==222 || dut.shot_y[2]!==224 || dut.shot_y[4]!==226 ||
            dut.shot_x[0]!==340 || dut.shot_x[4]!==340)
            $fatal(1,"Shotgun pellets must fan out from one muzzle");
        repeat(17) step_frame();
        if (shots_active!==0) $fatal(1,"Shotgun range");
        dut.triple=1;
        dut.shot_wait=0;
        buttons=4'b0101;
        fire=1; step_frame(); fire=0; buttons=0;
        if (shots_active!==12'h07f) $fatal(1,"Pellet upgrade must fire seven");
        step_frame();
        if (dut.shot_x[5]-dut.shot_x[6]!==6 || dut.shot_y[6]-dut.shot_y[5]!==6)
            $fatal(1,"Upgraded diagonal pellets must keep their forward direction");
        check_half_health(0);
        check_half_health(1);
        $display("PASS pause, half-health patterns, core movement, independent aim, hold-fire, collision, rush, ranged damage, upgrade draft, boss and restart");
        $finish;
    end
endmodule
