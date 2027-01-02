use godot::classes::{
    AudioServer, AudioStream, AudioStreamPlaybackPolyphonic, AudioStreamPlayer,
    AudioStreamPolyphonic, FileAccess, Node, ProjectSettings, audio_server::PlaybackType,
    node::InternalMode,
};
use godot::prelude::*;
use kokoro::dsp::{AudioEffect, Biquad, Chorus, Compressor, Delay, Gain, Limiter, Reverb};
use kokoro::engine::{
    AudioObjectId, BankDiagnostic, BankUpdate, ClipDefinition, ConcurrencyMode,
    ConcurrencySettings, EngineConfig, EngineControl, EngineError, EventDefinition,
    EventInstanceId, EventParameters, LatePolicy, LoadMode, LogCode, LogFilter, LoopMode,
    ParameterMapping, PlayOptions, RealizePolicy, SelectionMode, SelectorRequirement,
    SelectorScope, SpatialProfile, SpatialSettings, VoiceGroupBudget, VoiceManagementConfig,
    VoiceParameterTarget, VoicePolicy, create_engine, create_engine_with_voice_management,
};
use kokoro::spatial::{AttenuationModel, SpatialConfig};
use kokoro::types::{AudioConfig, BusId, EmitterId, VoiceHandle};
use std::collections::{HashMap, HashSet};
use std::io::BufWriter;

use crate::audio_event::{AudioBank, AudioEvent};
use crate::audio_stream::MiddlewareAudioStream;
mod convolution;
mod diagnostics;
mod motion;
mod music;
mod programme;
mod rooms;
mod scene;

/// Global Kokoro audio manager (autoload name: `AudioManager`).
///
/// Add this node as an autoload named `AudioManager`:
///
/// ```text
/// [autoload]
/// AudioManager="*res://addons/kokoro/audio_manager.gd"  # or the scene with this node
/// ```
///
/// In the editor, assign `events` and/or `banks`. On `_ready()` the manager
/// creates the Kokoro engine, loads all clips and starts the global output
/// stream. Clips are read through `FileAccess`, so exported projects work as
/// long as the audio files are included in the PCK (for example via
/// `Export -> Resources -> Filters to export non-resource files`).
#[derive(GodotClass)]
#[class(base=Node, init)]
pub struct KokoroAudioManager {
    base: Base<Node>,
    /// Events registered on startup.
    #[export]
    #[init(val = Array::new())]
    pub events: Array<Option<Gd<AudioEvent>>>,
    /// Banks whose events are registered on startup.
    #[export]
    #[init(val = Array::new())]
    pub banks: Array<Option<Gd<AudioBank>>>,
    /// Enable opt-in 0.4 Voice management (virtualization, groups, radius).
    #[export]
    #[init(val = false)]
    pub voice_management_enabled: bool,
    /// Logical Voice capacity (0 uses at least 512 or 4x real slots).
    #[export]
    #[init(val = 0)]
    pub max_logical_voices: i32,
    /// Virtualize voices at or below this estimated gain in dB.
    #[export]
    #[init(val = -60.0)]
    pub virtualize_below_db: f32,
    /// Realize virtual voices at or above this estimated gain in dB.
    #[export]
    #[init(val = -54.0)]
    pub realize_above_db: f32,
    #[export]
    #[init(val = 0.0)]
    pub virtualize_fade_ms: f32,
    #[export]
    #[init(val = 5.0)]
    pub realize_fade_ms: f32,
    #[export]
    #[init(val = 20.0)]
    pub evaluation_interval_ms: f32,
    /// Per-voice effect resident memory budget in bytes (0 = 16 MiB default).
    #[export]
    #[init(val = 0)]
    pub max_effect_memory_bytes: i64,
    /// Parallel arrays describing Voice group budgets.
    #[export]
    #[init(val = PackedInt32Array::default())]
    pub voice_group_ids: PackedInt32Array,
    #[export]
    #[init(val = PackedInt32Array::default())]
    pub voice_group_max_real: PackedInt32Array,
    #[export]
    #[init(val = PackedInt32Array::default())]
    pub voice_group_reserved_real: PackedInt32Array,
    #[export]
    #[init(val = PackedFloat32Array::default())]
    pub voice_group_radii: PackedFloat32Array,
    #[export]
    #[init(val = PackedInt32Array::default())]
    pub voice_group_max_within_radius: PackedInt32Array,
    /// Maximum verbosity at startup. Detailed playback capture is independent.
    #[export(enum = (Off, Error, Warn, Info, Debug, Trace))]
    #[init(val = 2)]
    pub initial_log_level: i32,
    #[export(flags = (Engine, Device, Asset, Bank, Streaming, Mixing, Spatial, Music))]
    #[init(val = 255)]
    pub initial_log_categories: i32,
    #[export]
    #[init(val = true)]
    pub log_to_console: bool,
    log_capture: diagnostics::LogCapture,
    control: Option<EngineControl>,
    player: Option<Gd<AudioStreamPlayer>>,
    stream: Option<Gd<MiddlewareAudioStream>>,
    retired_emitters: Vec<EmitterId>,
}

struct EventData {
    name: String,
    clips: Vec<String>,
    volume: f32,
    pitch: f32,
    looping: bool,
    selection: i32,
    weights: Vec<f32>,
    priority: i32,
    max_instances: u32,
    steal_oldest: bool,
    spatial: bool,
    spatial_profile: i64,
    min_distance: f32,
    max_distance: f32,
    rolloff: f32,
    attenuation_model: i32,
    attenuation_curve: Option<kokoro::spatial::AttenuationCurve>,
    fade_in_ms: f32,
    fade_out_ms: f32,
    volume_randomization: f32,
    pitch_randomization: f32,
    selector_requirements: Vec<Vec<SelectorRequirement>>,
    parameter_mappings: Vec<ParameterMapping>,
    streaming: bool,
    cooldown_ms: f32,
    clip_loop_start_frames: Vec<i32>,
    clip_loop_end_frames: Vec<i32>,
    voice_group: i32,
    below_threshold_policy: i32,
    over_limit_policy: i32,
    on_realize_policy: i32,
    max_virtual_ms: f32,
}

fn spatial_profile(code: i64) -> Option<SpatialProfile> {
    SpatialProfile::from_u8(u8::try_from(code).ok()?)
}

fn play_options(code: i64) -> Option<PlayOptions> {
    let options = PlayOptions::new();
    Some(if code == -1 {
        options
    } else {
        options.with_spatial_profile(spatial_profile(code)?)
    })
}

#[test]
fn profiles_distinguish_event_inheritance_from_auto() {
    assert_eq!(play_options(-1).unwrap().spatial_profile, None);
    assert_eq!(spatial_profile(-1), None);
    for code in 0..=5 {
        let profile = play_options(code).unwrap().spatial_profile.unwrap();
        assert_eq!(profile as i64, code);
    }
    for code in [-2, 6, 256, 1 << 32, i64::MAX] {
        assert!(play_options(code).is_none());
    }
}

fn checked_emitter_id(value: i64) -> Option<EmitterId> {
    u32::try_from(value)
        .ok()
        .filter(|&id| id != 0)
        .map(EmitterId)
}

#[test]
fn emitter_ids_reject_zero_negative_and_truncation() {
    assert_eq!(checked_emitter_id(1), Some(EmitterId(1)));
    assert_eq!(
        checked_emitter_id(u32::MAX as i64),
        Some(EmitterId(u32::MAX))
    );
    for value in [0, -1, -4294967295, 4294967297, i64::MAX] {
        assert_eq!(checked_emitter_id(value), None);
    }
}

fn read_mappings(event: &AudioEvent, issues: &mut Vec<BankDiagnostic>) -> Vec<ParameterMapping> {
    event
        .parameter_mappings
        .iter_shared()
        .enumerate()
        .filter_map(|(i, entry)| {
            let mapping = entry.and_then(|m| m.bind().mapping());
            if mapping.is_none() {
                issues.push(issue(
                    &event.event_name.to_string(),
                    "parameter_mappings",
                    format!("invalid or missing mapping at index {i}"),
                    "Check target, curve, mode and priority",
                ));
            }
            mapping
        })
        .collect()
}

// Gather before loading any clips so missing assets cannot shift condition indices.
fn read_requirements(
    event: &AudioEvent,
    issues: &mut Vec<BankDiagnostic>,
) -> Vec<Vec<SelectorRequirement>> {
    use crate::KokoroSelectorRequirement as Condition;
    let mut clips = vec![Vec::new(); event.clips.len()];
    let mut indices = vec![Vec::new(); clips.len()];
    let mut report = |index: usize, clip: Option<usize>, reason: &str| {
        issues.push(BankDiagnostic {
            clip,
            asset: clip
                .and_then(|i| event.clips.as_slice().get(i))
                .map(ToString::to_string),
            ..issue(
                &event.event_name.to_string(),
                "selector_requirements",
                format!("selector_requirements[{index}]: {reason}"),
                "Check clip index, selector name, value and scope",
            )
        });
    };
    for (i, entry) in event.selector_requirements.iter_shared().enumerate() {
        let Some(entry) = entry else {
            report(i, None, "missing condition");
            continue;
        };
        let row = entry.bind();
        let index = usize::try_from(row.clip_index).ok();
        let Some(clip) = index.filter(|&j| j < clips.len()) else {
            report(i, index, "invalid clip index");
            continue;
        };
        let scope = match row.scope {
            Condition::INHERITED => SelectorScope::Inherited,
            Condition::GLOBAL_ONLY => SelectorScope::GlobalOnly,
            _ => {
                report(i, Some(clip), "invalid selector scope");
                continue;
            }
        };
        clips[clip].push(SelectorRequirement::new(
            row.name.to_string(),
            row.value.to_string(),
            scope,
        ));
        indices[clip].push(i);
    }
    for (clip, conditions) in clips.iter_mut().enumerate() {
        if let Err((index, reason)) = SelectorRequirement::validate_all(conditions) {
            report(indices[clip][index], Some(clip), reason);
            // Publication is already blocked. Avoid reporting the same error twice.
            conditions.clear();
        }
    }
    clips
}

