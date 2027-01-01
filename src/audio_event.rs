use godot::prelude::*;
use kokoro::engine::SpatialProfile;

/// Resource describing a Kokoro audio event.
///
/// Assign one or more clips (paths to WAV/OGG/FLAC files), a target bus, volume,
/// pitch, selection strategy and optional spatial settings. `AudioManager`
/// reads these resources on `_ready()`.
#[derive(GodotClass)]
#[class(base=Resource, init)]
pub struct AudioEvent {
    base: Base<Resource>,
    /// Unique event name, for example `SFX.Gun.Fire`.
    #[export]
    #[init(val = GString::new())]
    pub event_name: GString,
    /// Clip file paths (`res://...` or `user://...`). WAV, OGG and FLAC are supported.
    #[export]
    #[init(val = PackedStringArray::default())]
    pub clips: PackedStringArray,
    /// Target bus name. Empty or `Master` routes to the master bus.
    #[export]
    #[init(val = GString::from("Master"))]
    pub bus: GString,
    /// Linear event volume.
    #[export]
    #[init(val = 1.0)]
    pub volume: f32,
    /// Pitch multiplier.
    #[export]
    #[init(val = 1.0)]
    pub pitch: f32,
    /// Loop playback until stopped.
    #[export]
    pub looping: bool,
    /// Clip selection: 0 = single (first), 1 = random, 2 = weighted random.
    #[export]
    #[init(val = 1)]
    pub selection_mode: i32,
    /// Optional per-clip weights for weighted random selection.
    #[export]
    #[init(val = PackedFloat32Array::default())]
    pub clip_weights: PackedFloat32Array,
    /// Voice priority (0-255). Higher priority survives voice stealing.
    #[export]
    #[init(val = 128)]
    pub priority: i32,
    /// Maximum concurrent instances of this event (`0` = unlimited).
    #[export]
    pub max_instances: i32,
    /// When `max_instances` is reached, steal the oldest instance instead of rejecting.
    #[export]
    pub steal_oldest: bool,
    /// Enable 3D spatialization when played at a position or from an emitter.
    #[export]
    pub spatial: bool,
    /// Spatial rendering preference. Requires a position and a global headphone mode.
    #[export(enum = (Auto, Pan, Parametric, HrtfLow, HrtfMedium, HrtfHigh))]
    pub spatial_profile: i64,
    /// Distance at which attenuation starts.
    #[export]
    #[init(val = 1.0)]
    pub min_distance: f32,
    /// Distance at which the source becomes silent.
    #[export]
    #[init(val = 100.0)]
    pub max_distance: f32,
    /// Roll-off factor for inverse/exponential attenuation.
    #[export]
    #[init(val = 1.0)]
    pub rolloff: f32,
    /// Attenuation: 0 inverse, 1 linear, 2 exponential, 3 none, 4 custom curve.
    #[export]
    pub attenuation_model: i32,
    /// Up to six interior (normalized distance, gain) pairs for model 4.
    #[export]
    #[init(val = PackedVector2Array::default())]
    pub attenuation_curve: PackedVector2Array,
    /// Fade-in time in milliseconds.
    #[export]
    pub fade_in_ms: f32,
    /// Default fade-out time in milliseconds when stopped.
    #[export]
    #[init(val = 5.0)]
    pub fade_out_ms: f32,
    /// Random volume variation in `[0, 1]`.
    #[export]
    pub volume_randomization: f32,
    /// Random pitch variation in semitones.
    #[export]
    pub pitch_randomization: f32,
    /// Stream clips through a background decoder instead of decoding fully into memory.
    #[export]
    pub streaming: bool,
    /// Minimum time between accepted plays of this event in milliseconds.
    #[export]
    pub cooldown_ms: f32,
    /// Per-clip loop start frame (aligned with `clips`; 0 = asset start).
    #[export]
    #[init(val = PackedInt32Array::default())]
    pub clip_loop_start_frames: PackedInt32Array,
    /// Per-clip loop end frame (aligned with `clips`; <= 0 = asset end).
    #[export]
    #[init(val = PackedInt32Array::default())]
    pub clip_loop_end_frames: PackedInt32Array,
    /// All conditions for the same clip must match at submission.
    #[export]
    pub selector_requirements: Array<Option<Gd<KokoroSelectorRequirement>>>,
    /// Continuous controls applied to each voice of this event.
    #[export]
    pub parameter_mappings: Array<Option<Gd<KokoroParameterMapping>>>,
    /// Optional Voice Management group id (`-1` = no group).
    #[export]
    #[init(val = -1)]
    pub voice_group: i32,
    /// Below-threshold policy: 0 Continue, 1 Kill, 2 Virtualize, 3 KillIfFiniteElseVirtual.
    #[export]
    #[init(val = 3)]
    pub below_threshold_policy: i32,
    /// Over-limit policy: 1 Kill, 2 Virtualize, 3 KillIfFiniteElseVirtual.
    #[export]
    #[init(val = 3)]
    pub over_limit_policy: i32,
    /// On-realize source rule: -1 auto, 0 Restart, 1 Resume, 2 PlayFromElapsedTime.
    #[export]
    #[init(val = -1)]
    pub on_realize_policy: i32,
    /// Finite virtual timeout in milliseconds (`<= 0` = none).
    #[export]
    pub max_virtual_ms: f32,
}

