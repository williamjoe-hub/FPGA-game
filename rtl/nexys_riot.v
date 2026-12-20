`timescale 1ns/1ps
module nexys_riot #(
    parameter integer BUTTON_DIV_BITS=17
) (
    input wire CLK100MHZ, CPU_RESETN,
    input wire BTNU, BTND, BTNL, BTNR, BTNC,
    input wire PS2_CLK, PS2_DATA,
    input wire [1:0] SW,
    output wire [7:0] LED,
    output wire [3:0] VGA_R,VGA_G,VGA_B,
    output wire VGA_HS,VGA_VS,
    output wire AUD_PWM,AUD_SD
);
    (* ASYNC_REG = "TRUE" *) reg [1:0] reset_sync=2'b11;
    (* ASYNC_REG = "TRUE" *) reg [5:0] buttons_meta=0, buttons_sync=0;
    (* ASYNC_REG = "TRUE" *) reg [1:0] mute_sync=0;
    wire reset=reset_sync[1];
    always @(posedge CLK100MHZ) begin
        reset_sync<={reset_sync[0],!CPU_RESETN};
        buttons_meta<={SW[0],BTNC,BTNU,BTND,BTNL,BTNR};
        buttons_sync<=buttons_meta;
        mute_sync<={mute_sync[0],SW[1]};
    end

    wire [5:0] controls;
    wire [3:0] wasd, arrows, keyboard_aim, movement, aim;
    wire keys_cleared, keyboard_pause;
    wire [2:0] keyboard_choice;
    wire keyboard_fire, keyboard_escape, keyboard_fire_press, keyboard_enter_press, keyboard_weapon;
    // A three-sample debounce adds no extra clock domain.
    wire [5:0] stable_sample;
    wire [2:0] mode,facing;
    wire second_stage, shotgun_selected;
    wire [2:0] hearts;
    wire [9:0] player_x,player_y,spawn_x,spawn_y;
    wire [2:0] player_pose;
    wire [14:0] mobs_pose;
    wire [4:0] mobs_left;
    wire spawn_preview;
    wire [3:0] seconds_tens,seconds_ones,score_tens,score_ones;
    wire player_flash,muzzle,boss_active,boss_warning;
    wire shot_sound,hit_sound,hurt_sound;
    wire [5:0] boss_health;
    wire [4:0] boss_drop;
    wire boss_entering,boss_landing;
    wire [4:0] mobs_active,mobs_fast,mobs_flash,mobs_ranged,mobs_warning;
    wire [49:0] mobs_x,mobs_y;
    wire [11:0] shots_active;
    wire [119:0] shots_x,shots_y;
    wire [6:0] bolts_active;
    wire [69:0] bolts_x,bolts_y;
    wire [2:0] offer_left,offer_center,offer_right;
    wire [3:0] level,experience,experience_goal;
    wire [10:0] scan_x;
    wire [9:0] scan_y;
    wire visible,hs,vs,frame_tick;
    reg [BUTTON_DIV_BITS-1:0] button_timer=0;
    reg [5:0] prev_sample=0, older_sample=0;
    reg [5:0] filtered=0;
    reg fire_press_pending=0, enter_press_pending=0;
    reg weapon_press_pending=0, pause_press_pending=0;
    reg [4:0] board_previous=0;
    reg [2:0] choice_pending=0;
    wire [4:0] board_press=filtered[4:0] & ~board_previous;
    wire [2:0] board_choice={board_press[0],board_press[4],board_press[1]};
    wire [2:0] choice_press=(mode==3'd4 ? board_choice : 3'd0) | keyboard_choice;
    wire [2:0] choice=choice_pending | choice_press;
    wire weapon_press=keyboard_weapon | board_press[3];
    wire flush_input=reset || keyboard_escape || keys_cleared;
    wire in_battle=mode==3'd1;
    wire paused=mode==3'd5;
    wire can_pause=in_battle || paused;
    wire pause_press=can_pause && (keyboard_pause || pause_press_pending);
    // Keep all physical aliases independent until opposite directions are resolved.
    riot_input_axis move_x(CLK100MHZ,flush_input,in_battle,frame_tick,
        {filtered[1],arrows[1],wasd[1]},{filtered[0],arrows[0],wasd[0]},movement[1:0]);
    riot_input_axis move_y(CLK100MHZ,flush_input,in_battle,frame_tick,
        {filtered[3],arrows[3],wasd[3]},{filtered[2],arrows[2],wasd[2]},movement[3:2]);
    riot_input_axis #(.N(1)) aim_x(CLK100MHZ,flush_input,in_battle,frame_tick,
        keyboard_aim[1],keyboard_aim[0],aim[1:0]);
    riot_input_axis #(.N(1)) aim_y(CLK100MHZ,flush_input,in_battle,frame_tick,
        keyboard_aim[3],keyboard_aim[2],aim[3:2]);
    // Keep fresh menu actions separate from held fire, including taps between frames.
    wire fire_press=fire_press_pending | keyboard_fire_press | board_press[4];
    wire confirm_press=enter_press_pending | keyboard_enter_press | fire_press;
    assign stable_sample=~((buttons_sync^prev_sample)|(prev_sample^older_sample));
    assign controls={filtered[5],
        filtered[4] | keyboard_fire | fire_press,
        movement};
    always @(posedge CLK100MHZ) begin
        board_previous <= filtered[4:0];
        if (flush_input || frame_tick || mode==3'd4 || paused) begin
            fire_press_pending <= 0;
            enter_press_pending <= 0;
        end else begin
            if (keyboard_fire_press || board_press[4]) fire_press_pending <= 1;
            if (keyboard_enter_press) enter_press_pending <= 1;
        end
        if (flush_input || mode!=3'd0 || frame_tick) weapon_press_pending <= 0;
        else if (weapon_press) weapon_press_pending <= 1;
        if (flush_input || !can_pause || frame_tick) pause_press_pending <= 0;
        else if (keyboard_pause) pause_press_pending <= 1;
        if (flush_input || (mode!=3'd4 && mode!=3'd0) || frame_tick) choice_pending <= 0;
        else if (|choice_press) choice_pending <= choice_press;
    end
    always @(posedge CLK100MHZ) begin
        // 1.31 ms between samples at 100 MHz. Three stable samples take
        // 2.6-3.9 ms, independent of the VGA frame rate.
        button_timer <= button_timer + 1'b1;
        if (reset) begin button_timer<=0; prev_sample<=0; older_sample<=0; filtered<=0; end
        else if (&button_timer) begin
            older_sample<=prev_sample; prev_sample<=buttons_sync;
            filtered<=(filtered & ~stable_sample) | (buttons_sync & stable_sample);
        end
    end
    assign LED={mode==2,mode==3,boss_active,hearts>=5,hearts>=4,hearts>=3,hearts>=2,hearts>=1};
    wire music_pwm;
    riot_music music(.clk(CLK100MHZ),.reset(reset),.mute(mute_sync[1]),
        .second_stage(second_stage),
        .mode(mode),.boss_active(boss_active),.shot_sound(shot_sound),.shotgun_selected(shotgun_selected),
        .hit_sound(hit_sound),.hurt_sound(hurt_sound),.pwm(music_pwm));
    // The board's analog pull-up supplies high; the FPGA only drives low.
    assign AUD_PWM = music_pwm ? 1'bz : 1'b0;
    assign AUD_SD = !reset;

    vga_scan scan(.clk(CLK100MHZ),.reset(reset),.scan_x(scan_x),.scan_y(scan_y),
        .visible(visible),.hsync(hs),.vsync(vs),.frame_tick(frame_tick));
    ps2_keyboard keyboard(.clk(CLK100MHZ),.reset(reset),
        .ps2_clk(PS2_CLK),.ps2_data(PS2_DATA),.wasd(wasd),.arrows(arrows),.keys_cleared(keys_cleared),
        .fire(keyboard_fire),.escape(keyboard_escape),
        .fire_press(keyboard_fire_press),.enter_press(keyboard_enter_press),
        .aim(keyboard_aim),.choice_press(keyboard_choice),
        .weapon_press(keyboard_weapon),.pause_press(keyboard_pause));
    riot_core game(.clk(CLK100MHZ),.reset(reset),.return_to_lobby(keyboard_escape),.frame_tick(frame_tick),
        .buttons(controls[3:0]),.fire(controls[4]),.spread(controls[5]),
        .aim(aim),.choice(choice),.confirm_press(confirm_press),.pause_press(pause_press),
        .weapon_select(weapon_press_pending | weapon_press),
        .shotgun_selected(shotgun_selected),
        .mode(mode),.second_stage(second_stage),.player_x(player_x),.player_y(player_y),.facing(facing),.hearts(hearts),
        .seconds_tens(seconds_tens),.seconds_ones(seconds_ones),
        .score_tens(score_tens),.score_ones(score_ones),
        .player_flash(player_flash),.muzzle(muzzle),.boss_active(boss_active),
        .shot_sound(shot_sound),.hit_sound(hit_sound),.hurt_sound(hurt_sound),
        .boss_warning(boss_warning),.boss_health(boss_health),
        .boss_entering(boss_entering),.boss_landing(boss_landing),.boss_drop(boss_drop),
        .mobs_active(mobs_active),.mobs_x(mobs_x),.mobs_y(mobs_y),
        .mobs_fast(mobs_fast),.mobs_flash(mobs_flash),.shots_active(shots_active),
        .mobs_ranged(mobs_ranged),.mobs_warning(mobs_warning),
        .player_pose(player_pose),.mobs_pose(mobs_pose),.mobs_left(mobs_left),
        .spawn_preview(spawn_preview),.spawn_x(spawn_x),.spawn_y(spawn_y),
        .shots_x(shots_x),.shots_y(shots_y),.bolts_active(bolts_active),.bolts_x(bolts_x),.bolts_y(bolts_y),
        .offer_left(offer_left),.offer_center(offer_center),.offer_right(offer_right),
        .level(level),.experience(experience),.experience_goal(experience_goal));
    riot_display display(.clk(CLK100MHZ),.frame_tick(frame_tick),.screen_x(scan_x[9:1]),.screen_y(scan_y[9:1]),
        .visible(visible),.hs(hs),.vs(vs),.mode(mode),.second_stage(second_stage),.facing(facing),
        .shotgun_selected(shotgun_selected),
        .player_x(player_x),.player_y(player_y),.hearts(hearts),
        .seconds_tens(seconds_tens),.seconds_ones(seconds_ones),
        .score_tens(score_tens),.score_ones(score_ones),
        .player_flash(player_flash),.muzzle(muzzle),.boss_active(boss_active),
        .boss_warning(boss_warning),.boss_health(boss_health),
        .boss_entering(boss_entering),.boss_landing(boss_landing),.boss_drop(boss_drop),
        .mobs_active(mobs_active),.mobs_x(mobs_x),.mobs_y(mobs_y),
        .mobs_fast(mobs_fast),.mobs_flash(mobs_flash),.shots_active(shots_active),
        .mobs_ranged(mobs_ranged),.mobs_warning(mobs_warning),
        .player_pose(player_pose),.mobs_pose(mobs_pose),.mobs_left(mobs_left),
        .spawn_preview(spawn_preview),.spawn_x(spawn_x),.spawn_y(spawn_y),
        .shots_x(shots_x),.shots_y(shots_y),.bolts_active(bolts_active),.bolts_x(bolts_x),.bolts_y(bolts_y),
        .offer_left(offer_left),.offer_center(offer_center),.offer_right(offer_right),
        .level(level),.experience(experience),.experience_goal(experience_goal),
        .rgb({VGA_R,VGA_G,VGA_B}),.out_hs(VGA_HS),.out_vs(VGA_VS));
endmodule

// One axis of movement or aim. Only compare opposing aliases, so a release
// restores the most recent key still held without timestamps or a timeout.
module riot_input_axis #(parameter integer N=3) (
    input wire clk, flush, in_battle, frame_tick,
    input wire [N-1:0] negative, positive,
    output wire [1:0] value
);
    reg [N-1:0] prev_neg=0, prev_pos=0;
    wire [N-1:0] neg_press=negative & ~prev_neg;
    wire [N-1:0] pos_press=positive & ~prev_pos;
    wire [1:0] pressed={|neg_press,|pos_press};
    wire [N-1:0] winning_neg;
    genvar i;
    generate for (i=0; i<N; i=i+1) begin: order
        reg [N-1:0] newer=0;
        always @(posedge clk) begin
            if (neg_press[i]) newer <= {N{1'b1}};
            else newer <= newer & ~pos_press;
        end
        assign winning_neg[i]=negative[i] && !(|(positive & ~newer));
    end endgenerate
    reg [1:0] held=0, tap=0;
    always @(posedge clk) begin
        prev_neg <= negative;
        prev_pos <= positive;
        // Register alias arbitration. A make on frame_tick bypasses it below.
        held <= (|winning_neg) ? 2'b10 : (|positive) ? 2'b01 : 2'b00;
        if (flush || frame_tick || !in_battle) tap <= 0;
        else if (|pressed) tap <= pressed;
    end
    // Lobby selection sees make edges only, never a restored direction.
    assign value=(|pressed || !in_battle) ? pressed : (|tap) ? tap : held;
endmodule
