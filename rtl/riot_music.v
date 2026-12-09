`timescale 1ns/1ps

module riot_music (
    input wire clk, reset, mute,
    input wire [2:0] mode,
    input wire boss_active,
    input wire shot_sound, hit_sound, hurt_sound, shotgun_selected,
    output reg pwm
);
    // The 100 MHz board clock gives a 48.8 kHz sample rate and 390 kHz PWM.
    // All counters use clock enables in the same clock domain.
    reg [10:0] sample_clock;
    reg [7:0] duty;
    wire sample_tick = &sample_clock;

    localparam [1:0] TITLE=0, BATTLE=1, BOSS=2, SILENT=3;
    wire [1:0] requested_track = mode==0 ? TITLE :
        (mode==1 || mode==4) ? (boss_active ? BOSS : BATTLE) : SILENT;
    reg [1:0] track;
    reg [4:0] song_step;
    reg [12:0] note_age;

    // Four bars per track, eight steps per bar. A step stores two 5-bit note IDs.
    function [79:0] phrase;
        input [3:0] bar;
        begin
            case (bar)
                4'd0: phrase = 80'h88660a16608860079400;
                4'd1: phrase = 80'h80a40a1a6090a2081800;
                4'd2: phrase = 80'h89a60b0ea0a1a6088c00;
                4'd3: phrase = 80'h91220806608960078400;
                4'd4: phrase = 80'h699e38980099a2379600;
                4'd5: phrase = 80'h9122179000811e169400;
                4'd6: phrase = 80'h605e58062098e2580400;
                4'd7: phrase = 80'h80a46a0a6088e0770d80;
                4'd8: phrase = 80'h6980379a236998068403;
                4'd9: phrase = 80'h591a1790018920079400;
                4'd10: phrase = 80'h809a680a4688a0069006;
                4'd11: phrase = 80'h88c0770e0788e60895c7;
                default: phrase = 0;
            endcase
        end
    endfunction

    function [19:0] phase_step;
        input [4:0] note;
        begin
            case (note)
                5'd1: phase_step = 20'd2809; // C3
                5'd2: phase_step = 20'd3153; // D3
                5'd3: phase_step = 20'd3539; // E3
                5'd4: phase_step = 20'd3750; // F3
                5'd5: phase_step = 20'd4209; // G3
                5'd6: phase_step = 20'd4724; // A3
                5'd7: phase_step = 20'd5303; // B3
                5'd8: phase_step = 20'd5618; // C4
                5'd9: phase_step = 20'd6306; // D4
                5'd10: phase_step = 20'd7079; // E4
                5'd11: phase_step = 20'd7500; // F4
                5'd12: phase_step = 20'd8418; // G4
                5'd13: phase_step = 20'd9449; // A4
                5'd14: phase_step = 20'd10606; // B4
                5'd15: phase_step = 20'd11237; // C5
                5'd16: phase_step = 20'd12613; // D5
                5'd17: phase_step = 20'd14157; // E5
                5'd18: phase_step = 20'd14999; // F5
                5'd19: phase_step = 20'd16836; // G5
                5'd20: phase_step = 20'd18898; // A5
                5'd21: phase_step = 20'd21212; // B5
                5'd22: phase_step = 20'd22473; // C6
                5'd23: phase_step = 20'd25226; // D6
                default: phase_step = 0;
            endcase
        end
    endfunction

    wire [79:0] current_bar = phrase({track,song_step[4:3]});
    wire [2:0] beat_index = ~song_step[2:0];
    wire [9:0] notes = current_bar[beat_index*10+:10];
    wire [12:0] step_duration = track==TITLE ? 13'd7168 :
                                 track==BOSS ? 13'd4608 : 13'd5632;
    reg [19:0] melody_phase, bass_phase;
    reg [19:0] melody_step, bass_step;
    reg [12:0] fade_out_start;
    reg [7:0] envelope;
    reg signed [7:0] melody, bass;
    wire signed [8:0] mix = (melody >>> 2) + (bass >>> 3);
    reg signed [16:0] shaped_mix;
    localparam [1:0] NO_EFFECT=0, SHOT=1, HIT=2, HURT=3;
    reg [1:0] pending_effect, playing_effect;
    reg [12:0] effect_remaining;
    reg [19:0] effect_phase, effect_step;
    reg [14:0] noise;
    reg [2:0] noise_clock;
    reg signed [7:0] effect_mix;
    wire signed [7:0] effect_tone = triangle(effect_phase);
    wire signed [7:0] effect_noise = noise[14] ? 8'sd10 : -8'sd10;
    wire signed [7:0] impact = (effect_tone >>> 2) + effect_noise;
    wire signed [7:0] music_mix = shaped_mix[14:7];
    wire signed [7:0] music_under_effect = effect_remaining!=0 ? music_mix >>> 1 : music_mix;
    wire [1:0] incoming_effect = hurt_sound ? HURT : hit_sound ? HIT :
                                 shot_sound ? SHOT : NO_EFFECT;
    wire [1:0] next_effect = incoming_effect > pending_effect ? incoming_effect : pending_effect;

    function signed [7:0] triangle;
        input [19:0] phase;
        reg [6:0] ramp;
        begin
            ramp = phase[19] ? ~phase[18:12] : phase[18:12];
            triangle = $signed({1'b0,ramp}) - 8'sd64;
        end
    endfunction

    always @(posedge clk) begin
        if (reset) begin
            sample_clock <= 0; duty <= 8'd128; pwm <= 0;
            track <= SILENT; song_step <= 0; note_age <= 0;
            melody_phase <= 0; bass_phase <= 0;
            melody_step <= 0; bass_step <= 0;
            fade_out_start <= 0; envelope <= 0;
            melody <= 0; bass <= 0;
            shaped_mix <= 0;
            pending_effect <= NO_EFFECT; playing_effect <= NO_EFFECT;
            effect_remaining <= 0; effect_phase <= 0; effect_step <= 0;
            noise <= 15'h49de; noise_clock <= 0; effect_mix <= 0;
        end else begin
            sample_clock <= sample_clock+1'b1;
            pwm <= sample_clock[7:0]<duty;
            // Register note increments before the phase accumulators.
            melody_step <= phase_step(notes[9:5]);
            bass_step <= phase_step(notes[4:0]);
            fade_out_start <= step_duration-13'd192;
            shaped_mix <= mix * $signed(envelope);
            // Audio events can arrive between samples, including during the game's blanking update.
            pending_effect <= sample_tick ? NO_EFFECT : next_effect;
            if (sample_tick) begin
                if (track!=requested_track) begin
                    track <= requested_track;
                    song_step <= 0; note_age <= 0;
                    melody_phase <= 0; bass_phase <= 0;
                end else begin
                    if (note_age==step_duration-1) begin
                        note_age <= 0;
                        song_step <= song_step+1'b1;
                    end else note_age <= note_age+1'b1;
                    melody_phase <= melody_phase+melody_step;
                    bass_phase <= bass_phase+bass_step;
                end

                // Short attack and release ramps prevent clicks between notes.
                if (note_age<128) envelope <= {1'b0,note_age[6:0]};
                else if (note_age>=fade_out_start && envelope!=0)
                    envelope <= envelope-1'b1;
                else if (note_age<fade_out_start) envelope <= 8'd127;

                melody <= melody_step==0 ? 8'sd0 : triangle(melody_phase);
                bass <= bass_step==0 ? 8'sd0 : triangle(bass_phase);

                noise_clock <= noise_clock+1'b1;
                if (noise_clock==0) noise <= {noise[13:0],noise[14]^noise[13]};
                if (next_effect!=NO_EFFECT &&
                    (effect_remaining==0 || next_effect>playing_effect)) begin
                    playing_effect <= next_effect;
                    effect_phase <= 0;
                    case (next_effect)
                        SHOT: begin
                            effect_remaining <= shotgun_selected ? 13'd2120 : 13'd1320;
                            effect_step <= shotgun_selected ? 20'd5100 : 20'd21000;
                        end
                        HIT:  begin effect_remaining <= 2340; effect_step <= 31500; end
                        HURT: begin effect_remaining <= 4100; effect_step <= 5400; end
                        default: begin effect_remaining <= 0; effect_step <= 0; end
                    endcase
                end else if (effect_remaining!=0) begin
                    effect_remaining <= effect_remaining-1'b1;
                    effect_phase <= effect_phase+effect_step;
                    if (playing_effect==SHOT || playing_effect==HURT) effect_step <= effect_step-1'b1;
                end

                if (effect_remaining==0) effect_mix <= 0;
                else case (playing_effect)
                    SHOT: effect_mix <= effect_remaining<420 ? impact >>> 2 : impact >>> 1;
                    HIT: effect_mix <= effect_remaining<900 ? effect_tone >>> 3 : effect_tone >>> 1;
                    HURT: effect_mix <= effect_remaining<1500 ? effect_tone >>> 2 :
                                       (effect_tone >>> 1) + effect_noise;
                    default: effect_mix <= 0;
                endcase

                if (mute) duty <= 8'd128;
                else if (track==SILENT || track!=requested_track) duty <= 8'd128 + effect_mix;
                else duty <= 8'd128 + music_under_effect + effect_mix;
            end
        end
    end
endmodule