fn issue(
    name: &str,
    field: &'static str,
    reason: impl ToString,
    suggestion: &'static str,
) -> BankDiagnostic {
    BankDiagnostic {
        warning: false,
        event: Some(name.to_owned()),
        clip: None,
        asset: None,
        field,
        reason: reason.to_string(),
        suggestion,
    }
}

fn issue_row(d: &BankDiagnostic) -> VarDictionary {
    let mut row = VarDictionary::new();
    row.set("severity", if d.warning { "warning" } else { "error" });
    row.set("diagnostic_code", d.diagnostic_code() as i64);
    row.set("field", d.field);
    row.set("reason", d.reason.as_str());
    row.set("suggestion", d.suggestion);
    if let Some(name) = &d.event {
        row.set("event", name.as_str());
    }
    if let Some(i) = d.clip {
        row.set("clip", i as i64);
    }
    if let Some(path) = &d.asset {
        row.set("asset", path.as_str());
    }
    row
}

fn event_field(field: &'static str) -> &'static str {
    match field {
        "name" => "event_name",
        "selection" => "selection_mode",
        "weight" => "clip_weights",
        "asset" => "clips",
        "loop_start_frames" => "clip_loop_start_frames",
        "loop_end_frames" => "clip_loop_end_frames",
        "over_limit" => "over_limit_policy",
        "parameter_mappings.parameter"
        | "parameter_mappings.input"
        | "parameter_mappings.output" => "parameter_mappings",
        other => other,
    }
}

#[godot_api]
impl INode for KokoroAudioManager {
    fn ready(&mut self) {
        self.start();
    }

    fn process(&mut self, _delta: f64) {
        if let Some(control) = &self.control {
            control.maintain();
            control.dispatch_traces(256);
            self.log_capture.process(control, self.log_to_console, 32);
            while let Some(emitter) = self.retired_emitters.last().copied() {
                match control.destroy_emitter(emitter) {
                    Err(kokoro::engine::EngineError::CommandQueueFull) => break,
                    _ => {
                        self.retired_emitters.pop();
                    }
                }
            }
        }
    }

    fn exit_tree(&mut self) {
        self.release_runtime();
    }
}

#[godot_api]
impl KokoroAudioManager {
    #[constant]
    pub const MAX_PROPAGATION_LAYERS: i32 = kokoro::spatial::rooms::MAX_LAYERS as i32;
    #[constant]
    pub const LOG_OFF: i32 = kokoro::engine::LogLevel::Off as i32;
    #[constant]
    pub const LOG_ERROR: i32 = kokoro::engine::LogLevel::Error as i32;
    #[constant]
    pub const LOG_WARN: i32 = kokoro::engine::LogLevel::Warn as i32;
    #[constant]
    pub const LOG_INFO: i32 = kokoro::engine::LogLevel::Info as i32;
    #[constant]
    pub const LOG_DEBUG: i32 = kokoro::engine::LogLevel::Debug as i32;
    #[constant]
    pub const LOG_TRACE: i32 = kokoro::engine::LogLevel::Trace as i32;
    #[constant]
    pub const LOG_ENGINE: i32 = kokoro::engine::LogCategory::Engine as i32;
    #[constant]
    pub const LOG_DEVICE: i32 = kokoro::engine::LogCategory::Device as i32;
    #[constant]
    pub const LOG_ASSET: i32 = kokoro::engine::LogCategory::Asset as i32;
    #[constant]
    pub const LOG_BANK: i32 = kokoro::engine::LogCategory::Bank as i32;
    #[constant]
    pub const LOG_STREAMING: i32 = kokoro::engine::LogCategory::Streaming as i32;
    #[constant]
    pub const LOG_MIXING: i32 = kokoro::engine::LogCategory::Mixing as i32;
    #[constant]
    pub const LOG_SPATIAL: i32 = kokoro::engine::LogCategory::Spatial as i32;
    #[constant]
    pub const LOG_MUSIC: i32 = kokoro::engine::LogCategory::Music as i32;
    #[constant]
    pub const LOG_ALL: i32 = LogFilter::ALL as i32;

    /// Start a fresh runtime after shutdown. Already running managers are unchanged.
    /// Call before new emitters enter the tree. Handles from a prior run are invalid.
    #[func]
    fn start(&mut self) -> bool {
        if self.control.is_some() {
            return true;
        }
        if !self.base().is_inside_tree() {
            return false;
        }
        let mix_rate = AudioServer::singleton().get_mix_rate();
        let sample_rate = if mix_rate.is_finite() && mix_rate >= 8_000.0 {
            mix_rate.round() as u32
        } else {
            48_000
        };
        let audio = AudioConfig {
            sample_rate,
            channels: 2,
            max_block_size: 512,
        };
        let mut config = EngineConfig::new(audio);
        let Some(filter) = LogFilter::new(
            self.initial_log_level as u32,
            self.initial_log_categories as u32,
        ) else {
            godot_error!("Kokoro: invalid log filter");
            return false;
        };
        config.log_filter = filter;
        config.max_voices = 128;
        config.max_buses = 64;
        if self.max_effect_memory_bytes != 0 {
            let Ok(bytes) = usize::try_from(self.max_effect_memory_bytes) else {
                godot_error!("Kokoro: invalid effect memory budget");
                return false;
            };
            config.max_effect_memory_bytes = bytes;
        }

        let voice_management = if self.voice_management_enabled {
            let real = config.max_voices;
            match self.build_voice_management(real) {
                Some(management) => Some(management),
                None => return false,
            }
        } else {
            None
        };
        let created = match voice_management {
            Some(management) => create_engine_with_voice_management(config, management),
            None => create_engine(config),
        };
        let (control, renderer) = match created {
            Ok(pair) => pair,
            Err(err) => {
                godot_error!("Kokoro: failed to create engine: {err}");
                return false;
            }
        };

        // Complete the bank transaction before exposing a playback to AudioServer.
        self.control = Some(control);
        if !self.register_all_events() {
            self.release_runtime();
            return false;
        }

        let mut stream = MiddlewareAudioStream::new_gd();
        stream.bind_mut().install(renderer);

        // The native single-slot playback answers player queries on the main
        // thread. Only the audio thread calls the nested Rust playback while
        // mixing. A get_playback_position() on the Rust object itself would
        // conflict with godot-rust's exclusive _mix borrow before entering Rust.
        let mut output = AudioStreamPolyphonic::new_gd();
        output.set_polyphony(1);
        let mut player = AudioStreamPlayer::new_alloc();
        player.set_playback_type(PlaybackType::STREAM);
        player.set_stream(&output);
        self.base_mut()
            .add_child_ex(&player)
            .internal(InternalMode::BACK)
            .done();
        player.play();

        let started = player
            .get_stream_playback()
            .and_then(|playback| playback.try_cast::<AudioStreamPlaybackPolyphonic>().ok())
            .is_some_and(|mut playback| {
                playback
                    .play_stream_ex(&stream)
                    .playback_type(PlaybackType::STREAM)
                    .done()
                    != i64::from(AudioStreamPlaybackPolyphonic::INVALID_ID)
            });
        self.player = Some(player);
        self.stream = Some(stream);
        if !started {
            if let Some(c) = &self.control {
                c.report_diagnostic(
                    LogCode::DeviceFailed,
                    "AudioServer",
                    "output",
                    None,
                    "failed to start output stream",
                );
            }
            self.release_runtime();
            return false;
        }
        true
    }

    /// Plays an event by name and returns a voice handle (`0` on failure).
    #[func]
    fn play_event(&self, name: GString, #[opt(default = -1)] profile: i64) -> i64 {
        let (Some(control), Some(options)) = (&self.control, play_options(profile)) else {
            return 0;
        };
        match control.play_event_with(&name.to_string(), options) {
            Ok(handle) => handle.raw() as i64,
            Err(err) => {
                self.report_error(&format!("play_event('{name}')"), &err);
                0
            }
        }
    }

    fn attach_voice_effect(&self, voice: i64, effect: Box<dyn AudioEffect>) -> bool {
        let Some(control) = &self.control else {
            return false;
        };
        match control.add_voice_effect(VoiceHandle(voice.max(0) as u64), effect) {
            Ok(()) => true,
            Err(err) => {
                self.report_error("add voice effect", &err);
                false
            }
        }
    }

    /// Adds a Gain effect to a specific voice.
    #[func]
    fn add_voice_gain_effect(&self, voice: i64, gain: f32) -> bool {
        self.attach_voice_effect(voice, Box::new(Gain::new(gain)))
    }

    /// Adds a low-pass Biquad effect to a specific voice.
    #[func]
    fn add_voice_lowpass_effect(&self, voice: i64, frequency: f32, q: f32) -> bool {
        self.attach_voice_effect(voice, Box::new(Biquad::low_pass(frequency, q)))
    }

    /// Adds a high-pass Biquad effect to a specific voice.
    #[func]
    fn add_voice_highpass_effect(&self, voice: i64, frequency: f32, q: f32) -> bool {
        self.attach_voice_effect(voice, Box::new(Biquad::high_pass(frequency, q)))
    }

    /// Adds a Delay effect to a specific voice.
    #[func]
    fn add_voice_delay_effect(&self, voice: i64, delay_ms: f32, feedback: f32, mix: f32) -> bool {
        self.attach_voice_effect(voice, Box::new(Delay::new(delay_ms, feedback, mix)))
    }

    /// Adds a Limiter effect to a specific voice.
    #[func]
    fn add_voice_limiter_effect(&self, voice: i64, threshold: f32) -> bool {
        self.attach_voice_effect(voice, Box::new(Limiter::new(threshold)))
    }

    /// Adds a Compressor effect to a specific voice.
    #[func]
    fn add_voice_compressor_effect(
        &self,
        voice: i64,
        threshold_db: f32,
        ratio: f32,
        attack_ms: f32,
        release_ms: f32,
    ) -> bool {
        self.attach_voice_effect(
            voice,
            Box::new(Compressor::new(threshold_db, ratio, attack_ms, release_ms)),
        )
    }

    /// Adds a Reverb effect to a specific voice.
    #[func]
    fn add_voice_reverb_effect(
        &self,
        voice: i64,
        room_size: f32,
        damping: f32,
        wet: f32,
        dry: f32,
        width: f32,
    ) -> bool {
        self.attach_voice_effect(
            voice,
            Box::new(
                Reverb::new(room_size, damping, wet)
                    .with_dry(dry)
                    .with_width(width),
            ),
        )
    }

    /// Adds a Chorus effect to a specific voice.
    #[func]
    fn add_voice_chorus_effect(
        &self,
        voice: i64,
        rate_hz: f32,
        depth_ms: f32,
        delay_ms: f32,
        mix: f32,
    ) -> bool {
        self.attach_voice_effect(
            voice,
            Box::new(Chorus::new(rate_hz, depth_ms, delay_ms, mix)),
        )
    }

    /// Plays an event at a fixed 3D world position.
    #[func]
    fn play_event_at(
        &self,
        name: GString,
        position: Vector3,
        #[opt(default = -1)] profile: i64,
    ) -> i64 {
        let (Some(control), Some(options)) = (&self.control, play_options(profile)) else {
            return 0;
        };
        let options = options.at_position(position.to_array());
        match control.play_event_with(&name.to_string(), options) {
            Ok(handle) => handle.raw() as i64,
            Err(err) => {
                self.report_error(&format!("play_event_at('{name}')"), &err);
                0
            }
        }
    }

    /// Seeks a streaming voice to a position in seconds from its source start.
    #[func]
    fn seek_voice(&self, voice: i64, position_seconds: f32) -> bool {
        let Some(control) = &self.control else {
            return false;
        };
        match control.seek_voice(VoiceHandle(voice.max(0) as u64), position_seconds) {
            Ok(()) => true,
            Err(err) => {
                self.report_error("seek_voice", &err);
                false
            }
        }
    }

    /// Schedules an event to start at an absolute sample position.
    #[func]
    fn schedule_event(
        &self,
        name: GString,
        at_sample: i64,
        #[opt(default = -1)] profile: i64,
    ) -> i64 {
        let (Some(control), Some(options)) = (&self.control, play_options(profile)) else {
            return 0;
        };
        match control.schedule_event_with(&name.to_string(), at_sample.max(0) as u64, options) {
            Ok(handle) => handle.raw() as i64,
            Err(err) => {
                self.report_error(&format!("schedule_event('{name}')"), &err);
                0
            }
        }
    }

    /// Policy: 0 immediate, 1 skip, 2 decoded catch-up, 3 next grid.
    #[func]
    fn schedule_event_with_policy(
        &self,
        name: GString,
        at_sample: i64,
        policy: i32,
        grid: i64,
        #[opt(default = -1)] profile: i64,
    ) -> i64 {
        let (Some(c), Some(options)) = (&self.control, play_options(profile)) else {
            return 0;
        };
        let Some(late) = u32::try_from(policy)
            .ok()
            .and_then(|code| LatePolicy::from_code(code, grid.max(0) as u64))
        else {
            self.host_error("schedule", "invalid late policy or grid");
            return 0;
        };
        match c.schedule_event_with_policy(
            &name.to_string(),
            at_sample.max(0) as u64,
            options,
            late,
        ) {
            Ok(h) => h.raw() as i64,
            Err(e) => {
                self.report_error("schedule_event_with_policy", &e);
                0
            }
        }
    }

    /// Plays an event attached to a spatial emitter previously created with
    /// [`AudioManager::create_emitter`].
    #[func]
    pub(crate) fn play_event_from_emitter(
        &self,
        name: GString,
        emitter_id: i64,
        #[opt(default = -1)] profile: i64,
    ) -> i64 {
        let (Some(control), Some(options)) = (&self.control, play_options(profile)) else {
            return 0;
        };
        let Some(id) = checked_emitter_id(emitter_id) else {
            self.host_error("emitter", &format!("invalid emitter id: {emitter_id}"));
            return 0;
        };
        let options = options.on_emitter(id);
        match control.play_event_with(&name.to_string(), options) {
            Ok(handle) => handle.raw() as i64,
            Err(err) => {
                self.report_error(&format!("play_event_from_emitter('{name}')"), &err);
                0
            }
        }
    }

    /// Replace a live voice's spatial preference. Omit the profile to inherit the event again.
    #[func]
    fn set_voice_spatial_profile(&self, voice: i64, #[opt(default = -1)] profile: i64) -> bool {
        let (Some(control), Some(options)) = (&self.control, play_options(profile)) else {
            return false;
        };
        voice > 0
            && self.report(
                "set_voice_spatial_profile",
                control
                    .set_voice_spatial_profile(VoiceHandle(voice as u64), options.spatial_profile),
            )
    }

    /// Stops a voice with its event's default fade-out.
    #[func]
    fn stop(&self, voice: i64) {
        if let Some(control) = &self.control {
            self.report("stop", control.stop(VoiceHandle(voice.max(0) as u64)));
        }
    }

    /// Retryable alternatives for callers that must observe queue backpressure.
    #[func]
    fn try_stop(&self, voice: i64) -> bool {
        self.control
            .as_ref()
            .is_some_and(|c| voice > 0 && c.stop(VoiceHandle(voice as u64)).is_ok())
    }
    #[func]
    fn try_stop_all(&self) -> bool {
        self.control.as_ref().is_some_and(|c| c.stop_all().is_ok())
    }

    /// Stops a voice with a custom fade-out time in milliseconds.
    #[func]
    fn stop_with_fade(&self, voice: i64, fade_ms: f32) {
        if let Some(control) = &self.control
            && let Err(err) = control.stop_with_fade(VoiceHandle(voice.max(0) as u64), fade_ms)
        {
            self.report_error("stop_with_fade", &err);
        }
    }

    /// Stops all active voices.
    #[func]
    fn stop_all(&self) {
        if let Some(control) = &self.control {
            self.report("stop_all", control.stop_all());
        }
    }

    /// Pauses a voice.
    #[func]
    fn pause(&self, voice: i64) {
        if let Some(control) = &self.control {
            self.report("pause", control.pause(VoiceHandle(voice.max(0) as u64)));
        }
    }

    /// Resumes a paused voice.
    #[func]
    fn resume(&self, voice: i64) {
        if let Some(control) = &self.control {
            self.report("resume", control.resume(VoiceHandle(voice.max(0) as u64)));
        }
    }

    /// Sets a voice's user volume.
    #[func]
    fn set_voice_volume(&self, voice: i64, volume: f32) {
        if let Some(control) = &self.control {
            self.report(
                "set_voice_volume",
                control.set_voice_volume(VoiceHandle(voice.max(0) as u64), volume),
            );
        }
    }

    /// Forces a voice virtual (`true`) or returns it to normal realization policy.
    #[func]
    fn set_voice_virtual(&self, voice: i64, virtualized: bool) -> bool {
        self.control.as_ref().is_some_and(|control| {
            self.report(
                "set_voice_virtual",
                control.set_voice_virtual(VoiceHandle(voice.max(0) as u64), virtualized),
            )
        })
    }

    /// Requests virtualization of a looping voice.
    #[func]
    fn virtualize_voice(&self, voice: i64) -> bool {
        self.set_voice_virtual(voice, true)
    }

    /// Clears forced virtualization and requests realization when eligible.
    #[func]
    fn realize_voice(&self, voice: i64) -> bool {
        self.set_voice_virtual(voice, false)
    }

    /// Returns the active Voice management creation policy.
    #[func]
    fn voice_management_config(&self) -> VarDictionary {
        let mut dict = VarDictionary::new();
        dict.set("enabled", false);
        let Some(control) = &self.control else {
            return dict;
        };
        dict.set(
            "resident_effect_bytes_max",
            control.config().max_effect_memory_bytes as i64,
        );
        let Some(config) = control.voice_management_config() else {
            return dict;
        };
        dict.set("enabled", true);
        dict.set("max_logical_voices", config.max_logical_voices as i64);
        dict.set("virtualize_below_db", config.virtualize_below_db);
        dict.set("realize_above_db", config.realize_above_db);
        dict.set("virtualize_fade_ms", config.virtualize_fade_ms);
        dict.set("realize_fade_ms", config.realize_fade_ms);
        dict.set("evaluation_interval_ms", config.evaluation_interval_ms);
        dict.set("group_count", config.groups.len() as i64);
        dict.set("radius_buckets", config.radius_buckets as i64);
        dict.set(
            "radius_bucket_capacity",
            config.radius_bucket_capacity as i64,
        );
        dict.set("max_radius_checks", config.max_radius_checks as i64);
        dict
    }

    /// Sets a voice's pitch multiplier.
    #[func]
    fn set_voice_pitch(&self, voice: i64, pitch: f32) {
        if let Some(control) = &self.control {
            self.report(
                "set_voice_pitch",
                control.set_voice_pitch(VoiceHandle(voice.max(0) as u64), pitch),
            );
        }
    }

    /// Moves a voice to a fixed world-space position.
    #[func]
    fn set_voice_position(&self, voice: i64, position: Vector3) {
        if let Some(control) = &self.control {
            self.report(
                "set_voice_position",
                control.set_voice_position(
                    VoiceHandle(voice.max(0) as u64),
                    [position.x, position.y, position.z],
                ),
            );
        }
    }

    /// Sets a bus's volume by name. The bus is created on demand.
    #[func]
    fn set_bus_volume(&self, bus: GString, volume: f32) {
        let name = bus.to_string();
        let Some(bus_id) = self.ensure_bus(&name) else {
            return;
        };
        if let Some(control) = &self.control
            && let Err(err) = control.set_bus_volume(bus_id, volume)
        {
            self.report_error(&format!("set_bus_volume('{name}')"), &err);
        }
    }

    /// Mutes or unmutes a bus by name.
    #[func]
    fn set_bus_mute(&self, bus: GString, muted: bool) {
        let name = bus.to_string();
        let Some(bus_id) = self.ensure_bus(&name) else {
            return;
        };
        if let Some(control) = &self.control {
            self.report("set_bus_mute", control.set_bus_mute(bus_id, muted));
        }
    }

    /// Solos or unsolos a bus by name.
    #[func]
    fn set_bus_solo(&self, bus: GString, solo: bool) {
        let name = bus.to_string();
        let Some(bus_id) = self.ensure_bus(&name) else {
            return;
        };
        if let Some(control) = &self.control {
            self.report("set_bus_solo", control.set_bus_solo(bus_id, solo));
        }
    }

    /// Adds or updates a post-fader send between two buses by name.
    ///
    /// Return routing must be acyclic; both names are created on demand.
    #[func]
    fn set_bus_send(&self, source: GString, target: GString, gain: f32) {
        let source_name = source.to_string();
        let target_name = target.to_string();
        let Some(target_id) = self.ensure_bus(&target_name) else {
            return;
        };
        let Some(source_id) = self.ensure_bus(&source_name) else {
            return;
        };
        if let Some(control) = &self.control
            && let Err(err) = control.set_bus_send(source_id, target_id, gain)
        {
            self.report_error(
                &format!("set_bus_send('{source_name}', '{target_name}')"),
                &err,
            );
        }
    }

    /// Saves the current bus volumes/mute/solo and send gains as a named snapshot.
    #[func]
    fn save_snapshot(&self, name: GString) {
        if let Some(control) = &self.control
            && let Err(err) = control.save_snapshot(&name.to_string())
        {
            self.report_error(&format!("save_snapshot('{name}')"), &err);
        }
    }

    /// Applies a previously saved snapshot by name.
    #[func]
    fn apply_snapshot(&self, name: GString) {
        if let Some(control) = &self.control
            && let Err(err) = control.apply_snapshot(&name.to_string())
        {
            self.report_error(&format!("apply_snapshot('{name}')"), &err);
        }
    }

    /// Removes a saved snapshot by name.
    #[func]
    fn remove_snapshot(&self, name: GString) {
        if let Some(control) = &self.control {
            control.remove_snapshot(&name.to_string());
        }
    }

    /// Sets a global parameter value.
    #[func]
    fn set_parameter(&self, name: GString, value: f32) -> bool {
        self.control.as_ref().is_some_and(|control| {
            self.report(
                "set_parameter",
                control.set_parameter(&name.to_string(), value),
            )
        })
    }

    /// Set the global selector for subsequent submissions.
    #[func]
    fn set_selector(&self, name: GString, value: GString) -> bool {
        self.control.as_ref().is_some_and(|c| {
            self.report(
                "set_selector",
                c.set_selector(&name.to_string(), &value.to_string()),
            )
        })
    }

    #[func]
    fn clear_selector(&self, name: GString) -> bool {
        self.control
            .as_ref()
            .is_some_and(|c| self.report("clear_selector", c.clear_selector(&name.to_string())))
    }

    /// Allocates a new spatial emitter id.
    #[func]
    fn create_emitter(&self) -> i64 {
        self.try_create_emitter().unwrap_or_else(|err| {
            self.report_error("create_emitter", &err);
            0
        })
    }

    /// Automatic nodes can retry a busy emitter pool without logging every frame.
    pub(crate) fn try_create_emitter(&self) -> Result<i64, EngineError> {
        let Some(control) = &self.control else {
            return Ok(0);
        };
        control.create_emitter().map(|id| i64::from(id.0))
    }

    /// Releases an emitter owned by a scene node.
    #[func]
    pub(crate) fn destroy_emitter(&mut self, emitter: i64) {
        let Some(emitter) = checked_emitter_id(emitter) else {
            self.host_error("emitter", &format!("invalid emitter id: {emitter}"));
            return;
        };
        if let Some(control) = &self.control {
            match control.destroy_emitter(emitter) {
                Err(kokoro::engine::EngineError::CommandQueueFull) => {
                    self.retired_emitters.push(emitter)
                }
                Err(err) => self.report_error("destroy_emitter", &err),
                Ok(()) => {}
            }
        }
    }

    /// Publish all changed emitter positions for one simulation tick as a
    /// single command. Validation and coalescing happen on the control thread.
    #[func]
    fn set_emitter_positions(
        &self,
        emitters: PackedInt64Array,
        positions: PackedVector3Array,
    ) -> bool {
        let Some(control) = &self.control else {
            return false;
        };
        let ids = emitters.as_slice();
        if ids.len() != positions.len()
            || ids.len() > control.config().max_emitters
            || ids.iter().any(|&id| checked_emitter_id(id).is_none())
        {
            return false;
        }
        let updates = ids
            .iter()
            .zip(positions.as_slice())
            .map(|(&id, p)| (EmitterId(id as u32), [p.x, p.y, p.z]));
        control.set_emitter_positions(updates).is_ok()
    }

    /// Updates an emitter's world-space position.
    #[func]
    pub(crate) fn set_emitter_position(&self, emitter: i64, position: Vector3) {
        let Some(emitter) = checked_emitter_id(emitter) else {
            self.host_error("emitter", &format!("invalid emitter id: {emitter}"));
            return;
        };
        if let Some(control) = &self.control {
            self.report(
                "set_emitter_position",
                control.set_emitter_position(emitter, [position.x, position.y, position.z]),
            );
        }
    }

    /// Updates the listener pose (used for spatialization).
    #[func]
    pub(crate) fn set_listener(&self, position: Vector3, forward: Vector3, up: Vector3) {
        if let Some(control) = &self.control {
            self.report(
                "set_listener",
                control.set_listener_pose(
                    [position.x, position.y, position.z],
                    [forward.x, forward.y, forward.z],
                    [up.x, up.y, up.z],
                ),
            );
        }
    }

    /// Current audio clock in seconds.
    #[func]
    fn audio_time_seconds(&self) -> f64 {
        self.control
            .as_ref()
            .map(|control| control.audio_time_seconds())
            .unwrap_or(0.0)
    }

    /// Returns a dictionary with runtime statistics for debug overlays.
    #[func]
    fn stats(&self) -> VarDictionary {
        let mut dict = VarDictionary::new();
        let Some(control) = &self.control else {
            return dict;
        };
        let stats = control.stats();
        let diagnostics = control.voice_management_diagnostics();
        let ears = control.binaural_stats();
        dict.set("binaural_voice_limit", i64::from(ears.voice_limit));
        dict.set("binaural_target_percent", i64::from(ears.target_percent));
        dict.set(
            "binaural_render_percent",
            f64::from(ears.render_permille) / 10.,
        );
        dict.set("active_voices", stats.active_voices as i64);
        dict.set("scheduled_voices", stats.scheduled_voices as i64);
        dict.set("late_plays", stats.late_plays as i64);
        dict.set("block_number", stats.block_number as i64);
        dict.set(
            "voice_management",
            control.voice_management_config().is_some(),
        );
        dict.set("real_voices", diagnostics.real_voices as i64);
        dict.set("virtual_voices", diagnostics.virtual_voices as i64);
        dict.set("peak_real_voices", diagnostics.peak_real_voices as i64);
        dict.set(
            "peak_virtual_voices",
            diagnostics.peak_virtual_voices as i64,
        );
        dict.set("virtualizations", diagnostics.virtualizations as i64);
        dict.set("realizations", diagnostics.realizations as i64);
        dict.set("radius_checks", diagnostics.radius_checks as i64);
        dict.set("radius_deferred", diagnostics.radius_deferred as i64);
        dict.set(
            "radius_bucket_overflows",
            diagnostics.radius_bucket_overflows as i64,
        );
        dict.set("source_frames_read", diagnostics.source_frames_read as i64);
        dict.set(
            "rendered_voice_blocks",
            diagnostics.rendered_voice_blocks as i64,
        );
        dict.set("dsp_calls", diagnostics.dsp_calls as i64);
        dict.set(
            "resident_effect_bytes",
            diagnostics.resident_effect_bytes as i64,
        );
        dict.set("paused_voices", diagnostics.paused_voices as i64);
        dict.set("draining_voices", diagnostics.draining_voices as i64);
        dict.set("preparing_streams", diagnostics.preparing_streams as i64);
        let (sessions, bytes) = control.stream_usage();
        dict.set("stream_sessions", sessions as i64);
        dict.set("stream_buffer_bytes", bytes as i64);
        dict.set("peak_voices", stats.peak_voices as i64);
        dict.set("total_plays", stats.total_plays as i64);
        dict.set("completed_voices", stats.completed_voices as i64);
        dict.set("stolen_voices", stats.stolen_voices as i64);
        dict.set("rejected_plays", stats.rejected_plays as i64);
        dict.set("dropped_commands", stats.dropped_commands as i64);
        dict.set("dropped_notifications", stats.dropped_notifications as i64);
        dict.set("stream_underruns", stats.stream_underruns as i64);
        dict.set("commands_processed", stats.commands_processed as i64);
        dict.set("pending_commands", stats.pending_commands as i64);
        dict.set("sample_rate", control.audio_config().sample_rate as i64);
        dict.set("sample_position", stats.sample_position as i64);
        dict.set("audio_time_seconds", stats.audio_time_seconds);
        let (lufs, peak) = control.master_levels();
        dict.set("momentary_lufs", lufs);
        dict.set("true_peak", peak);
        dict.set("master_peak", stats.master_peak as f64);
        dict
    }

    /// Adds a smoothed linear gain effect to a bus.
    #[func]
    fn add_gain_effect(&self, bus: GString, gain: f32) {
        let name = bus.to_string();
        self.add_effect(&name, Box::new(Gain::new(gain)));
    }

    /// Adds a low-pass biquad filter to a bus.
    #[func]
    fn add_lowpass_effect(&self, bus: GString, frequency: f32, q: f32) {
        let name = bus.to_string();
        self.add_effect(&name, Box::new(Biquad::low_pass(frequency, q)));
    }

    /// Adds a high-pass biquad filter to a bus.
    #[func]
    fn add_highpass_effect(&self, bus: GString, frequency: f32, q: f32) {
        let name = bus.to_string();
        self.add_effect(&name, Box::new(Biquad::high_pass(frequency, q)));
    }

    /// Adds a feedback delay effect to a bus.
    #[func]
    fn add_delay_effect(&self, bus: GString, delay_ms: f32, feedback: f32, mix: f32) {
        let name = bus.to_string();
        self.add_effect(&name, Box::new(Delay::new(delay_ms, feedback, mix)));
    }

    /// Adds a peak limiter to a bus.
    #[func]
    fn add_limiter_effect(&self, bus: GString, threshold: f32) {
        let name = bus.to_string();
        self.add_effect(&name, Box::new(Limiter::new(threshold)));
    }

    /// Adds a stereo-linked compressor to a bus.
    #[func]
    fn add_compressor_effect(
        &self,
        bus: GString,
        threshold_db: f32,
        ratio: f32,
        attack_ms: f32,
        release_ms: f32,
    ) {
        let name = bus.to_string();
        self.add_effect(
            &name,
            Box::new(Compressor::new(threshold_db, ratio, attack_ms, release_ms)),
        );
    }

    /// Adds a Freeverb-style reverb to a bus.
    #[func]
    fn add_reverb_effect(
        &self,
        bus: GString,
        room_size: f32,
        damping: f32,
        wet: f32,
        dry: f32,
        width: f32,
    ) {
        let name = bus.to_string();
        self.add_effect(
            &name,
            Box::new(
                Reverb::new(room_size, damping, wet)
                    .with_dry(dry)
                    .with_width(width),
            ),
        );
    }

    /// Adds a modulated-delay chorus to a bus.
    #[func]
    fn add_chorus_effect(
        &self,
        bus: GString,
        rate_hz: f32,
        depth_ms: f32,
        delay_ms: f32,
        mix: f32,
    ) {
        let name = bus.to_string();
        self.add_effect(
            &name,
            Box::new(Chorus::new(rate_hz, depth_ms, delay_ms, mix)),
        );
    }

    /// Updates a parameter of an effect on a bus at runtime.
    ///
    /// `effect_name` matches `AudioEffect::name` (`"gain"`, `"lowpass"`,
    /// `"compressor"`, `"reverb"`, `"chorus"`, ...).
    #[func]
    fn set_bus_effect_param(
        &self,
        bus: GString,
        effect_name: GString,
        param_name: GString,
        value: f32,
    ) {
        let name = bus.to_string();
        let Some(bus_id) = self.ensure_bus(&name) else {
            return;
        };
        let Some(control) = &self.control else {
            return;
        };
        if let Err(err) = control.set_bus_effect_param(
            bus_id,
            &effect_name.to_string(),
            &param_name.to_string(),
            value,
        ) {
            self.report_error(&format!("set_bus_effect_param('{name}')"), &err);
        }
    }

    /// Updates a specific effect instance by its insertion index.
    #[func]
    fn set_bus_effect_param_at(
        &self,
        bus: GString,
        index: i64,
        param: GString,
        value: f32,
    ) -> bool {
        let Some(bus) = self.ensure_bus(&bus.to_string()) else {
            return false;
        };
        let Some(control) = &self.control else {
            return false;
        };
        if index < 0 {
            return false;
        }
        match control.set_bus_effect_param_at(bus, index as usize, &param.to_string(), value) {
            Ok(()) => true,
            Err(err) => {
                self.report_error("set_bus_effect_param_at", &err);
                false
            }
        }
    }

    /// Returns the recorded state and optional rejection reason of an instance.
    #[func]
    fn instance_status(&self, instance: i64) -> VarDictionary {
        let mut result = VarDictionary::new();
        if let Some(control) = &self.control {
            let id = EventInstanceId(instance as u64);
            if let Some((state, reason)) = control.instance_status(id) {
                result.set("state", format!("{state:?}"));
                if let Some(reason) = reason {
                    result.set("reason", format!("{reason:?}"));
                }
            }
        }
        result
    }

    /// Add stream and route transitions to the existing notification ring.
    #[func]
    fn set_playback_diagnostics(&self, enabled: bool) -> bool {
        let Some(c) = &self.control else {
            return false;
        };
        c.set_playback_diagnostics(enabled);
        true
    }

    /// Removes a send without implicitly creating either bus.
    #[func]
    fn remove_bus_send(&self, source: GString, target: GString) -> bool {
        let Some(control) = &self.control else {
            return false;
        };
        let (Some(source), Some(target)) = (
            control.bus_id(&source.to_string()),
            control.bus_id(&target.to_string()),
        ) else {
            return false;
        };
        control.remove_bus_send(source, target).is_ok()
    }

    /// Registers a single [`AudioEvent`] immediately. Useful when events are
    /// created in GDScript or loaded at runtime.
    #[func]
    fn add_event(&mut self, event: Gd<AudioEvent>) -> bool {
        self.publish_events(&[Some(event)], false)
    }

    /// Preflight a refreshed bank without creating buses or publishing definitions.
    #[func]
    fn validate_bank(&self, bank: Option<Gd<AudioBank>>) -> Array<VarDictionary> {
        let mut rows = Array::new();
        let (Some(c), Some(bank)) = (&self.control, bank) else {
            rows.push(&issue_row(&issue(
                "",
                "bank",
                "manager is not running or bank is null",
                "Pass an AudioBank after the manager is ready",
            )));
            return rows;
        };
        let events: Vec<_> = bank.bind().events.iter_shared().collect();
        let mut issues = Vec::new();
        let mut update = c.begin_bank_update();
        update.set_staging_logging(false);
        let mut new_buses = HashSet::new();
        let mut origins = HashMap::new();
        for (index, entry) in events.iter().enumerate() {
            let Some(event) = entry else {
                let mut row = issue_row(&issue(
                    "",
                    "events",
                    "null event",
                    "Assign an AudioEvent or remove the slot",
                ));
                row.set("event_index", index as i64);
                rows.push(&row);
                continue;
            };
            let name = event.bind().event_name.to_string();
            let bus = event.bind().bus.to_string();
            // Registration creates named buses on demand. Reserve their distinct
            // names locally and use Master solely for the core's ID check.
            let id = if bus.is_empty() {
                BusId::MASTER
            } else if let Some(id) = c.bus_id(&bus) {
                id
            } else {
                if bus.trim().is_empty()
                    || (new_buses.insert(bus)
                        && c.bus_count() + new_buses.len() > c.config().max_buses)
                {
                    issues.push(issue(
                        &name,
                        "bus",
                        "empty bus name or bus capacity exceeded",
                        "Use Master or an existing bus",
                    ));
                }
                BusId::MASTER
            };
            let mut indices = Vec::new();
            let definition =
                Self::compile_event(event, &mut update, true, id, &mut indices, &mut issues);
            if let Err(err) = update.add_event(definition) {
                issues.push(issue(
                    &name,
                    "event_name",
                    err,
                    "Give each event a unique name",
                ));
            } else {
                origins.insert(name, (index, indices, event.get_path()));
            }
            for d in issues.drain(..) {
                let mut row = issue_row(&d);
                row.set("event_index", index as i64);
                row.set("resource", &event.get_path());
                rows.push(&row);
            }
        }
        for mut d in c.diagnose_bank_update(&update) {
            let origin = d.event.as_ref().and_then(|name| origins.get(name));
            d.field = event_field(d.field);
            if let Some((_, indices, _)) = origin {
                d.clip = d.clip.map(|i| indices[i]);
            }
            let mut row = issue_row(&d);
            if let Some((i, _, path)) = origin {
                row.set("event_index", *i as i64);
                row.set("resource", path);
            }
            rows.push(&row);
        }
        rows
    }

    /// Stops the global output stream and releases the engine control.
    ///
    /// This is called automatically from `_exit_tree`. Calling it one frame
    /// before quitting avoids Godot's "leaked ObjectDB instance" warning for
    /// an active `AudioStreamPlayback` at shutdown.
    #[func]
    fn shutdown(&mut self) {
        self.release_runtime();
    }

    /// Registers the exported `events` and all `banks` at runtime. Can also be
    /// called manually after adding a resource in code.
    #[func]
    fn reload_events(&mut self) -> bool {
        self.register_all_events()
    }

    #[func]
    fn set_user_volume(&self, bus: GString, value: f32) -> bool {
        let Some(id) = self.ensure_bus(&bus.to_string()) else {
            return false;
        };
        self.control
            .as_ref()
            .is_some_and(|c| self.report("set_user_volume", c.set_user_volume(id, value)))
    }
    #[func]
    fn push_snapshot(&self, name: GString, priority: i32, weight: f32, fade_ms: f32) -> i64 {
        self.control
            .as_ref()
            .and_then(|c| {
                c.push_snapshot(&name.to_string(), priority, weight, fade_ms)
                    .ok()
            })
            .map_or(0, |id| id.0 as i64)
    }
    #[func]
    fn add_lookahead_limiter(&self, name: GString, threshold: f32, frames: i32) -> i64 {
        let (Some(c), Ok(n)) = (&self.control, u16::try_from(frames)) else {
            return -1;
        };
        let Some(id) = self.ensure_bus(&name.to_string()) else {
            return -1;
        };
        c.add_bus_effect_with_id(id, Box::new(Limiter::with_lookahead(threshold, n)))
            .map_or(-1, |i| i as i64)
    }
    /// Fixed linear ceiling and total latency. Returns the bypass slot.
    #[func]
    fn add_true_peak_limiter(&self, name: GString, ceiling: f32, frames: i32) -> i64 {
        let (Some(c), Ok(n)) = (&self.control, u16::try_from(frames)) else {
            return -1;
        };
        let Some(effect) = kokoro::dsp::TruePeakLimiter::new(ceiling, n) else {
            return -1;
        };
        let Some(id) = self.ensure_bus(&name.to_string()) else {
            return -1;
        };
        c.add_bus_effect_with_id(id, Box::new(effect))
            .map_or(-1, |i| i as i64)
    }

    #[func]
    fn push_mix_layer(&self, bus: GString, db: f32, fade_ms: f32) -> i64 {
        let Some(c) = &self.control else {
            return 0;
        };
        let Some(id) = self.ensure_bus(&bus.to_string()) else {
            return 0;
        };
        match c.push_mix_layer(&[(id, db)], fade_ms) {
            Ok(id) => id.0 as i64,
            Err(e) => {
                self.report_error("push_mix_layer", &e);
                0
            }
        }
    }
    #[func]
    fn set_mix_layer_weight(&self, id: i64, weight: f32, fade_ms: f32) -> bool {
        self.control.as_ref().is_some_and(|c| {
            self.report(
                "set_mix_layer_weight",
                c.set_mix_layer_weight(kokoro::engine::MixLayerId(id as u64), weight, fade_ms),
            )
        })
    }
    #[func]
    fn pop_mix_layer(&self, id: i64, fade_ms: f32) -> bool {
        self.control.as_ref().is_some_and(|c| {
            self.report(
                "pop_mix_layer",
                c.pop_mix_layer(kokoro::engine::MixLayerId(id as u64), fade_ms),
            )
        })
    }
    #[func]
    fn bus_meter(&self, bus: GString) -> VarDictionary {
        let mut result = VarDictionary::new();
        if let Some(c) = &self.control
            && let Some(id) = c.bus_id(&bus.to_string())
            && let Some(m) = c.bus_meter(id)
        {
            result.set("peak", m.peak);
            result.set("rms", m.rms);
        }
        result
    }
    #[func]
    fn set_attenuation_position(&self, position: Vector3) -> bool {
        self.control.as_ref().is_some_and(|c| {
            self.report(
                "set_attenuation_position",
                c.set_attenuation_position(Some(position.to_array())),
            )
        })
    }
    #[func]
    fn follow_listener_for_attenuation(&self) -> bool {
        self.control
            .as_ref()
            .is_some_and(|c| self.report("follow_listener", c.set_attenuation_position(None)))
    }
    #[func]
    fn create_audio_object(&self) -> i64 {
        let Some(c) = &self.control else {
            return 0;
        };
        match c.create_audio_object() {
            Ok(id) => id.0 as i64,
            Err(e) => {
                self.report_error("create_audio_object", &e);
                0
            }
        }
    }
    #[func]
    fn destroy_audio_object(&self, object: i64) -> bool {
        self.control.as_ref().is_some_and(|c| {
            self.report(
                "destroy_audio_object",
                c.destroy_audio_object(AudioObjectId(object as u64)),
            )
        })
    }
    #[func]
    fn set_object_selector(&self, object: i64, name: GString, value: GString) -> bool {
        self.control.as_ref().is_some_and(|c| {
            self.report(
                "set_object_selector",
                c.set_object_selector(
                    AudioObjectId(object as u64),
                    &name.to_string(),
                    &value.to_string(),
                ),
            )
        })
    }
    #[func]
    fn set_object_parameter(&self, object: i64, name: GString, value: f32) -> bool {
        self.control.as_ref().is_some_and(|c| {
            self.report(
                "set_object_parameter",
                c.set_object_parameter(AudioObjectId(object as u64), &name.to_string(), value),
            )
        })
    }
    #[func]
    fn clear_object_parameter(&self, object: i64, name: GString) -> bool {
        self.control.as_ref().is_some_and(|c| {
            self.report(
                "clear_object_parameter",
                c.clear_object_parameter(AudioObjectId(object as u64), &name.to_string()),
            )
        })
    }
    #[func]
    fn clear_object_selector(&self, object: i64, name: GString) -> bool {
        self.control.as_ref().is_some_and(|c| {
            self.report(
                "clear_object_selector",
                c.clear_object_selector(AudioObjectId(object as u64), &name.to_string()),
            )
        })
    }
    #[func]
    fn clear_instance_parameter(&self, id: i64, name: GString) -> bool {
        self.control.as_ref().is_some_and(|c| {
            self.report(
                "clear_instance_parameter",
                c.clear_instance_parameter(EventInstanceId(id as u64), &name.to_string()),
            )
        })
    }
    #[func]
    fn set_object_importance(&self, object: i64, bias: i32) -> bool {
        self.control.as_ref().is_some_and(|c| {
            self.report(
                "set_object_importance",
                c.set_object_importance(AudioObjectId(object as u64), bias.clamp(-255, 255) as i16),
            )
        })
    }
    #[func]
    fn post_event(
        &self,
        name: GString,
        object: i64,
        emitter: i64,
        #[opt(default = -1)] profile: i64,
    ) -> i64 {
        self.submit_instance(name, object, emitter, profile, None, None)
    }

    /// Snapshot the two dictionaries without changing the object's defaults.
    #[func]
    fn post_event_with_inputs(
        &self,
        name: GString,
        object: i64,
        emitter: i64,
        selectors: VarDictionary,
        parameters: VarDictionary,
        #[opt(default = -1)] profile: i64,
    ) -> i64 {
        self.submit_instance(
            name,
            object,
            emitter,
            profile,
            None,
            Some((selectors, parameters)),
        )
    }

    /// Absolute engine frame; returns an instance ID, like post_event.
    #[expect(
        clippy::too_many_arguments,
        reason = "Godot exposes typed scheduling arguments"
    )]
    #[func]
    fn schedule_instance(
        &self,
        name: GString,
        object: i64,
        emitter: i64,
        at_sample: i64,
        policy: i32,
        grid: i64,
        #[opt(default = -1)] profile: i64,
    ) -> i64 {
        self.submit_instance(
            name,
            object,
            emitter,
            profile,
            Some((at_sample, policy, grid)),
            None,
        )
    }

    /// Clip selection happens now, even for a future start.
    #[expect(
        clippy::too_many_arguments,
        reason = "Godot exposes typed scheduling arguments"
    )]
    #[func]
    fn schedule_instance_with_inputs(
        &self,
        name: GString,
        object: i64,
        emitter: i64,
        at_sample: i64,
        policy: i32,
        grid: i64,
        selectors: VarDictionary,
        parameters: VarDictionary,
        #[opt(default = -1)] profile: i64,
    ) -> i64 {
        self.submit_instance(
            name,
            object,
            emitter,
            profile,
            Some((at_sample, policy, grid)),
            Some((selectors, parameters)),
        )
    }

    fn submit_instance(
        &self,
        name: GString,
        object: i64,
        emitter: i64,
        profile: i64,
        schedule: Option<(i64, i32, i64)>,
        inputs: Option<(VarDictionary, VarDictionary)>,
    ) -> i64 {
        let (Some(c), Some(options)) = (&self.control, play_options(profile)) else {
            return 0;
        };
        let mut params = EventParameters::default().with_options(options);
        if let Some((selectors, parameters)) = inputs {
            if selectors.len() > c.config().max_selectors
                || parameters.len() > c.config().max_parameters
            {
                return 0;
            }
            for (key, value) in selectors.iter_shared() {
                let (Ok(key), Ok(value)) = (key.try_to::<GString>(), value.try_to::<GString>())
                else {
                    return 0;
                };
                params.selectors.insert(key.to_string(), value.to_string());
            }
            for key in parameters.keys_shared() {
                let Ok(key) = key.try_to::<GString>() else {
                    return 0;
                };
                let key = key.to_string();
                let Some(value) = scene::number(&parameters, &key) else {
                    return 0;
                };
                params.parameters.insert(key, value);
            }
        }
        if emitter != 0 {
            let Some(id) = checked_emitter_id(emitter) else {
                self.host_error("emitter", &format!("invalid emitter id: {emitter}"));
                return 0;
            };
            params.options = params.options.on_emitter(id);
        }
        let actor = AudioObjectId(object as u64);
        let result = match schedule {
            Some((at, policy, grid)) => {
                let Some(late) = u32::try_from(policy)
                    .ok()
                    .and_then(|code| LatePolicy::from_code(code, grid.max(0) as u64))
                else {
                    self.host_error("schedule", "invalid late policy or grid");
                    return 0;
                };
                let Ok(at) = u64::try_from(at) else {
                    return 0;
                };
                c.schedule_instance(&name.to_string(), actor, params, at, late)
            }
            None => c.post_event(&name.to_string(), actor, params),
        };
        match result {
            Ok(instance) => instance.id.0 as i64,
            Err(e) => {
                self.report_error("submit instance", &e);
                0
            }
        }
    }
    #[func]
    fn set_instance_parameter(&self, id: i64, name: GString, value: f32) -> bool {
        self.control.as_ref().is_some_and(|c| {
            self.report(
                "set_instance_parameter",
                c.set_instance_parameter(EventInstanceId(id as u64), &name.to_string(), value),
            )
        })
    }
    #[func]
    fn stop_instance(&self, id: i64) -> bool {
        self.control.as_ref().is_some_and(|c| {
            self.report("stop_instance", c.stop_instance(EventInstanceId(id as u64)))
        })
    }
}

