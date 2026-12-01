//// Domain models and Lustre UI types for sid-to-skode.

import gleam/dict.{type Dict}
import gleam/option.{type Option}

pub type StereoMode {
  StereoHeadphone
  StereoWide
  StereoMono
  StereoCustom(Float, Float, Float)
}

pub type SidWaveform {
  WaveNone
  WaveTriangle
  WaveSawtooth
  WavePulse
  WaveNoise
  WaveSawPulse
  WaveTriPulse
  WaveSawTri
  WaveAllCombos
  WaveCustom(Int)
}

pub type VoiceFrame {
  VoiceFrame(
    freq: Int,
    note_name: String,
    semitone: Int,
    waveform_byte: Int,
    gate: Bool,
    sync: Bool,
    ring_mod: Bool,
    test_bit: Bool,
    adsr: Int,
    attack: Int,
    decay: Int,
    sustain: Int,
    release: Int,
    pulse_width: Int,
    freq_changed: Bool,
    wave_changed: Bool,
    adsr_changed: Bool,
    pulse_changed: Bool,
    gate_triggered: Bool,
  )
}

pub type FilterFrame {
  FilterFrame(
    cutoff: Int,
    res_routing: Int,
    resonance: Int,
    route_v1: Bool,
    route_v2: Bool,
    route_v3: Bool,
    route_ext: Bool,
    mode_str: String,
    volume: Int,
    cutoff_changed: Bool,
    ctrl_changed: Bool,
    mode_changed: Bool,
    vol_changed: Bool,
  )
}

pub type DigiSample {
  DigiSample(slot: Int, rate: Float, length: Int, samples: List(Float))
}

pub type DigiEvent {
  DigiEvent(frame: Int, slot: Int)
}

pub type SidFrame {
  SidFrame(
    frame_index: Int,
    v1: VoiceFrame,
    v2: VoiceFrame,
    v3: VoiceFrame,
    filter: FilterFrame,
  )
}

pub type DumpSong {
  DumpSong(
    title: String,
    author: String,
    copyright: String,
    frames: List(SidFrame),
    frame_dict: Dict(Int, SidFrame),
    frame_count: Int,
    frame_rate: Float,
    digi_samples: List(DigiSample),
    digi_events: List(DigiEvent),
    digi_events_map: Dict(Int, Int),
  )
}

pub type ConversionResult {
  ConversionResult(
    skode_text: String,
    total_steps: Int,
    duration_seconds: Float,
    step_times: Dict(Int, Float),
  )
}

pub type ConversionOptions {
  ConversionOptions(
    stereo: StereoMode,
    dac_crunch: Bool,
    sample_pan: Float,
    use_scenes: Bool,
    use_automation: Bool,
    measure_length: Int,
  )
}

pub type CutoffSweep {
  CutoffSweep(
    start_frame: Int,
    end_frame: Int,
    start_hz: Float,
    end_hz: Float,
    duration: Float,
    auto_id: Int,
  )
}

pub type SidCatalogInfo {
  SidCatalogInfo(
    title: String,
    author: String,
    filename: String,
    source: String,
  )
}

pub type Model {
  Model(
    engine_ready: Bool,
    engine_version: String,
    is_playing: Bool,
    is_paused: Bool,
    is_looping: Bool,
    current_step: Int,
    active_song: Option(DumpSong),
    conversion: Option(ConversionResult),
    is_converting: Bool,
    error_message: Option(String),
    status_text: String,
    active_tab: String,
    catalog_info: Option(SidCatalogInfo),
    stereo_mode: StereoMode,
    voice_pan: #(Float, Float, Float),
    sample_pan: Float,
    master_volume: Int,
    raw_dump_text: String,
    source_description: String,
    hvsc_path: Option(String),
    dac_crunch: Bool,
    use_scenes: Bool,
    use_automation: Bool,
  )
}

pub type Msg {
  EngineStatusChanged(ready: Bool, version: String)
  FileDropped(name: String, data: BitArray)
  DumpTextReady(
    name: String,
    dump_text: String,
    source_desc: String,
    hvsc_path: String,
  )
  PlayClicked
  PauseClicked
  ResumeClicked
  StopClicked
  ToggleLoop
  PlaybackStepChanged(step: Int, total_steps: Int)
  PlaybackEnded
  DownloadSkodeClicked
  ResetClicked
  TabSelected(String)
  PanicClicked
  LoadDemo(url: String, filename: String, title: String, author: String)
  RandomSidClicked
  StereoModeChanged(StereoMode)
  VoicePanChanged(voice: Int, pan: Float)
  MasterVolumeChanged(Int)
  CopySkodeClicked
  ConversionFailed(String)
  ToggleReplClicked
  ToggleDacCrunch
  ToggleUseScenes
  ToggleUseAutomation
  SeekStep(Int)
  AuditionSample(Int)
}
