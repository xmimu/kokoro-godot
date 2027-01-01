//! Motion policy and one live voice probe.
use super::*;
use kokoro::spatial::{Listener, MotionConfig};

#[godot_api(secondary)]
impl KokoroAudioManager {
    /// Set one camera and velocity, preserving the existing distance anchor.
    #[func]
    pub(crate) fn set_listener_motion(
        &self,
        position: Vector3,
        forward: Vector3,
        up: Vector3,
        velocity: Vector3,
    ) -> bool {
        self.control.as_ref().is_some_and(|c| {
            self.report(
                "set_listener_motion",
                c.set_listener_motion(
                    Listener {
                        position: position.to_array(),
                        forward: forward.to_array(),
                        up: up.to_array(),
                    },
                    velocity.to_array(),
                ),
            )
        })
    }

    #[func]
    fn set_motion_config(
        &self,
        speed_of_sound: f32,
        near_radius: f32,
        dominant_only: bool,
    ) -> bool {
        self.control.as_ref().is_some_and(|c| {
            self.report(
                "set_motion_config",
                c.set_motion_config(MotionConfig {
                    speed_of_sound,
                    near_radius,
                    dominant_only,
                }),
            )
        })
    }

    /// Select a real spatial voice to time. Zero disables instrumentation.
    #[func]
    fn probe_motion(&self, voice: i64) -> bool {
        if voice < 0 {
            return false;
        }
        self.control.as_ref().is_some_and(|c| {
            self.report(
                "probe_motion",
                c.probe_motion((voice != 0).then_some(VoiceHandle(voice as u64))),
            )
        })
    }

    #[func]
    fn motion_sample(&self) -> VarDictionary {
        let mut out = VarDictionary::new();
        if let Some(s) = self.control.as_ref().and_then(EngineControl::motion_sample) {
            out.set("voice", s.voice.0 as i64);
            out.set("frame", s.frame as i64);
            out.set("frames", s.frames as i64);
            out.set("render_ns", s.render_ns as i64);
            out.set("listener", s.listener.map_or(-1, i64::from));
            out.set("distance", s.distance);
            out.set("pitch", s.pitch);
            out.set("requested", s.requested as i64);
            out.set("selected", s.selected as i64);
            out.set("reason", s.reason as i64);
            out.set("flags", s.flags as i64);
        }
        out
    }
}
