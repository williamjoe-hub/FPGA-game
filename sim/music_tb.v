`timescale 1ns/1ps
module music_tb;
    reg clk=0, reset=1, mute=0, boss=0, stage=0, shotgun=0;
    reg shot=0, hit=0, hurt=0;
    reg [2:0] mode=0;
    wire pwm;
    always #5 clk=~clk;
    riot_music dut(.clk(clk),.reset(reset),.mute(mute),.mode(mode),
        .boss_active(boss),.second_stage(stage),.shotgun_selected(shotgun),
        .shot_sound(shot),.hit_sound(hit),.hurt_sound(hurt),.pwm(pwm));

    reg result_audible;
    reg [17:0] pause_position;
    // Sample each cue beat and check its pitch, volume and output path.
    task beat(input [4:0] note);
        integer i, peak, amplitude;
        begin
            peak=0;
            if (dut.cue_note!==note) $fatal(1,"Cue note %0d, expected %0d",dut.cue_note,note);
            for (i=0;i<4096;i=i+1) begin
                @(negedge clk);
                if (i>=16) begin
                    amplitude=$signed(dut.cue_mix);
                    if (amplitude<0) amplitude=-amplitude;
                    if (amplitude>peak) peak=amplitude;
                    if (mode==0 && amplitude>8) $fatal(1,"Menu chime too loud");
                    if (note==0 && amplitude!=0) $fatal(1,"Cue retriggered during silence");
                    if ((mode==2 || mode==3) && note!=0 &&
                        dut.effect_remaining==0 && dut.duty!==8'd128)
                        result_audible=1;
                end
            end
            if (note!=0 && peak<3) $fatal(1,"Missing cue note %0d",note);
        end
    endtask

    task result_tail;
        begin
            if (!result_audible) $fatal(1,"Result melody did not reach PWM");
            repeat(16) @(negedge clk);
            repeat(36000) begin
                @(negedge clk);
                if (dut.duty!==128) $fatal(1,"Result cue did not stop");
            end
        end
    endtask

    initial begin
        repeat(4) @(negedge clk);
        reset=0;
        repeat(2048) @(negedge clk);
        if (dut.track!==0 || dut.cue_note!==0) $fatal(1,"Title startup");
        // Speed through complete notes using the existing sample enable.
        force dut.sample_tick=1;
        stage=1; @(negedge clk);
        beat(19); beat(0);
        if (dut.track!==0 || dut.song_step!==1) $fatal(1,"Stage change restarted title music");
        shotgun=1; @(negedge clk);
        beat(13); beat(0);
        mode=1; @(negedge clk);
        if (dut.track!==1) $fatal(1,"Battle track did not start");
        shot=1; @(negedge clk); shot=0;
        if (dut.playing_effect!==1 || dut.effect_remaining!==2120) $fatal(1,"Shotgun effect");
        hit=1; @(negedge clk); hit=0;
        if (dut.playing_effect!==2 || dut.effect_remaining!==2340) $fatal(1,"Hit priority");
        boss=1; @(negedge clk);
        mode=4; @(negedge clk);
        beat(0); beat(17); beat(19); beat(22); beat(0);
        if (dut.track!==2 || dut.song_step!==4) $fatal(1,"Upgrade interrupted boss music");

        mode=1; @(negedge clk);
        pause_position={dut.song_step,dut.note_age};
        mode=5; repeat(6000) @(negedge clk);
        if (dut.duty!==128 || {dut.song_step,dut.note_age}!==pause_position)
            $fatal(1,"Paused music changed position or kept playing");
        mode=1; @(negedge clk);
        if (dut.track!==2 || {dut.song_step,dut.note_age}!==pause_position+1)
            $fatal(1,"Music restarted on resume");
        mode=2; boss=0; result_audible=0; @(negedge clk);
        beat(0); beat(15); beat(17); beat(19); beat(22); beat(22);
        result_tail();

        mode=1; @(negedge clk);
        mode=3; hurt=1; hit=1; result_audible=0; @(negedge clk); hurt=0; hit=0;
        if (dut.playing_effect!==3) $fatal(1,"Fatal hit must retain priority");
        beat(0); beat(10); beat(8); beat(8); beat(6); beat(6);
        result_tail();

        mode=0; @(negedge clk);
        if (dut.track!==0 || dut.cue_note!==0) $fatal(1,"Returning to title played selection cue");
        mute=1; stage=0;
        repeat(4096) begin
            @(negedge clk);
            if (dut.duty!==128) $fatal(1,"Mute failed on menu cue");
        end
        $display("PASS music continuity, stage and weapon cues, upgrade, one-shot results, effects and mute");
        $finish;
    end
endmodule