#[godot_api]
impl AudioEvent {
    #[constant]
    pub const PROFILE_AUTO: i64 = SpatialProfile::Auto as i64;
    #[constant]
    pub const PROFILE_PAN: i64 = SpatialProfile::Pan as i64;
    #[constant]
    pub const PROFILE_PARAMETRIC: i64 = SpatialProfile::Parametric as i64;
    #[constant]
    pub const PROFILE_HRTF_LOW: i64 = SpatialProfile::HrtfLow as i64;
    #[constant]
    pub const PROFILE_HRTF_MEDIUM: i64 = SpatialProfile::HrtfMedium as i64;
    #[constant]
    pub const PROFILE_HRTF_HIGH: i64 = SpatialProfile::HrtfHigh as i64;
}

/// Resource grouping a list of [`AudioEvent`]s.
#[derive(GodotClass)]
#[class(base=Resource, init)]
pub struct AudioBank {
    base: Base<Resource>,
    /// Events contained in this bank.
    #[export]
    #[init(val = Array::new())]
    pub events: Array<Option<Gd<AudioEvent>>>,
}

/// One condition on a zero-based AudioEvent clip index.
#[derive(GodotClass)]
#[class(base=Resource, init)]
pub struct KokoroSelectorRequirement {
    base: Base<Resource>,
    #[export]
    pub clip_index: i64,
    #[export]
    pub name: GString,
    #[export]
    pub value: GString,
    /// Inherited uses submission, object, then global. GlobalOnly ignores both overrides.
    #[export(enum = (Inherited, GlobalOnly))]
    pub scope: i64,
}

#[godot_api]
impl KokoroSelectorRequirement {
    #[constant]
    pub const INHERITED: i64 = 0;
    #[constant]
    pub const GLOBAL_ONLY: i64 = 1;
}

/// A continuous parameter mapped to a voice property.
#[derive(GodotClass)]
#[class(base=Resource, init)]
pub struct KokoroParameterMapping {
    base: Base<Resource>,
    #[export]
    pub parameter: GString,
    #[export(enum = (Gain, Pitch, Pan))]
    pub target: i64,
    #[export]
    #[init(val = Vector2::new(0., 1.))]
    pub input_range: Vector2,
    #[export]
    #[init(val = Vector2::new(0., 1.))]
    pub output_range: Vector2,
    #[export(enum = (Linear, Decibels, Logarithmic, Stepped, Power, Hermite))]
    pub curve: i64,
    /// Number of intervals for Stepped.
    #[export]
    #[init(val = 4)]
    pub steps: i64,
    /// Positive power for the normalized input.
    #[export]
    #[init(val = 2.)]
    pub exponent: f32,
    /// Normalized start and end slopes, each in [0, 3].
    #[export]
    pub slopes: Vector2,
    #[export(enum = (Override, Add, Multiply))]
    pub mode: i64,
    #[export]
    pub priority: i64,
    #[export]
    #[init(val = 5.)]
    pub smoothing_ms: f32,
}

#[godot_api]
impl KokoroParameterMapping {
    #[constant]
    pub const GAIN: i64 = 0;
    #[constant]
    pub const PITCH: i64 = 1;
    #[constant]
    pub const PAN: i64 = 2;
}

/// A reusable mapping from a global parameter to a bus fader, filter or send.
#[derive(GodotClass)]
#[class(base=Resource, init)]
pub struct KokoroBusAutomation {
    base: Base<Resource>,
    /// Global parameter name, 1 to 32 UTF-8 bytes.
    #[export]
    pub parameter: GString,
    #[export]
    #[init(val = GString::from("Master"))]
    pub bus: GString,
    #[export(enum = (FilterFrequency, FilterQ, SendGain, Volume))]
    #[init(val = 3)]
    pub target: i64,
    /// Zero-based slot for FilterFrequency and FilterQ.
    #[export]
    pub effect_index: i64,
    /// Destination of an existing route for SendGain.
    #[export]
    pub send_to: GString,
    #[export]
    #[init(val = Vector2::new(0., 1.))]
    pub input_range: Vector2,
    #[export]
    #[init(val = Vector2::new(0., 1.))]
    pub output_range: Vector2,
    #[export(enum = (Linear, Decibels, Logarithmic, Stepped, Power, Hermite))]
    pub curve: i64,
    /// Number of intervals for Stepped.
    #[export]
    #[init(val = 4)]
    pub steps: i64,
    /// Positive power for the normalized input.
    #[export]
    #[init(val = 2.)]
    pub exponent: f32,
    /// Normalized start and end slopes, each in [0, 3].
    #[export]
    pub slopes: Vector2,
    #[export(enum = (Override, Add, Multiply))]
    pub mode: i64,
    #[export]
    pub priority: i64,
    #[export]
    #[init(val = 5.)]
    pub smoothing_ms: f32,
}

#[godot_api]
impl KokoroBusAutomation {
    #[constant]
    pub const FILTER_FREQUENCY: i64 = 0;
    #[constant]
    pub const FILTER_Q: i64 = 1;
    #[constant]
    pub const SEND_GAIN: i64 = 2;
    #[constant]
    pub const VOLUME: i64 = 3;
    #[constant]
    pub const LINEAR: i64 = 0;
    #[constant]
    pub const DECIBELS: i64 = 1;
    #[constant]
    pub const LOGARITHMIC: i64 = 2;
    #[constant]
    pub const STEPPED: i64 = 3;
    #[constant]
    pub const POWER: i64 = 4;
    #[constant]
    pub const HERMITE: i64 = 5;
    #[constant]
    pub const OVERRIDE: i64 = 0;
    #[constant]
    pub const ADD: i64 = 1;
    #[constant]
    pub const MULTIPLY: i64 = 2;
}
