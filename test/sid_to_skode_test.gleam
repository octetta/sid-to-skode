import gleam/list
import gleam/string
import gleeunit
import gleeunit/should
import sid_to_skode/converter
import sid_to_skode/dump_parser
import sid_to_skode/types.{StereoHeadphone}
import skode

pub fn main() {
  gleeunit.main()
}

pub fn freq_conversion_test() {
  let hz = converter.freq_to_hz(0x1168)
  // 0x1168 = 4456 * 0.0587285 ≈ 261.69 Hz (Middle C)
  { hz >. 261.0 && hz <. 262.0 }
  |> should.be_true
}

pub fn pulse_cz_conversion_test() {
  // 2048 should be exact 0.0 (50% square)
  let cz_mid = converter.pulse_to_cz(2048)
  cz_mid |> should.equal(0.0)

  // 4095 should be clamped to 0.98
  let cz_max = converter.pulse_to_cz(4095)
  cz_max |> should.equal(0.98)

  // 0 should be clamped to -0.98
  let cz_min = converter.pulse_to_cz(0)
  cz_min |> should.equal(-0.98)
}

pub fn filter_mode_mapping_test() {
  converter.filter_mode_int("Low") |> should.equal(1)
  converter.filter_mode_int("LP") |> should.equal(1)
  converter.filter_mode_int("Hig") |> should.equal(2)
  converter.filter_mode_int("HP") |> should.equal(2)
  converter.filter_mode_int("Bnd") |> should.equal(3)
  converter.filter_mode_int("BP") |> should.equal(3)
  converter.filter_mode_int("L+H") |> should.equal(4)
  converter.filter_mode_int("Not") |> should.equal(4)
  converter.filter_mode_int("LBH") |> should.equal(5)
  converter.filter_mode_int("All") |> should.equal(5)
  converter.filter_mode_int("Off") |> should.equal(0)
  converter.filter_mode_int("Unknown") |> should.equal(0)
}

pub fn filter_cutoff_and_resonance_test() {
  let hz_0 = converter.cutoff_to_hz(0)
  hz_0 |> should.equal(30.0)

  let hz_mid = converter.cutoff_to_hz(1000)
  hz_mid |> should.equal(5830.0)

  let q_0 = converter.res_to_q(0)
  q_0 |> should.equal(0.707)

  let q_15 = converter.res_to_q(15)
  { q_15 >. 7.0 } |> should.be_true
}

