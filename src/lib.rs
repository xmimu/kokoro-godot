//! Godot 4 GDExtension adapter for Kokoro.
//!
//! The adapter keeps Godot at the edge: Godot provides scene nodes, input and
//! the `AudioServer` output callback, while all voice management, events, bus
//! routing, DSP and spatialization happen inside the independent Kokoro
//! runtime.
//!
//! Registered classes:
//!
//! * `KokoroAudioManager` — node class used as the `AudioManager` autoload;
//!   owns the engine control half and a global `AudioStreamPlayer` that feeds
//!   the engine output to `AudioServer`.
//! * `AudioEvent` — Resource describing an event (name, clips, bus, ...).
//! * `AudioBank` — Resource grouping a list of [`AudioEvent`]s.
//! * `KokoroSelectorRequirement` and `KokoroParameterMapping` — clip conditions and voice automation.
//! * `KokoroBusAutomation` — Resource mapping a global parameter to a bus property.
//! * `KokoroAudioEmitter3D` — Node3D that owns an emitter id and plays spatial events.
//! * `KokoroAudioListener3D` — Node3D that updates the listener pose each frame.
//! * `MiddlewareAudioStream` / `MiddlewareAudioPlayback` — internal custom
//!   AudioStream whose `_mix` callback renders the Rust runtime.

mod audio_event;
mod audio_manager;
mod audio_stream;
mod nodes;

pub use audio_event::{
    AudioBank, AudioEvent, KokoroBusAutomation, KokoroParameterMapping, KokoroSelectorRequirement,
};
pub use audio_manager::KokoroAudioManager;
pub use audio_stream::{MiddlewareAudioPlayback, MiddlewareAudioStream};
pub use nodes::{KokoroAudioEmitter3D, KokoroAudioListener3D};

use godot::prelude::*;

/// GDExtension entry point for Kokoro.
struct KokoroExtension;

#[gdextension]
unsafe impl ExtensionLibrary for KokoroExtension {}