fn valid_trace_path(path: &str) -> bool {
    path.strip_prefix("user://").is_some_and(|name| {
        name.ends_with(".jsonl")
            && !name.contains(['\\', ':'])
            && name.split('/').all(|s| !matches!(s, "" | "." | ".."))
    })
}

#[test]
fn trace_paths_are_user_files_only() {
    assert!(valid_trace_path("user://logs/steps.jsonl"));
    for path in [
        "user://../trace.jsonl",
        "user://D:/log.jsonl",
        "res://trace.jsonl",
        "user://a\\..\\trace.jsonl",
        "user://save.dat",
        "user:///a.jsonl",
    ] {
        assert!(!valid_trace_path(path));
    }
}

#[test]
fn trace_export_preserves_frame_zero_and_game_notifications() {
    let (c, mut r) = create_engine(EngineConfig::default()).unwrap();
    let id = c
        .register_asset_buffer(None, kokoro::types::AudioBuffer::new(1, 1024), 48000)
        .unwrap();
    c.register_event(
        EventDefinition::new("step", BusId::MASTER)
            .with_clip(ClipDefinition::new(c.asset(id).unwrap())),
    )
    .unwrap();
    c.set_playback_diagnostics(true);
    let recording = c.subscribe_trace(16).unwrap();
    c.set_bus_mute(BusId::MASTER, true).unwrap();
    let actor = c.create_audio_object().unwrap();
    c.schedule_instance("step", actor, Default::default(), 0, LatePolicy::Skip)
        .unwrap();
    r.render_block(64);
    let mut out = Vec::new();
    assert_eq!(c.dispatch_traces(16), 3);
    assert_eq!(c.write_trace_jsonl(recording, 16, &mut out).unwrap(), 3);
    let text = String::from_utf8(out).unwrap();
    assert_eq!(text.lines().count(), 3);
    assert!(
        text.lines()
            .all(|line| line.contains("\"requested_sample\":0"))
    );
    assert!(text.contains("\"kind\":\"RouteMuted\""));
    assert_eq!(std::iter::from_fn(|| c.poll_voice_trace()).count(), 3);
    assert_eq!(c.trace_stats(recording).unwrap().pending, 0);
}