pub fn dump_parse_and_convert_test() {
  let sample_dump =
    "| Frame | Freq Note/Abs WF ADSR Pul | Freq Note/Abs WF ADSR Pul | Freq Note/Abs WF ADSR Pul | FCut RC Typ V |
+-------+---------------------------+---------------------------+---------------------------+---------------+
|     0 | AF58  E-7 D8  15 0DFB 180 | 0000  C-0 80  43 0FC4 200 | 03A9  A-1 95  41 099F 180 | 0000 00 Off F |
|     1 | 0303 (F#1 92) 80 .... ... | ....  ... ..  .. .... ... | ....  ... ..  .. .... 196 | .... .. ... . |
|     2 | AF58 (E-7 D8) .. .... ... | ....  ... ..  .. .... ... | ....  ... ..  .. .... 1AC | .... .. ... . |
|     3 | 0303 (F#1 92) 14 .... ... | ....  ... ..  42 0000 ... | ....  ... ..  .. .... 1C2 | .... .. ... . |
"

  let assert Ok(song) = dump_parser.parse_dump(sample_dump, "Test Tune")
  song.frame_count |> should.equal(4)

  let assert Ok(res) = converter.convert_song(song, StereoHeadphone)
  res.total_steps |> should.equal(5)
  res.duration_seconds |> should.equal(0.08)
}

pub fn realtime_filter_automation_test() {
  // Frame 0: Filter off
  // Frame 1: Lowpass filter enabled on Voice 1 (v0), Cutoff 8000 (1024), Res 1
  // Frame 2: Cutoff slid to C000 (1536)
  // Frame 3: Filter turned off
  let filter_dump =
    "| Frame | Freq Note/Abs WF ADSR Pul | Freq Note/Abs WF ADSR Pul | Freq Note/Abs WF ADSR Pul | FCut RC Typ V |
+-------+---------------------------+---------------------------+---------------------------+---------------+
|     0 | AF58  E-7 D8  15 0DFB 180 | 0000  C-0 80  43 0FC4 200 | 03A9  A-1 95  41 099F 180 | 0000 00 Off F |
|     1 | 0303 (F#1 92) 80 .... ... | ....  ... ..  .. .... ... | ....  ... ..  .. .... 196 | 8000 11 Low F |
|     2 | AF58 (E-7 D8) .. .... ... | ....  ... ..  .. .... ... | ....  ... ..  .. .... 1AC | C000 11 Low F |
|     3 | 0303 (F#1 92) 14 .... ... | ....  ... ..  42 0000 ... | ....  ... ..  .. .... 1C2 | 0000 00 Off F |
"

  let assert Ok(song) = dump_parser.parse_dump(filter_dump, "Filter Tune")
  let assert Ok(res) = converter.convert_song(song, StereoHeadphone)

  // Must contain lowercase realtime filter commands
  string.contains(res.skode_text, "j1") |> should.be_true
  string.contains(res.skode_text, "k5969.2") |> should.be_true
  string.contains(res.skode_text, "q1.13") |> should.be_true
  string.contains(res.skode_text, "jd0.7") |> should.be_true
  string.contains(res.skode_text, "k8938.8") |> should.be_true
  string.contains(res.skode_text, "j0") |> should.be_true

  // Must NOT contain immediate-only uppercase filter commands inside pattern steps
  string.contains(res.skode_text, "] x") |> should.be_true
  string.contains(res.skode_text, " J") |> should.be_false
  string.contains(res.skode_text, " K") |> should.be_false
  string.contains(res.skode_text, " Q") |> should.be_false
}

pub fn ring_modulation_and_release_pitch_test() {
  // Voice 1: Frame 0 has WF 15 (RingMod + Triangle + Gate), Freq AF58 (2636.2 Hz)
  // Frame 1: WF 80 (Noise, Gate OFF), Freq 0303 (45.28 Hz)
  // Frame 2: Freq AF58 (2636.2 Hz) while gate is still OFF!
  // Frame 3: WF 14 (RingMod + Triangle, Gate OFF), Freq 0303
  let test_dump =
    "| Frame | Freq Note/Abs WF ADSR Pul | Freq Note/Abs WF ADSR Pul | Freq Note/Abs WF ADSR Pul | FCut RC Typ V |
+-------+---------------------------+---------------------------+---------------------------+---------------+
|     0 | AF58  E-7 D8  15 0DFB 180 | 0000  C-0 80  43 0FC4 200 | 03A9  A-1 95  41 099F 180 | 0000 00 Off F |
|     1 | 0303 (F#1 92) 80 .... ... | ....  ... ..  .. .... ... | ....  ... ..  .. .... 196 | .... .. ... . |
|     2 | AF58 (E-7 D8) .. .... ... | ....  ... ..  .. .... ... | ....  ... ..  .. .... 1AC | .... .. ... . |
|     3 | 0303 (F#1 92) 14 .... ... | ....  ... ..  42 0000 ... | ....  ... ..  .. .... 1C2 | .... .. ... . |
"

  let assert Ok(song) = dump_parser.parse_dump(test_dump, "Hubbard Tune")
  let assert Ok(res) = converter.convert_song(song, StereoHeadphone)

  // Voice 1 uses w300 Ksynth SID triangle without destructive XM audio-multiplication muting
  string.contains(res.skode_text, "w300") |> should.be_true
  string.contains(res.skode_text, "XM") |> should.be_false
  string.contains(res.skode_text, "bc6") |> should.be_true

  // Release pitch modulation: pitch changes even though gate is off!
  string.contains(res.skode_text, "f45.28") |> should.be_true
  string.contains(res.skode_text, "[f42179.28] x2") |> should.be_true
}

pub fn analog_waveforms_and_headroom_test() {
  let test_dump =
    "| Frame | Freq Note/Abs WF ADSR Pul | Freq Note/Abs WF ADSR Pul | Freq Note/Abs WF ADSR Pul | FCut RC Typ V |
+-------+---------------------------+---------------------------+---------------------------+---------------+
|     0 | AF58  E-7 D8  15 0DFB 180 | 0000  C-0 80  43 0FC4 200 | 03A9  A-1 95  21 099F 180 | 0000 00 Off F |
|     1 | 0303 (F#1 92) 80 .... ... | ....  ... ..  .. .... ... | ....  ... ..  .. .... 196 | .... .. ... . |
"
  let assert Ok(song) = dump_parser.parse_dump(test_dump, "Analog Waves")
  let assert Ok(res) = converter.convert_song(song, StereoHeadphone)

  // Header must use dedicated Ksynth-modeled SID waveforms and proper headroom
  string.contains(res.skode_text, "v0 [Voice 1] vt w302 a-8") |> should.be_true
  string.contains(res.skode_text, "v1 [Voice 2] vt w301 a-8") |> should.be_true
  string.contains(res.skode_text, "v2 [Voice 3] vt w300 a-8") |> should.be_true
  string.contains(res.skode_text, "V -8") |> should.be_true
  string.contains(res.skode_text, "k>w300") |> should.be_true
  string.contains(res.skode_text, "k>w301") |> should.be_true
  string.contains(res.skode_text, "k>w302") |> should.be_true

  // Step commands:
  // Voice 1 WF 15 (triangle) -> w300
  string.contains(res.skode_text, "w300") |> should.be_true
  // Voice 2 WF 43 (pulse) -> w302
  string.contains(res.skode_text, "w302") |> should.be_true
  // Voice 3 WF 21 (saw) -> w301
  string.contains(res.skode_text, "w301") |> should.be_true
  // Voice 1 WF 80 (noise) -> w5
  string.contains(res.skode_text, "w5") |> should.be_true
}

pub fn pulse_width_modulation_test() {
  let pwm_dump =
    "| Frame | Freq Note/Abs WF ADSR Pul | Freq Note/Abs WF ADSR Pul | Freq Note/Abs WF ADSR Pul | FCut RC Typ V |
+-------+---------------------------+---------------------------+---------------------------+---------------+
|     0 | AF58  E-7 D8  41 0DFB 180 | 0000  C-0 80  41 0FC4 800 | 03A9  A-1 95  41 099F 180 | 0000 00 Off F |
|     1 | ....  ... ..  .. .... 200 | ....  ... ..  .. .... ... | ....  ... ..  .. .... 196 | .... .. ... . |
"
  let assert Ok(song) = dump_parser.parse_dump(pwm_dump, "PWM Tune")
  let assert Ok(res) = converter.convert_song(song, StereoHeadphone)

  // Voice 0 starts with pulse 0x180 (384) -> CZ ~ -0.8125
  // Frame 1 updates to 0x200 (512) -> CZ -0.75
  // Must contain phase distortion modulation c1,... on pulse wave w16
  string.contains(res.skode_text, "c1,") |> should.be_true
}

pub fn no_vt_in_pattern_steps_test() {
  // Drums and chord changes with active gate
  let drum_dump =
    "| Frame | Freq Note/Abs WF ADSR Pul | Freq Note/Abs WF ADSR Pul | Freq Note/Abs WF ADSR Pul | FCut RC Typ V |
+-------+---------------------------+---------------------------+---------------------------+---------------+
|     0 | 022C  C-1 8C  81 0720 000 | 05C8  F-2 9D  41 0800 05A | 0B90  F-3 A9  41 0500 05A | 0000 00 Off F |
|     1 | 332C (G-5 C3) .. 0820 ... | ....  ... ..  .. .... 0B4 | ....  ... ..  .. .... 0B4 | .... .. ... . |
|     2 | 022C (C-1 8C) .. 0300 ... | ....  ... ..  .. .... 10E | ....  ... ..  .. .... 10E | .... .. ... . |
"
  let assert Ok(song) = dump_parser.parse_dump(drum_dump, "Whittaker Drums")
  let assert Ok(res) = converter.convert_song(song, StereoHeadphone)

  // Pattern steps MUST NOT contain immediate-only 'vt'
  // (e.g. '[vt ...]' causes # 'vt' is immediate-only and cannot be compiled into a pattern step)
  let pattern_lines =
    string.split(res.skode_text, "\n")
    |> list.filter(fn(line) { string.contains(line, "] x") })

  let has_vt_in_steps =
    list.any(pattern_lines, fn(line) { string.contains(line, "vt") })
  has_vt_in_steps |> should.be_false

  // ADSR change while gate is active must trigger 'l1'
  string.contains(res.skode_text, "l1") |> should.be_true
}

pub fn voice_panning_test() {
  let sample_dump =
    "| Frame | Freq Note/Abs WF ADSR Pul | Freq Note/Abs WF ADSR Pul | Freq Note/Abs WF ADSR Pul | FCut RC Typ V |
+-------+---------------------------+---------------------------+---------------------------+---------------+
|     0 | AF58  E-7 D8  15 0DFB 180 | 0000  C-0 80  43 0FC4 200 | 03A9  A-1 95  41 099F 180 | 0000 00 Off F |
"
  let assert Ok(song) = dump_parser.parse_dump(sample_dump, "Pan Tune")

  // Test custom floating-point stereo pan (e.g. v0 p-1.0, v1 p1.0, v2 p0.25)
  let assert Ok(res) =
    converter.convert_song(song, types.StereoCustom(-1.0, 1.0, 0.25))
  string.contains(
    res.skode_text,
    "v0 [Voice 1] vt w302 a-8 t0.004,0.008,0.5,0.012 p-1.00",
  )
  |> should.be_true
  string.contains(
    res.skode_text,
    "v1 [Voice 2] vt w301 a-8 t0.004,0.008,0.5,0.012 p1.00",
  )
  |> should.be_true
  string.contains(
    res.skode_text,
    "v2 [Voice 3] vt w300 a-8 t0.004,0.008,0.5,0.012 p0.25",
  )
  |> should.be_true

  // Test anti-click float formatting and leading zero padding
  converter.format_float(0.004, 3) |> should.equal("0.004")
  converter.format_float(0.012, 3) |> should.equal("0.012")
  converter.format_float(0.5, 2) |> should.equal("0.50")
  converter.format_float(-0.6, 2) |> should.equal("-0.60")
  converter.format_float(0.0, 2) |> should.equal("0.00")

  // Test live commands
  converter.build_voice_pan_command(0, -1.0) |> should.equal("v0 p-1.00")
  converter.build_voice_pan_command(1, 0.75) |> should.equal("v1 p0.75")
  converter.build_voice_pan_command(2, 0.0) |> should.equal("v2 p0.00")
  converter.build_live_stereo_command(types.StereoCustom(-0.5, 0.5, 0.0))
  |> should.equal("v0 p-0.50; v1 p0.50; v2 p0.00")
}

pub fn combo_waveforms_priority_test() {
  // Voice 1: WF 31 (Saw + Tri + Gate) -> w303 (SID Combined Saw+Tri hybrid)
  // Voice 2: WF 61 (Saw + Pulse + Gate) -> w304 (SID Combined Saw+Pulse hybrid)
  // Voice 3: WF 51 (Tri + Pulse + Gate) -> w302 (SID Pulse)
  let dump =
    "| Frame | Freq Note/Abs WF ADSR Pul | Freq Note/Abs WF ADSR Pul | Freq Note/Abs WF ADSR Pul | FCut RC Typ V |
+-------+---------------------------+---------------------------+---------------------------+---------------+
|     0 | AF58  E-7 D8  31 0DFB 180 | 0000  C-0 80  61 0FC4 200 | 03A9  A-1 95  51 099F 180 | 0000 00 Off F |
|     1 | ....  ... ..  71 .... ... | ....  ... ..  .. .... ... | ....  ... ..  .. .... ... | .... .. ... . |
"
  let assert Ok(song) = dump_parser.parse_dump(dump, "Combo Waves")
  let assert Ok(res) = converter.convert_song(song, StereoHeadphone)

  // Must map to dedicated Ksynth-modeled hybrid waveforms
  string.contains(res.skode_text, "w303") |> should.be_true
  string.contains(res.skode_text, "w304") |> should.be_true
}

pub fn repeated_pitch_gate_retrigger_test() {
  // Voice 2 plays C-2 on frame 0, sustains on frame 1, and retriggers C-2 on frame 2
  let dump =
    "| Frame | Freq Note/Abs WF ADSR Pul | Freq Note/Abs WF ADSR Pul | Freq Note/Abs WF ADSR Pul | FCut RC Typ V |
+-------+---------------------------+---------------------------+---------------------------+---------------+
|     0 | ....  ... ..  .. .... ... | 0458  C-2 98  41 0800 388 | ....  ... ..  .. .... ... | .... .. ... . |
|     1 | ....  ... ..  .. .... ... | ....  ... ..  .. .... 3B0 | ....  ... ..  .. .... ... | .... .. ... . |
|     2 | ....  ... ..  .. .... ... | 0458  C-2 98  41 0800 400 | ....  ... ..  .. .... ... | .... .. ... . |
"
  let assert Ok(song) = dump_parser.parse_dump(dump, "Retrigger Bass")
  let assert Ok(res) = converter.convert_song(song, StereoHeadphone)

  // Voice 2 (Track 1) must emit l1 attack at both x0 and x2
  let lines = string.split(res.skode_text, "\n")
  let has_attack_at_0 =
    list.any(lines, fn(line) {
      string.contains(line, "x0") && string.contains(line, "l1")
    })
  let has_attack_at_2 =
    list.any(lines, fn(line) {
      string.contains(line, "x2") && string.contains(line, "l1")
    })

  has_attack_at_0 |> should.be_true
  has_attack_at_2 |> should.be_true
}

pub fn noise_transition_waveform_test() {
  // Voice 1 plays Noise (WF 81) on frame 0, then switches to Saw (WF 21) on frame 1
  let dump =
    "| Frame | Freq Note/Abs WF ADSR Pul | Freq Note/Abs WF ADSR Pul | Freq Note/Abs WF ADSR Pul | FCut RC Typ V |
+-------+---------------------------+---------------------------+---------------------------+---------------+
|     0 | 0800  A-2 95  81 0DFB 180 | ....  ... ..  .. .... ... | ....  ... ..  .. .... ... | 0000 00 Off F |
|     1 | 0800  A-2 95  21 .... ... | ....  ... ..  .. .... ... | ....  ... ..  .. .... ... | .... .. ... . |
"
  let assert Ok(song) = dump_parser.parse_dump(dump, "Noise Transition")
  let assert Ok(res) = converter.convert_song(song, StereoHeadphone)

  // Voice 1 must emit 'w5' for noise with 16x clock, then switch to 'w301' with 1x clock
  string.contains(res.skode_text, "w5") |> should.be_true
  string.contains(res.skode_text, "f1924.42") |> should.be_true
  string.contains(res.skode_text, "w301") |> should.be_true
  string.contains(res.skode_text, "f120.28") |> should.be_true
}

pub fn digi_sample_extraction_and_conversion_test() {
  let dump =
    "| Frame | Freq Note/Abs WF ADSR Pul | Freq Note/Abs WF ADSR Pul | Freq Note/Abs WF ADSR Pul | FCut RC Typ V |
+-------+---------------------------+---------------------------+---------------------------+---------------+
|     0 | 0800  A-2 95  11 0DFB 180 | ....  ... ..  .. .... ... | ....  ... ..  .. .... ... | 0000 00 Off F |
|     1 | 0800  A-2 95  11 .... ... | ....  ... ..  .. .... ... | ....  ... ..  .. .... ... | .... .. ... . |
|     2 | 0800  A-2 95  11 .... ... | ....  ... ..  .. .... ... | ....  ... ..  .. .... ... | .... .. ... . |
|     3 | 0800  A-2 95  11 .... ... | ....  ... ..  .. .... ... | ....  ... ..  .. .... ... | .... .. ... . |
# === C64 PCM DIGI SAMPLES ===
# DIGI_SAMPLE 310 6842 4
# DATA -0.0667 0.3333 -0.2000 0.5000
# === C64 DIGI EVENTS ===
# DIGI_EVENT 2 310
"

  let assert Ok(song) = dump_parser.parse_dump(dump, "Giana Digi Test")
  list.length(song.digi_samples) |> should.equal(1)
  list.length(song.digi_events) |> should.equal(1)

  let assert Ok(res) = converter.convert_song(song, StereoHeadphone)

  // Must contain /D 4096 memory resize and inline float array with /d
  string.contains(res.skode_text, "/D 4096") |> should.be_true
  string.contains(res.skode_text, "/d 310,6842") |> should.be_true

  // Must initialize Voice 3 for digi percussion at nominal -8 dBFS
  string.contains(res.skode_text, "v3 [Digi Percussion] vt a-8 f440")
  |> should.be_true

  // Volume 7 resting DC bias must not produce false -24 dB attenuation on step 0
  string.contains(res.skode_text, "a-24") |> should.be_false

  // Must trigger Voice 3 at step x2 at unity sampler rate f440
  string.contains(res.skode_text, "[v3 w310,1,1 f440 l1] x2") |> should.be_true

  // Must silence v3 in stop macros
  string.contains(res.skode_text, "v3 l0") |> should.be_true

  // Custom sample voice panning must be applied when specified
  let assert Ok(res_pan) =
    converter.convert_song_full(song, StereoHeadphone, True, -0.45)
  string.contains(
    res_pan.skode_text,
    "v3 [Digi Percussion] vt a-8 f440 t0.001,0.001,1.0,0.001 p-0.45",
  )
  |> should.be_true
}

pub fn audition_command_formatting_test() {
  let pan_cmd = converter.build_voice_pan_command(4, 0.25)
  pan_cmd |> should.equal("v4 p0.25")

  let live_cmd = converter.build_live_stereo_command(StereoHeadphone)
  live_cmd |> should.equal("v0 p-0.6; v1 p0.6; v2 p0.0")
}

pub fn hard_sync_polyblep_test() {
  // Voice 2 (SID Voice 2, Skode v1):
  // Frame 0: WF 23 (Saw + Sync + Gate). Voice 1 (Skode v0) is its master!
  // Frame 1: WF 21 (Saw + Gate, Sync OFF). Sync clears!
  let dump =
    "| Frame | Freq Note/Abs WF ADSR Pul | Freq Note/Abs WF ADSR Pul | Freq Note/Abs WF ADSR Pul | FCut RC Typ V |
+-------+---------------------------+---------------------------+---------------------------+---------------+
|     0 | 0458  C-2 98  21 0800 000 | 08B0  C-3 98  23 0800 000 | ....  ... ..  .. .... ... | .... .. ... . |
|     1 | ....  ... ..  .. .... ... | ....  ... ..  21 .... ... | ....  ... ..  .. .... ... | .... .. ... . |
"
  let assert Ok(song) = dump_parser.parse_dump(dump, "Hard Sync Test")
  let assert Ok(res) = converter.convert_song(song, StereoHeadphone)

  // Master voice v0 (Track 0) must emit 'HS 1' to reset v1's phase with PolyBLEP
  let lines = string.split(res.skode_text, "\n")
  let has_hs_on =
    list.any(lines, fn(line) {
      string.contains(line, "HS 1") && string.contains(line, "x0")
    })
  has_hs_on |> should.be_true

  // When sync turns off on frame 1, master voice v0 must emit 'HS-1' to disconnect
  let has_hs_off =
    list.any(lines, fn(line) {
      string.contains(line, "HS-1") && string.contains(line, "x1")
    })
  has_hs_off |> should.be_true

  // AST parse check on generated SID Skode output
  let parsed_ops = skode.parse_ops(res.skode_text)
  { parsed_ops != [] } |> should.be_true
}

pub fn skode_ast_roundtrip_test() {
  skode.version |> should.equal("3.0.0")
  skode.pulp_version |> should.equal("5.0.0")

  let ops = skode.parse_ops("v0 w301 f440 a-8 l1 t0.002,0.008,0.5,0.01 g0 HS 1")
  list.length(ops) |> should.equal(8)

  let src = "v0 n60 l1; [bass] puts; HS 0 1"
  let prog = skode.parse_program(src)
  let printed = skode.program_to_string(prog)
  let reparsed = skode.parse_program(printed)
  reparsed |> should.equal(prog)
}

pub fn stream_and_range_coalesce_test() {
  // Test /SG virtual stream generator emission
  let sg = converter.build_stream_gen(10, 100.0, 500.0, 50.0, 2)
  sg |> should.equal("/SG 10 100.00 500.00 50.00 2")

  // Test /SS stream sequence emission
  let ss = converter.build_stream_seq(11, [261.63, 329.63, 392.00, 523.25])
  ss |> should.equal("/SS 11 261.63 329.63 392.00 523.25")

  // Test build_step_range
  converter.build_step_range("v0 f&10", 5, 5)
  |> should.equal("[v0 f&10] x5")

  converter.build_step_range("v0 f&10", 5, 12)
  |> should.equal("[v0 f&10] 5 12 X:")

  // Test coalesce_step_entries with mixed isolated and consecutive steps
  let entries = [
    #(0, "v0 w301"),
    #(1, "v0 f440"),
    #(2, "v0 f440"),
    #(3, "v0 f440"),
    #(4, "v0 f&10"),
    #(5, "v0 f&10"),
    #(7, "v0 l0"),
  ]
  let coalesced = converter.coalesce_step_entries(entries)
  coalesced
  |> should.equal([
    "[v0 w301] x0",
    "[v0 f440] 1 3 X:",
    "[v0 f&10] 4 5 X:",
    "[v0 l0] x7",
  ])
}

pub fn continuous_filter_automation_sweep_test() {
  // 5 frames:
  // Frame 0: Filter off
  // Frame 1: Lowpass on Voice 1, Cutoff 2000 (256)
  // Frame 2: Cutoff 4000 (512)
  // Frame 3: Cutoff 6000 (768)
  // Frame 4: Cutoff 8000 (1024)
  let sweep_dump =
    "| Frame | Freq Note/Abs WF ADSR Pul | Freq Note/Abs WF ADSR Pul | Freq Note/Abs WF ADSR Pul | FCut RC Typ V |
+-------+---------------------------+---------------------------+---------------------------+---------------+
|     0 | AF58  E-7 D8  15 0DFB 180 | 0000  C-0 80  43 0FC4 200 | 03A9  A-1 95  41 099F 180 | 0000 00 Off F |
|     1 | ....  ... ..  .. .... ... | ....  ... ..  .. .... ... | ....  ... ..  .. .... 196 | 2000 11 Low F |
|     2 | ....  ... ..  .. .... ... | ....  ... ..  .. .... ... | ....  ... ..  .. .... 1AC | 4000 11 Low F |
|     3 | ....  ... ..  .. .... ... | ....  ... ..  .. .... ... | ....  ... ..  .. .... 1C2 | 6000 11 Low F |
|     4 | ....  ... ..  .. .... ... | ....  ... ..  .. .... ... | ....  ... ..  .. .... 1D0 | 8000 11 Low F |
"

  let assert Ok(song) = dump_parser.parse_dump(sweep_dump, "Sweep Tune")
  let sweeps = converter.detect_cutoff_sweeps(song.frames)
  list.length(sweeps) |> should.equal(1)

  let assert [sw, ..] = sweeps
  sw.start_frame |> should.equal(1)
  sw.end_frame |> should.equal(4)
  sw.auto_id |> should.equal(100)

  let opts =
    types.ConversionOptions(
      stereo: StereoHeadphone,
      dac_crunch: True,
      sample_pan: 0.0,
      use_scenes: False,
      use_automation: True,
      measure_length: 32,
    )
  let assert Ok(res) = converter.convert_song_advanced(song, opts)

  // Universal automation profile emission (sk3 v4.2.0)
  string.contains(res.skode_text, "[ param target 1000.0; param dur 0.060; ramp cutoff target in dur linear ] 100 auto!")
  |> should.be_true
  string.contains(res.skode_text, "v0; 3 100 aa")
  |> should.be_true

  // Parameterized 3-arg automation trigger on voice 0
  string.contains(res.skode_text, "v0 as3,")
  |> should.be_true
  string.contains(res.skode_text, ",0.060")
  |> should.be_true

  // AST roundtrip verification
  let parsed = skode.parse_ops(res.skode_text)
  { parsed != [] } |> should.be_true
}

pub fn automation_fallback_on_short_sweep_test() {
  // Only 2 frames of cutoff movement (frame 1 to 2) -> does not meet >= 3 threshold
  let short_dump =
    "| Frame | Freq Note/Abs WF ADSR Pul | Freq Note/Abs WF ADSR Pul | Freq Note/Abs WF ADSR Pul | FCut RC Typ V |
+-------+---------------------------+---------------------------+---------------------------+---------------+
|     0 | AF58  E-7 D8  15 0DFB 180 | 0000  C-0 80  43 0FC4 200 | 03A9  A-1 95  41 099F 180 | 0000 00 Off F |
|     1 | ....  ... ..  .. .... ... | ....  ... ..  .. .... ... | ....  ... ..  .. .... 196 | 2000 11 Low F |
|     2 | ....  ... ..  .. .... ... | ....  ... ..  .. .... ... | ....  ... ..  .. .... 1AC | 4000 11 Low F |
"

  let assert Ok(song) = dump_parser.parse_dump(short_dump, "Short Tune")
  let sweeps = converter.detect_cutoff_sweeps(song.frames)
  list.is_empty(sweeps) |> should.be_true

  let opts =
    types.ConversionOptions(
      stereo: StereoHeadphone,
      dac_crunch: True,
      sample_pan: 0.0,
      use_scenes: False,
      use_automation: True,
      measure_length: 32,
    )
  let assert Ok(res) = converter.convert_song_advanced(song, opts)

  // Falls back gracefully: no auto! definition, uses discrete k updates
  string.contains(res.skode_text, "100 auto!") |> should.be_false
  string.contains(res.skode_text, "k1514.8") |> should.be_true
  string.contains(res.skode_text, "k2999.6") |> should.be_true
}

pub fn measure_slicing_and_scene_deduplication_test() {
  // Test measure slicing and pattern deduplication across two 4-step measures (measure_length = 4)
  // Measure 0 (steps 0..3): Voice 1 plays note AF58 at step 0
  // Measure 1 (steps 4..7): Voice 1 plays the IDENTICAL note AF58 at relative step 0 (global step 4)
  let dedupe_dump =
    "| Frame | Freq Note/Abs WF ADSR Pul | Freq Note/Abs WF ADSR Pul | Freq Note/Abs WF ADSR Pul | FCut RC Typ V |
+-------+---------------------------+---------------------------+---------------------------+---------------+
|     0 | AF58  E-7 D8  15 0DFB 180 | 0000  C-0 80  43 0FC4 200 | 03A9  A-1 95  41 099F 180 | 0000 00 Off F |
|     1 | ....  ... ..  .. .... ... | ....  ... ..  .. .... ... | ....  ... ..  .. .... ... | .... .. ... . |
|     2 | ....  ... ..  .. .... ... | ....  ... ..  .. .... ... | ....  ... ..  .. .... ... | .... .. ... . |
|     3 | ....  ... ..  .. .... ... | ....  ... ..  .. .... ... | ....  ... ..  .. .... ... | .... .. ... . |
|     4 | AF58 (E-7 D8) 15 0DFB 180 | 0000 (C-0 80) 43 0FC4 200 | 03A9 (A-1 95) 41 099F 180 | .... .. ... . |
|     5 | ....  ... ..  .. .... ... | ....  ... ..  .. .... ... | ....  ... ..  .. .... ... | .... .. ... . |
|     6 | ....  ... ..  .. .... ... | ....  ... ..  .. .... ... | ....  ... ..  .. .... ... | .... .. ... . |
|     7 | ....  ... ..  .. .... ... | ....  ... ..  .. .... ... | ....  ... ..  .. .... ... | .... .. ... . |
"

  let assert Ok(song) = dump_parser.parse_dump(dedupe_dump, "Dedupe Tune")
  let opts =
    types.ConversionOptions(
      stereo: StereoHeadphone,
      dac_crunch: True,
      sample_pan: 0.0,
      use_scenes: True,
      use_automation: False,
      measure_length: 4,
    )

  let assert Ok(res) = converter.convert_song_advanced(song, opts)

  // Must contain scene definitions and automated chain
  string.contains(res.skode_text, "scene_define 0") |> should.be_true
  string.contains(res.skode_text, "scene_define 1") |> should.be_true
  string.contains(res.skode_text, "0 1 1 scene_chain") |> should.be_true
  string.contains(res.skode_text, "scene_chain") |> should.be_true

  // Scene transport macros
  string.contains(res.skode_text, "[play]: 0 scene_now;")
  |> should.be_true
  string.contains(res.skode_text, "[stop]: Z0 v0 l0 v1 l0 v2 l0 S-1;")
  |> should.be_true

  // Deduplication: Track 3 (Conductor) has empty pattern in both measure 0 and 1
  // Scene 0 has pattern 3 for conductor, Scene 1 reuses pattern 3 for conductor!
  string.contains(res.skode_text, "( 0 1 2 3 -1 -1 -1 127 ) scene_define 0")
  |> should.be_true
  string.contains(res.skode_text, "( 4 5 6 3 -1 -1 -1 127 ) scene_define 1")
  |> should.be_true

  // AST parse check
  let parsed = skode.parse_ops(res.skode_text)
  { parsed != [] } |> should.be_true
}

pub fn monolithic_fallback_when_scenes_disabled_test() {
  let dump =
    "| Frame | Freq Note/Abs WF ADSR Pul | Freq Note/Abs WF ADSR Pul | Freq Note/Abs WF ADSR Pul | FCut RC Typ V |
+-------+---------------------------+---------------------------+---------------------------+---------------+
|     0 | AF58  E-7 D8  15 0DFB 180 | 0000  C-0 80  43 0FC4 200 | 03A9  A-1 95  41 099F 180 | 0000 00 Off F |
|     1 | ....  ... ..  .. .... ... | ....  ... ..  .. .... ... | ....  ... ..  .. .... ... | .... .. ... . |
"
  let assert Ok(song) = dump_parser.parse_dump(dump, "Mono Fallback")
  let opts =
    types.ConversionOptions(
      stereo: StereoHeadphone,
      dac_crunch: True,
      sample_pan: 0.0,
      use_scenes: False,
      use_automation: False,
      measure_length: 32,
    )

  let assert Ok(res) = converter.convert_song_advanced(song, opts)

  // Emits classic monolithic tracks
  string.contains(res.skode_text, "y0") |> should.be_true
  string.contains(res.skode_text, "y1") |> should.be_true
  string.contains(res.skode_text, "y2") |> should.be_true
  string.contains(res.skode_text, "y3") |> should.be_true
  string.contains(res.skode_text, "y127") |> should.be_true
  string.contains(res.skode_text, "[play]: Z0 Z! (0 1 2 3 127) Z>;")
  |> should.be_true
  string.contains(res.skode_text, "scene_define") |> should.be_false
}
