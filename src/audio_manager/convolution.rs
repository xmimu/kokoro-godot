use super::*;

#[godot_api(secondary)]
impl KokoroAudioManager {
    /// Compile an interleaved mono/stereo response on the calling thread.
    /// A successful call returns a stable effect index. On failure return -1.
    #[func]
    fn add_convolution_reverb(
        &self,
        bus: GString,
        ir: PackedFloat32Array,
        channels: i64,
        sample_rate: i64,
    ) -> i64 {
        let (Some(control), Ok(width), Ok(rate)) = (
            &self.control,
            u16::try_from(channels),
            u32::try_from(sample_rate),
        ) else {
            return -1;
        };
        let Some(id) = control.bus_id(&bus.to_string()) else {
            return -1;
        };
        control
            .add_convolution_reverb(id, ir.as_slice(), width, rate)
            .map_or(-1, |i| i as i64)
    }
}