impl KokoroAudioManager {
    fn host_error(&self, operation: &str, message: &str) {
        if let Some(control) = &self.control {
            control.report_diagnostic(LogCode::HostOperationFailed, operation, "", None, message);
        }
    }

    fn report_error(&self, operation: &str, err: &EngineError) {
        // Queue saturation already has one structured, rate-limited core source.
        if !matches!(err, EngineError::CommandQueueFull) {
            self.host_error(operation, &err.to_string());
        }
    }

    fn report(&self, operation: &str, result: Result<(), EngineError>) -> bool {
        if let Err(err) = result {
            self.report_error(operation, &err);
            return false;
        }
        true
    }

    fn build_voice_management(&self, real_voices: usize) -> Option<VoiceManagementConfig> {
        let logical = if self.max_logical_voices <= 0 {
            real_voices.saturating_mul(4).max(512)
        } else {
            self.max_logical_voices as usize
        };
        if logical < real_voices {
            godot_error!(
                "Kokoro: max_logical_voices ({logical}) must be >= real voices ({real_voices})"
            );
            return None;
        }
        let ids = self.voice_group_ids.as_slice();
        let max_real = self.voice_group_max_real.as_slice();
        let reserved = self.voice_group_reserved_real.as_slice();
        let radii = self.voice_group_radii.as_slice();
        let max_within = self.voice_group_max_within_radius.as_slice();
        let count = ids.len();
        if max_real.len() != count
            || (!reserved.is_empty() && reserved.len() != count)
            || (!radii.is_empty() && radii.len() != count)
            || (!max_within.is_empty() && max_within.len() != count)
        {
            godot_error!("Kokoro: invalid Voice group parallel arrays");
            return None;
        }
        let mut management = VoiceManagementConfig::new(logical);
        management.virtualize_below_db = self.virtualize_below_db;
        management.realize_above_db = self.realize_above_db;
        management.virtualize_fade_ms = self.virtualize_fade_ms;
        management.realize_fade_ms = self.realize_fade_ms;
        management.evaluation_interval_ms = self.evaluation_interval_ms;
        for (index, &id) in ids.iter().enumerate() {
            let &budget = max_real.get(index)?;
            if id < 0 || budget <= 0 {
                godot_error!("Kokoro: invalid Voice group id or max real budget");
                return None;
            }
            let reserved = reserved.get(index).copied().unwrap_or(0).max(0) as usize;
            let mut group = VoiceGroupBudget::new(id as u32, budget as usize)
                .with_reserved_real_voices(reserved);
            let radius = radii.get(index).copied().unwrap_or(0.0);
            let max_count = max_within.get(index).copied().unwrap_or(0);
            if max_count > 0 {
                if radius <= 0.0 || !radius.is_finite() {
                    godot_error!("Kokoro: invalid Voice group radius");
                    return None;
                }
                group = group.with_max_within_radius(radius, max_count as usize);
            }
            management.groups.push(group);
        }
        Some(management)
    }

