`timescale 1ns/1ps
module nexys_riot (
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
    wire [3:0] keyboard_direction, keyboard_aim;
    wire [2:0] keyboard_choice;
    wire keyboard_fire, keyboard_escape, keyboard_press, keyboard_weapon;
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
    reg [5:0] prev_sample=0, older_sample=0;
    reg [5:0] filtered=0;
    reg keyboard_press_pending=0;
    reg weapon_press_pending=0;
    reg board_up_previous=0;
    reg [2:0] keyboard_choice_pending=0, board_choice_previous=0;
    wire [2:0] board_choice={filtered[0],filtered[4],filtered[1]};
    wire [2:0] choice=(mode==3'd4 ? (board_choice & ~board_choice_previous) : 3'd0)
                       | keyboard_choice_pending | keyboard_choice;
    assign stable_sample=~((buttons_sync^prev_sample)|(prev_sample^older_sample));
    assign controls={filtered[5],
        filtered[4] | keyboard_fire | keyboard_press_pending,
        filtered[3:0] | keyboard_direction};
    always @(posedge CLK100MHZ) begin
        if (reset || keyboard_escape) keyboard_press_pending <= 0;
        else if (keyboard_press && (mode != 3'd1 || keyboard_fire)) keyboard_press_pending <= 1;
        else if (frame_tick) keyboard_press_pending <= 0;
        if (reset || keyboard_escape || mode!=3'd0 || frame_tick) weapon_press_pending <= 0;
        else if (keyboard_weapon) weapon_press_pending <= 1;
        if (reset || keyboard_escape || (mode!=3'd4 && mode!=3'd0) || frame_tick) keyboard_choice_pending <= 0;
        else keyboard_choice_pending <= keyboard_choice_pending | keyboard_choice;
        if (reset) board_choice_previous <= 0;
        else if (frame_tick) board_choice_previous <= board_choice;
        if (reset) board_up_previous <= 0;
        else if (frame_tick) board_up_previous <= filtered[3];
    end
    always @(posedge CLK100MHZ) begin
        if (reset) begin prev_sample<=0; older_sample<=0; filtered<=0; end
        else if (frame_tick) begin
            older_sample<=prev_sample; prev_sample<=buttons_sync;
            filtered<=(filtered & ~stable_sample) | (buttons_sync & stable_sample);
        end
    end
    assign LED={mode==2,mode==3,boss_active,hearts>=5,hearts>=4,hearts>=3,hearts>=2,hearts>=1};
    wire music_pwm;
    riot_music music(.clk(CLK100MHZ),.reset(reset),.mute(mute_sync[1]),
        .mode(mode),.boss_active(boss_active),.shot_sound(shot_sound),.shotgun_selected(shotgun_selected),
        .hit_sound(hit_sound),.hurt_sound(hurt_sound),.pwm(music_pwm));
    // The board's analog pull-up supplies high; the FPGA only drives low.
    assign AUD_PWM = music_pwm ? 1'bz : 1'b0;
    assign AUD_SD = !reset;

    vga_scan scan(.clk(CLK100MHZ),.reset(reset),.scan_x(scan_x),.scan_y(scan_y),
        .visible(visible),.hsync(hs),.vsync(vs),.frame_tick(frame_tick));
    ps2_keyboard keyboard(.clk(CLK100MHZ),.reset(reset),
        .ps2_clk(PS2_CLK),.ps2_data(PS2_DATA),.direction(keyboard_direction),
        .fire(keyboard_fire),.escape(keyboard_escape),
        .action_press(keyboard_press),.aim(keyboard_aim),.choice_press(keyboard_choice),
        .weapon_press(keyboard_weapon));
    riot_core game(.clk(CLK100MHZ),.reset(reset),.return_to_lobby(keyboard_escape),.frame_tick(frame_tick),
        .buttons(controls[3:0]),.fire(controls[4]),.spread(controls[5]),
        .aim(keyboard_aim),.choice(choice),
        .weapon_select(weapon_press_pending | keyboard_weapon | (filtered[3] & ~board_up_previous)),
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
    riot_display display(.clk(CLK100MHZ),.screen_x(scan_x[9:1]),.screen_y(scan_y[9:1]),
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
