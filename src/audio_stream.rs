use std::sync::{Arc, Mutex};

use godot::classes::native::AudioFrame;
use godot::classes::{AudioStream, AudioStreamPlayback, IAudioStream, IAudioStreamPlayback};
use godot::prelude::*;
use kokoro::engine::EngineRenderer;

/// Custom Godot `AudioStream` that owns the renderer half of the Kokoro engine
/// until Godot instantiates a playback.
#[derive(GodotClass)]
#[class(base=AudioStream, init)]
pub struct MiddlewareAudioStream {
    base: Base<AudioStream>,
    slot: Arc<Mutex<Option<EngineRenderer>>>,
}

impl MiddlewareAudioStream {
    /// Installs the engine renderer that will be moved into the playback.
    pub fn install(&mut self, renderer: EngineRenderer) {
        if let Ok(mut slot) = self.slot.lock() {
            *slot = Some(renderer);
        }
    }
}

#[godot_api]
impl IAudioStream for MiddlewareAudioStream {
    fn instantiate_playback(&self) -> Option<Gd<AudioStreamPlayback>> {
        let renderer = self.slot.lock().ok().and_then(|mut slot| slot.take());
        let (max_block, channels, sample_rate) = match &renderer {
            Some(renderer) => {
                let audio = renderer.audio_config();
                (audio.max_block_size, audio.channels, audio.sample_rate)
            }
            None => (512, 2, 48_000),
        };

        let mut playback = MiddlewareAudioPlayback::new_gd();
        {
            let mut guard = playback.bind_mut();
            guard.renderer = renderer;
            guard.slot = Arc::clone(&self.slot);
            guard.scratch = vec![0.0_f32; max_block * channels.max(1) as usize];
            guard.max_block = max_block;
            guard.channels = channels;
            guard.sample_rate = sample_rate;
            guard.playing = true;
        }
        Some(playback.upcast())
    }

    fn get_stream_name(&self) -> GString {
        GString::from("KokoroMiddlewareAudioStream")
    }

    fn get_length(&self) -> f64 {
        0.0
    }

    fn is_monophonic(&self) -> bool {
        true
    }
}

/// Custom Godot `AudioStreamPlayback` that renders the Kokoro mixer in `_mix`.
#[derive(GodotClass)]
#[class(base=AudioStreamPlayback, init)]
pub struct MiddlewareAudioPlayback {
    base: Base<AudioStreamPlayback>,
    renderer: Option<EngineRenderer>,
    slot: Arc<Mutex<Option<EngineRenderer>>>,
    scratch: Vec<f32>,
    max_block: usize,
    channels: u16,
    sample_rate: u32,
    playing: bool,
    frames_rendered: u64,
}

impl Drop for MiddlewareAudioPlayback {
    fn drop(&mut self) {
        if let Some(renderer) = self.renderer.take()
            && let Ok(mut slot) = self.slot.lock()
        {
            *slot = Some(renderer);
        }
    }
}

#[godot_api]
impl IAudioStreamPlayback for MiddlewareAudioPlayback {
    fn start(&mut self, _from_pos: f64) {
        self.playing = true;
    }

    fn stop(&mut self) {
        self.playing = false;
    }

    fn is_playing(&self) -> bool {
        self.playing
    }

    fn get_playback_position(&self) -> f64 {
        if self.sample_rate == 0 {
            0.0
        } else {
            self.frames_rendered as f64 / self.sample_rate as f64
        }
    }

    unsafe fn mix_rawptr(
        &mut self,
        buffer: godot::meta::conv::RawPtr<*mut AudioFrame>,
        _rate_scale: f32,
        frames: i32,
    ) -> i32 {
        let buffer = buffer.ptr();
        if buffer.is_null() || frames <= 0 {
            return 0;
        }
        let frames = frames as usize;
        // SAFETY: Godot guarantees `buffer` points to `frames` valid AudioFrame
        // elements for the duration of this call.
        let out = unsafe { std::slice::from_raw_parts_mut(buffer, frames) };

        if !self.playing {
            for frame in out.iter_mut() {
                *frame = AudioFrame {
                    left: 0.0,
                    right: 0.0,
                };
            }
            return frames as i32;
        }

        let Some(renderer) = self.renderer.as_mut() else {
            for frame in out.iter_mut() {
                *frame = AudioFrame {
                    left: 0.0,
                    right: 0.0,
                };
            }
            return frames as i32;
        };

        let channels = self.channels.max(1) as usize;
        let max_block = self.max_block.max(1);
        let mut offset = 0;
        while offset < frames {
            let chunk = (frames - offset).min(max_block);
            let samples = chunk * channels;
            if self.scratch.len() < samples {
                // Should never happen: scratch is preallocated for max_block * channels.
                for frame in &mut out[offset..offset + chunk] {
                    *frame = AudioFrame {
                        left: 0.0,
                        right: 0.0,
                    };
                }
                offset += chunk;
                continue;
            }
            renderer.render_interleaved(&mut self.scratch[..samples]);
            for i in 0..chunk {
                let (left, right) = if channels == 1 {
                    let sample = self.scratch[i];
                    (sample, sample)
                } else {
                    (self.scratch[i * channels], self.scratch[i * channels + 1])
                };
                out[offset + i] = AudioFrame { left, right };
            }
            self.frames_rendered += chunk as u64;
            offset += chunk;
        }
        frames as i32
    }
}