    fn release_runtime(&mut self) {
        if let Some(player) = &mut self.player {
            // AudioServer queries the native outer playback during stop.
            player.stop();
            player.set_stream(Gd::<AudioStream>::null_arg());
            player.queue_free();
        }
        self.player = None;
        self.stream = None;
        self.flush_logs();
        self.log_capture = Default::default();
        self.control = None;
        self.retired_emitters.clear();
    }

    fn add_effect(&self, bus: &str, effect: Box<dyn kokoro::dsp::AudioEffect>) {
        let Some(control) = &self.control else {
            return;
        };
        let Some(bus_id) = self.ensure_bus(bus) else {
            return;
        };
        if let Err(err) = control.add_bus_effect(bus_id, effect) {
            self.report_error(&format!("add_effect('{bus}')"), &err);
        }
    }

    fn ensure_bus(&self, name: &str) -> Option<BusId> {
        if name.is_empty() || name == "Master" {
            return Some(BusId::MASTER);
        }
        let control = self.control.as_ref()?;
        if let Some(id) = control.bus_id(name) {
            return Some(id);
        }
        match control.create_bus(name, None) {
            Ok(id) => Some(id),
            Err(err) => {
                self.report_error(&format!("failed to create bus '{name}'"), &err);
                None
            }
        }
    }

