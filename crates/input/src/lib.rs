pub mod strategy;

pub use strategy::{
    DeliveryCoordinator, DeliveryFailureReason, DeliveryMethod, DeliveryRequest, DeliveryResult,
    DeliveryStrategy, DesktopDeliveryMode, NoopDeliveryStrategy, UserVisibleStatus,
};
