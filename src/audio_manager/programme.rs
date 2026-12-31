use super::*;

#[godot_api(secondary)]
impl KokoroAudioManager {
    /// Synchronous offline analysis of interleaved PCM. Invalid input returns
    /// an empty dictionary. No engine or active playback is required.
    #[func]
    fn analyze_programme(
        &self,
        pcm: PackedFloat32Array,
        sample_rate: i64,
        channels: i64,
    ) -> VarDictionary {
        let mut result = VarDictionary::new();
        let (Ok(rate), Ok(width)) = (u32::try_from(sample_rate), u16::try_from(channels)) else {
            return result;
        };
        if let Some(levels) = kokoro::dsp::analyze_programme(pcm.as_slice(), rate, width) {
            result.set("integrated_lufs", levels.integrated_lufs);
            result.set("true_peak", levels.true_peak);
            result.set("true_peak_dbtp", levels.true_peak_dbtp);
            result.set("windows", levels.windows as i64);
            result.set("absolute_windows", levels.absolute_windows as i64);
            result.set("gated_windows", levels.gated_windows as i64);
        }
        result
    }
}