    fn register_all_events(&self) -> bool {
        let mut events: Vec<_> = self.events.iter_shared().collect();
        for bank in self.banks.iter_shared() {
            let Some(bank) = bank else {
                if let Some(c) = &self.control {
                    c.report_diagnostic(LogCode::BankInvalid, "", "banks", None, "null AudioBank");
                }
                return false;
            };
            events.extend(bank.bind().events.iter_shared());
        }
        self.publish_events(&events, true)
    }

    fn publish_events(&self, events: &[Option<Gd<AudioEvent>>], refresh: bool) -> bool {
        let Some(c) = &self.control else {
            return false;
        };
        let mut update = c.begin_bank_update();
        update.set_staging_logging(false);
        for entry in events {
            let Some(event) = entry else {
                c.report_diagnostic(LogCode::BankInvalid, "", "events", None, "null AudioEvent");
                return false;
            };
            let mut issues = Vec::new();
            let mut definition = Self::compile_event(
                event,
                &mut update,
                refresh,
                BusId::MASTER,
                &mut Vec::new(),
                &mut issues,
            );
            if !issues.is_empty() {
                for d in issues {
                    let code = d.diagnostic_code();
                    c.report_diagnostic(
                        code,
                        &definition.name,
                        d.field,
                        d.clip,
                        &format!(
                            "{} {}. {}",
                            d.asset.as_deref().unwrap_or(""),
                            d.reason,
                            d.suggestion
                        ),
                    );
                }
                return false;
            }
            let Some(bus) = self.ensure_bus(&event.bind().bus.to_string()) else {
                return false;
            };
            definition.bus = bus;
            if let Err(e) = update.add_event(definition) {
                c.report_diagnostic(
                    LogCode::BankInvalid,
                    &event.bind().event_name.to_string(),
                    "events",
                    None,
                    &e.to_string(),
                );
                return false;
            }
        }
        c.commit_bank_update(update).is_ok()
    }

