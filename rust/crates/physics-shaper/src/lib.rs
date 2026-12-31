//! Cycling road-load physics, virtual shifting, Stage 3 acceleration-limited
//! gradient shaping, actuator deadband gates, closed-loop smart fan control,
//! and virtual pacing partners.

pub mod partner;
pub mod physics;
pub mod shaper;

pub use partner::{compute_partner_gap, PartnerGap, VirtualPartner};
pub use physics::{
    CyclingPhysicsEngine, PhysicsParams, RoadLoadForces, VirtualShifting,
    DEFAULT_AIR_DENSITY_KG_M3, GRAVITY_MPS2, MAX_PHYSICS_DT_SECONDS,
};
pub use shaper::{
    FanMode, GradeShaper, PitchActuatorShaper, ShaperPreset, SmartFanController, TrainerWriteGate,
    MAX_SHAPER_DT_SECONDS,
};
