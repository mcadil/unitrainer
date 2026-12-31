//! Structured workouts, Ramp & Allen/Coggan 20-min FTP test protocols,
//! smooth ERG playback, TSS/IF/kJ estimation, and `.zwo`/`.mrc` codecs.

pub mod formats;
pub mod library;
pub mod model;
pub mod player;

pub use formats::{export_mrc_str, export_zwo_str, import_mrc_str, import_zwo_str};
pub use library::{builtin_workouts, ftp_20min_test_workout, ramp_test_workout};
pub use model::{
    FlattenedSegment, FlattenedSegmentKind, PowerTarget, PowerTestProtocol, Workout, WorkoutBlock,
    WorkoutError, WorkoutEstimate,
};
pub use player::{
    PowerTestResult, TrainerTarget, WorkoutPlayer, WorkoutTick, DEFAULT_ERG_SLEW_W_PER_S,
    RAMP_FAILURE_CADENCE_RPM, RAMP_FAILURE_DURATION_S,
};