    fn compile_event(
        event: &Gd<AudioEvent>,
        update: &mut BankUpdate,
        refresh: bool,
        bus: BusId,
        indices: &mut Vec<usize>,
        issues: &mut Vec<BankDiagnostic>,
    ) -> EventDefinition {
        let mut data = {
            let event = event.bind();
            EventData {
                name: event.event_name.to_string(),
                clips: event
                    .clips
                    .as_slice()
                    .iter()
                    .map(|path| path.to_string())
                    .collect(),
                volume: event.volume,
                pitch: event.pitch,
                looping: event.looping,
                selection: event.selection_mode,
                weights: event.clip_weights.as_slice().to_vec(),
                priority: event.priority,
                max_instances: event.max_instances.max(0) as u32,
                steal_oldest: event.steal_oldest,
                spatial: event.spatial,
                spatial_profile: event.spatial_profile,
                min_distance: event.min_distance,
                max_distance: event.max_distance,
                rolloff: event.rolloff,
                attenuation_model: event.attenuation_model,
                attenuation_curve: if event.attenuation_model == 4 {
                    let knots: Vec<_> = event
                        .attenuation_curve
                        .as_slice()
                        .iter()
                        .take(7)
                        .map(|p| (p.x, p.y))
                        .collect();
                    kokoro::spatial::AttenuationCurve::new(&knots)
                } else {
                    None
                },
                fade_in_ms: event.fade_in_ms,
                fade_out_ms: event.fade_out_ms,
                volume_randomization: event.volume_randomization,
                pitch_randomization: event.pitch_randomization,
                selector_requirements: read_requirements(&event, issues),
                parameter_mappings: read_mappings(&event, issues),
                streaming: event.streaming,
                cooldown_ms: event.cooldown_ms,
                clip_loop_start_frames: event.clip_loop_start_frames.as_slice().to_vec(),
                clip_loop_end_frames: event.clip_loop_end_frames.as_slice().to_vec(),
                voice_group: event.voice_group,
                below_threshold_policy: event.below_threshold_policy,
                over_limit_policy: event.over_limit_policy,
                on_realize_policy: event.on_realize_policy,
                max_virtual_ms: event.max_virtual_ms,
            }
        };

        let n = data.clips.len();
        for (field, len) in [
            ("clip_weights", data.weights.len()),
            ("clip_loop_start_frames", data.clip_loop_start_frames.len()),
            ("clip_loop_end_frames", data.clip_loop_end_frames.len()),
        ] {
            if len != 0 && len != n {
                issues.push(issue(
                    &data.name,
                    field,
                    format!("expected {n} entries, got {len}"),
                    "Leave empty or align with clips",
                ));
            }
        }
        if data.attenuation_model == 4 && data.attenuation_curve.is_none() {
            issues.push(issue(
                &data.name,
                "attenuation_curve",
                "invalid attenuation curve",
                "Use up to six increasing distances in (0,1) with gains in [0,1]",
            ));
        }
        if !(0..=4).contains(&data.attenuation_model) {
            issues.push(issue(
                &data.name,
                "attenuation_model",
                "unknown attenuation model",
                "Use 0..4",
            ));
        }
        if !(0..=4).contains(&data.selection) {
            issues.push(issue(
                &data.name,
                "selection_mode",
                "unknown selection mode",
                "Use 0..4",
            ));
        }

        let mut clips = Vec::new();
        for (index, path) in data.clips.iter().enumerate() {
            let clip_issue = |field, reason: String, fix| BankDiagnostic {
                clip: Some(index),
                asset: Some(path.clone()),
                ..issue(&data.name, field, reason, fix)
            };
            if data
                .clip_loop_start_frames
                .get(index)
                .is_some_and(|&v| v < 0)
            {
                issues.push(clip_issue(
                    "clip_loop_start_frames",
                    "negative start".into(),
                    "Use a nonnegative engine frame",
                ));
            }
            if !FileAccess::file_exists(path) {
                issues.push(clip_issue(
                    "clips",
                    "file not found".into(),
                    "Check the path and include the original file in the export",
                ));
                continue;
            }
            let mode = if data.streaming {
                LoadMode::Streaming
            } else {
                LoadMode::DecompressOnLoad
            };
            let cached = if refresh {
                update.refreshed_asset(path, mode)
            } else {
                match update.try_cached_asset(path, mode) {
                    Ok(asset) => asset,
                    Err(err) => {
                        issues.push(clip_issue(
                            "streaming",
                            err.to_string(),
                            "Use one loading mode per path",
                        ));
                        continue;
                    }
                }
            };
            let asset = if let Some(asset) = cached {
                asset
            } else {
                let bytes = FileAccess::get_file_as_bytes(path);
                if bytes.is_empty() {
                    issues.push(clip_issue(
                        "clips",
                        "empty or unreadable file".into(),
                        "Check file contents and permissions",
                    ));
                    continue;
                }
                let extension = path.rsplit_once('.').map(|(_, ext)| ext.to_string());
                match update.load_bytes(path, bytes.as_slice(), extension.as_deref(), mode) {
                    Ok(asset) => asset,
                    Err(err) => {
                        issues.push(clip_issue(
                            "clips",
                            err.to_string(),
                            "Check format, budget and loading mode for this path",
                        ));
                        continue;
                    }
                }
            };
            let mut clip = ClipDefinition::new(asset);
            clip.weight = data.weights.get(index).copied().unwrap_or(1.0);
            clip.selector_requirements = std::mem::take(&mut data.selector_requirements[index]);
            let loop_start = data
                .clip_loop_start_frames
                .get(index)
                .copied()
                .unwrap_or(0)
                .max(0) as u64;
            let loop_end = data.clip_loop_end_frames.get(index).copied().unwrap_or(0);
            if loop_start > 0 || loop_end > 0 {
                clip = clip.with_loop_region(
                    loop_start,
                    if loop_end > 0 {
                        Some(loop_end as u64)
                    } else {
                        None
                    },
                );
            }
            indices.push(index);
            clips.push(clip);
        }
        let mut definition = EventDefinition::new(data.name.clone(), bus);
        if let Some(profile) = spatial_profile(data.spatial_profile) {
            definition.spatial_profile = profile;
        } else {
            issues.push(issue(
                &data.name,
                "spatial_profile",
                "unknown spatial profile",
                "Use 0..5",
            ));
        }
        definition.clips = clips;
        definition.parameter_mappings = data.parameter_mappings;
        definition.volume = data.volume;
        definition.pitch = data.pitch;
        definition.loop_mode = if data.looping {
            LoopMode::Loop
        } else {
            LoopMode::Once
        };
        definition.selection = match data.selection {
            0 => SelectionMode::Single,
            2 => SelectionMode::WeightedRandom,
            3 => SelectionMode::Sequential,
            4 => SelectionMode::Shuffle,
            _ => SelectionMode::Random,
        };
        definition.priority = data.priority.clamp(0, 255) as u8;
        definition.concurrency = ConcurrencySettings {
            max_instances: data.max_instances,
            mode: if data.steal_oldest {
                ConcurrencyMode::StealOldest
            } else {
                ConcurrencyMode::Reject
            },
        };
        if data.spatial {
            let attenuation = match data.attenuation_model {
                1 => AttenuationModel::Linear,
                2 => AttenuationModel::Exponential {
                    rolloff: data.rolloff,
                },
                3 => AttenuationModel::None,
                4 => data
                    .attenuation_curve
                    .map(AttenuationModel::Curve)
                    .unwrap_or(AttenuationModel::Linear),
                _ => AttenuationModel::InverseDistance {
                    rolloff: data.rolloff,
                },
            };
            definition.spatial = SpatialSettings {
                enabled: true,
                config: SpatialConfig {
                    min_distance: data.min_distance,
                    max_distance: data.max_distance,
                    attenuation,
                    gain: 1.0,
                },
            };
        }
        definition.fade_in_ms = data.fade_in_ms;
        definition.fade_out_ms = data.fade_out_ms;
        definition.volume_randomization = data.volume_randomization;
        definition.pitch_randomization = data.pitch_randomization;
        definition.cooldown_ms = data.cooldown_ms;
        if data.voice_group >= 0 {
            definition.voice_group = Some(data.voice_group as u32);
        }
        let map_action = |code: i32| match code {
            0 => Some(VoicePolicy::ContinueToPlay),
            1 => Some(VoicePolicy::Kill),
            2 => Some(VoicePolicy::Virtualize),
            3 => Some(VoicePolicy::KillIfFiniteElseVirtual),
            _ => None,
        };
        if let Some(below) = map_action(data.below_threshold_policy) {
            definition.below_threshold = below;
        } else {
            issues.push(issue(
                &data.name,
                "below_threshold_policy",
                "unknown policy",
                "Use 0..3",
            ));
        }
        if let Some(over) = map_action(data.over_limit_policy) {
            definition.over_limit = over;
        } else {
            issues.push(issue(
                &data.name,
                "over_limit_policy",
                "unknown policy",
                "Use 1..3",
            ));
        }
        match data.on_realize_policy {
            -1 => {}
            0 => definition.set_on_realize(RealizePolicy::Restart),
            1 => definition.set_on_realize(RealizePolicy::Resume),
            2 => definition.set_on_realize(RealizePolicy::PlayFromElapsedTime),
            _ => {
                issues.push(issue(
                    &data.name,
                    "on_realize_policy",
                    "unknown policy",
                    "Use -1..2",
                ));
            }
        }
        if data.max_virtual_ms > 0.0 {
            definition.max_virtual_ms = Some(data.max_virtual_ms);
        }

        definition
    }
}
